// Command handover writes handover.json, the file the platform owner gives to
// the server repo's register-app.py (docs/DEPLOYING.md). It reads the app's
// own files and the author's answers in handover.answers.yaml, looks up the
// digest of the published image, and holds no secret: the bundle's
// .env.example files carry setting names and placeholders only.
//
// The format is Machine's, version 1 (scripts/server/register-app.py). The
// check in scripts/handover-check.sh runs that script against this output.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"gopkg.in/yaml.v3"
)

const version = 1

var (
	imageLine  = regexp.MustCompile(`(?m)^\s+image:\s*(ghcr\.io/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)):main\s*$`)
	digestRE   = regexp.MustCompile(`^sha256:[0-9a-f]{64}$`)
	longRun    = regexp.MustCompile(`[A-Za-z0-9+/=_-]{32,}`)
	envLine    = regexp.MustCompile(`^(#\s*)?([A-Z][A-Z0-9_]*)=(.*)$`)
	secretName = regexp.MustCompile(`(TOKEN|SECRET|PASSWORD|PASSWD|_PASS$|_KEY$|_KEY_B64$|ACCESS_KEY_ID|API_KEY)`)
)

// Answers is handover.answers.yaml: what only the author knows.
type Answers struct {
	Roles    map[string]string `yaml:"roles"`
	Accounts []Account         `yaml:"accounts"`
	Notes    []string          `yaml:"notes"`
}

// Account is one outside account the app uses.
type Account struct {
	Provider string   `yaml:"provider" json:"provider"`
	Purpose  string   `yaml:"purpose" json:"purpose"`
	Settings []string `yaml:"settings" json:"settings"`
}

// Settings names the bundle's settings, as .env.example lists them.
type Settings struct {
	Required []string `json:"required"`
	Optional []string `json:"optional"`
	Backup   []string `json:"backup"`
}

// Handover is the version 1 file, in the order Machine documents it.
type Handover struct {
	Handover    int               `json:"handover"`
	App         string            `json:"app"`
	Repository  string            `json:"repository"`
	Image       string            `json:"image"`
	Host        string            `json:"host"`
	Declaration json.RawMessage   `json:"declaration"`
	Settings    Settings          `json:"settings"`
	Roles       map[string]string `json:"roles"`
	Accounts    []Account         `json:"accounts"`
	Bundle      map[string]string `json:"bundle"`
	Notes       []string          `json:"notes"`
}

type manifest struct {
	Name      string `yaml:"name"`
	Subdomain string `yaml:"subdomain"`
}

type declaration struct {
	Roles     []string `json:"roles"`
	CardRoles []string `json:"card_roles"`
}

func main() {
	root := flagValue("-root", ".")
	bundle := flagValue("-bundle", "")
	answers := flagValue("-answers", "handover.answers.yaml")
	out := flagValue("-o", "handover.json")
	digest := os.Getenv("IMAGE_DIGEST")
	if len(os.Args) > 1 && os.Args[1] == "-image" {
		// For scripts/handover.sh, which asks the registry: an app's own code
		// may not run other programs.
		ref, err := imageRef(root, bundle)
		if err != nil {
			fmt.Fprintln(os.Stderr, "handover:", err)
			os.Exit(1)
		}
		fmt.Println(ref)
		return
	}
	h, err := build(root, bundle, answers, digest)
	if err != nil {
		fmt.Fprintln(os.Stderr, "handover:", err)
		os.Exit(1)
	}
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if err := enc.Encode(h); err != nil {
		fmt.Fprintln(os.Stderr, "handover:", err)
		os.Exit(1)
	}
	if err := os.WriteFile(out, buf.Bytes(), 0o644); err != nil {
		fmt.Fprintln(os.Stderr, "handover:", err)
		os.Exit(1)
	}
	fmt.Printf("handover: wrote %s for %s at %s\n", out, h.App, h.Image)
	fmt.Println("handover: the settings in it are names and placeholders, with no credential; send it to the platform owner.")
}

