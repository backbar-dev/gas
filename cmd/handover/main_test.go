package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const digest = "sha256:" + "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

// app writes a minimal app into a temporary folder and returns its root.
func app(t *testing.T, env string) string {
	t.Helper()
	root := t.TempDir()
	b := filepath.Join(root, "deploy", "apps", "demo")
	if err := os.MkdirAll(b, 0o755); err != nil {
		t.Fatal(err)
	}
	files := map[string]string{
		"app.yaml":                            "name: demo\nsubdomain: hello\n",
		"deploy/declaration.json":             `{"card_roles":[],"name":"demo","roles":["admin"],"schema":1}`,
		"deploy/apps/demo/docker-compose.yml": "services:\n  demo:\n    image: ghcr.io/acme/demo:main\n",
		"deploy/apps/demo/demo.caddy":         "hello.{$DOMAIN} {\n\treverse_proxy demo:8080\n}\n",
		"deploy/apps/demo/.env.example":       env,
		"handover.answers.yaml":               "roles:\n  user: everyone\n  admin: me\n",
	}
	for n, c := range files {
		if err := os.WriteFile(filepath.Join(root, n), []byte(c), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return root
}

func TestBuild(t *testing.T) {
	root := app(t, "# a comment\nPUBLIC_URL=https://CHANGE_ME.example.org\n#EMAIL_FROM=x\n")
	h, err := build(root, "", filepath.Join(root, "handover.answers.yaml"), digest)
	if err != nil {
		t.Fatal(err)
	}
	if h.Image != "ghcr.io/acme/demo:main@"+digest || h.Host != "hello.{$DOMAIN}" || h.Repository != "acme/demo" {
		t.Errorf("unexpected image, host or repository: %+v", h)
	}
	if got := strings.Join(h.Settings.Required, ","); got != "PUBLIC_URL" {
		t.Errorf("required = %s", got)
	}
	if got := strings.Join(h.Settings.Optional, ","); got != "EMAIL_FROM" {
		t.Errorf("optional = %s", got)
	}
	if len(h.Settings.Backup) != 0 || len(h.Accounts) != 0 || len(h.Notes) != 0 {
		t.Errorf("empty lists must be present and empty: %+v", h)
	}
}

func TestRefusals(t *testing.T) {
	cases := map[string]struct {
		env, answers, digest, want string
	}{
		"a credential's value":   {"API_KEY=sk-live-abc\n", "", digest, "never goes in the handover"},
		"a commented credential": {"PUBLIC_URL=x\n#SMTP_PASS=hunter2hunter2\n", "", digest, "never goes in the handover"},
		"a long plain value":     {"PUBLIC_URL=x\nREGION=abcdefghijklmnopqrstuvwxyz0123456789\n", "", digest, "looks like a credential"},
		"a bad digest":           {"PUBLIC_URL=x\n", "", "sha256:abc", "not sha256"},
		"a missing role":         {"PUBLIC_URL=x\n", "roles:\n  user: everyone\n", digest, "role admin"},
		"an undeclared role":     {"PUBLIC_URL=x\n", "roles:\n  user: a\n  admin: b\n  boss: c\n", digest, "does not declare"},
		"a TODO answer":          {"PUBLIC_URL=x\n", "roles:\n  user: a\n  admin: \"TODO later\"\n", digest, "role admin"},
		"an unknown field":       {"PUBLIC_URL=x\n", "roles:\n  user: a\n  admin: b\nsecrets: x\n", digest, "secrets"},
	}
	for name, c := range cases {
		t.Run(name, func(t *testing.T) {
			root := app(t, c.env)
			ans := filepath.Join(root, "handover.answers.yaml")
			if c.answers != "" {
				if err := os.WriteFile(ans, []byte(c.answers), 0o644); err != nil {
					t.Fatal(err)
				}
			}
			_, err := build(root, "", ans, c.digest)
			if err == nil || !strings.Contains(err.Error(), c.want) {
				t.Fatalf("want an error containing %q, got %v", c.want, err)
			}
		})
	}
}

func TestPlaceholderImage(t *testing.T) {
	root := app(t, "PUBLIC_URL=x\n")
	compose := filepath.Join(root, "deploy/apps/demo/docker-compose.yml")
	if err := os.WriteFile(compose, []byte("services:\n  demo:\n    image: ghcr.io/OWNER/REPO:main\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	_, err := build(root, "", filepath.Join(root, "handover.answers.yaml"), digest)
	if err == nil || !strings.Contains(err.Error(), "OWNER/REPO") {
		t.Fatalf("got %v", err)
	}
}