// flagValue reads "-name value" by hand, so the command stays small.
func flagValue(name, def string) string {
	for i, a := range os.Args[1:] {
		if a == name && i+2 < len(os.Args) {
			return os.Args[i+2]
		}
	}
	return def
}

// imageRef is the image the bundle names, as ghcr.io/<owner>/<repo>:main.
func imageRef(root, bundleDir string) (string, error) {
	var m manifest
	if err := readYAML(filepath.Join(root, "app.yaml"), &m, false); err != nil {
		return "", err
	}
	if bundleDir == "" {
		bundleDir = filepath.Join(root, "deploy", "apps", m.Name)
	}
	b, err := os.ReadFile(filepath.Join(bundleDir, "docker-compose.yml"))
	if err != nil {
		return "", err
	}
	im := imageLine.FindStringSubmatch(string(b))
	if im == nil {
		return "", errors.New("docker-compose.yml has no line image: ghcr.io/<owner>/<repo>:main")
	}
	if im[2] == "OWNER" || im[3] == "REPO" {
		return "", errors.New("docker-compose.yml still names ghcr.io/OWNER/REPO; scripts/init.sh sets the real image when it creates the app")
	}
	return im[1] + ":main", nil
}

// build assembles the handover. digest is the image's digest, which
// scripts/handover.sh looks up unless the author gave IMAGE_DIGEST.
func build(root, bundleDir, answersPath, digest string) (*Handover, error) {
	var m manifest
	if err := readYAML(filepath.Join(root, "app.yaml"), &m, false); err != nil {
		return nil, err
	}
	if m.Name == "" || m.Subdomain == "" {
		return nil, errors.New("app.yaml needs a name and a subdomain")
	}
	if bundleDir == "" {
		bundleDir = filepath.Join(root, "deploy", "apps", m.Name)
	}

	// The bundle is sent unchanged, so read it as it is.
	names := []string{"docker-compose.yml", m.Name + ".caddy", ".env.example", "backup.env.example"}
	bundle := map[string]string{}
	for _, n := range names {
		b, err := os.ReadFile(filepath.Join(bundleDir, n))
		if errors.Is(err, os.ErrNotExist) && n == "backup.env.example" {
			continue
		}
		if err != nil {
			return nil, fmt.Errorf("the server bundle is incomplete: %w", err)
		}
		bundle[n] = string(b)
	}

	im := imageLine.FindStringSubmatch(bundle["docker-compose.yml"])
	if im == nil {
		return nil, errors.New("docker-compose.yml has no line image: ghcr.io/<owner>/<repo>:main")
	}
	if im[2] == "OWNER" || im[3] == "REPO" {
		return nil, errors.New("docker-compose.yml still names ghcr.io/OWNER/REPO; scripts/init.sh sets the real image when it creates the app")
	}
	repo := im[1]
	if !digestRE.MatchString(digest) {
		return nil, fmt.Errorf("the digest %q is not sha256: followed by 64 hexadecimal digits", digest)
	}

	rawDecl, err := os.ReadFile(filepath.Join(root, "deploy", "declaration.json"))
	if err != nil {
		return nil, fmt.Errorf("deploy/declaration.json is missing; run make generate: %w", err)
	}
	var decl declaration
	if err := json.Unmarshal(rawDecl, &decl); err != nil {
		return nil, fmt.Errorf("deploy/declaration.json is not JSON: %w", err)
	}
	var compact bytes.Buffer
	if err := json.Compact(&compact, rawDecl); err != nil {
		return nil, err
	}

	var a Answers
	if err := readYAML(answersPath, &a, true); err != nil {
		return nil, err
	}
	want := append([]string{"user"}, append(decl.Roles, decl.CardRoles...)...)
	if err := checkRoles(a.Roles, want); err != nil {
		return nil, err
	}
	if a.Accounts == nil {
		a.Accounts = []Account{}
	}
	if a.Notes == nil {
		a.Notes = []string{}
	}

	env, err := envNames(bundle[".env.example"], ".env.example")
	if err != nil {
		return nil, err
	}
	set := Settings{Required: env.required, Optional: env.optional, Backup: []string{}}
	checked := []namedEnv{{".env.example", env}}
	if b, ok := bundle["backup.env.example"]; ok {
		benv, err := envNames(b, "backup.env.example")
		if err != nil {
			return nil, err
		}
		set.Backup = benv.required
		checked = append(checked, namedEnv{"backup.env.example", benv})
	}
	for _, e := range checked {
		for name, v := range e.env.values {
			if strings.Contains(v, "CHANGE_ME") {
				continue
			}
			if secretName.MatchString(name) && v != "" {
				return nil, fmt.Errorf("%s gives %s a value; a credential's value never goes in the handover", e.file, name)
			}
			if longRun.MatchString(v) && !strings.HasPrefix(v, "/") {
				return nil, fmt.Errorf("%s gives %s a value that looks like a credential", e.file, name)
			}
		}
	}

	return &Handover{
		Handover:    version,
		App:         m.Name,
		Repository:  strings.TrimPrefix(repo, "ghcr.io/"),
		Image:       repo + ":main@" + digest,
		Host:        m.Subdomain + ".{$DOMAIN}",
		Declaration: json.RawMessage(compact.Bytes()),
		Settings:    set,
		Roles:       a.Roles,
		Accounts:    a.Accounts,
		Bundle:      bundle,
		Notes:       a.Notes,
	}, nil
}

type namedEnv struct {
	file string
	env  *env
}

func readYAML(path string, into any, strict bool) error {
	b, err := os.ReadFile(path)
	if err != nil {
		if strict && errors.Is(err, os.ErrNotExist) {
			return fmt.Errorf("%s is missing; it holds the author's answers, as docs/DEPLOYING.md describes", path)
		}
		return err
	}
	dec := yaml.NewDecoder(bytes.NewReader(b))
	dec.KnownFields(strict)
	if err := dec.Decode(into); err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	return nil
}

// checkRoles requires an answer for each role the app declares, and none for
// any other, as register-app.py does.
func checkRoles(got map[string]string, want []string) error {
	var missing, extra []string
	have := map[string]bool{}
	for _, r := range want {
		have[r] = true
		if v := strings.TrimSpace(got[r]); v == "" || strings.HasPrefix(v, "TODO") {
			missing = append(missing, r)
		}
	}
	for r := range got {
		if !have[r] {
			extra = append(extra, r)
		}
		if strings.ContainsAny(got[r], "\r\n") {
			return fmt.Errorf("the answer for the role %s must be one line", r)
		}
	}
	sort.Strings(extra)
	if len(missing) > 0 {
		return fmt.Errorf("handover.answers.yaml gives no answer for the role %s (an answer that begins TODO is not an answer)", strings.Join(missing, ", "))
	}
	if len(extra) > 0 {
		return fmt.Errorf("handover.answers.yaml answers for %s, which the app does not declare", strings.Join(extra, ", "))
	}
	return nil
}

type env struct {
	required, optional []string
	values             map[string]string
}

// envNames lists the names in an .env.example: a bare NAME=value is
// required, and a commented #NAME=value is optional.
func envNames(text, file string) (*env, error) {
	e := &env{required: []string{}, optional: []string{}, values: map[string]string{}}
	seen := map[string]bool{}
	for n, raw := range strings.Split(text, "\n") {
		line := strings.TrimSpace(raw)
		if line == "" {
			continue
		}
		m := envLine.FindStringSubmatch(line)
		if m == nil {
			if !strings.HasPrefix(line, "#") {
				return nil, fmt.Errorf("line %d of %s is neither a comment nor NAME=value", n+1, file)
			}
			continue
		}
		if seen[m[2]] {
			continue
		}
		seen[m[2]] = true
		e.values[m[2]] = m[3]
		if m[1] != "" {
			e.optional = append(e.optional, m[2])
		} else {
			e.required = append(e.required, m[2])
		}
	}
	sort.Strings(e.required)
	sort.Strings(e.optional)
	return e, nil
}
