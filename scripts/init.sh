#!/usr/bin/env bash
# init.sh — turn a fresh copy of Gas into your app.
#
# Run it once, from the repository root, straight after "Use this template":
#
#   scripts/init.sh
#
# It asks for the app's name, title, data class, time zone and design, renames
# everything in one pass, removes the files that belong only to the
# template, regenerates the Caddy snippet, connections and records pages and
# the declaration, and runs the
# tests. It writes no secrets and changes nothing outside this folder.
#
# For CI and scripted use, every answer can be given as a flag. Put real
# names in place of the examples, which the script refuses:
#   scripts/init.sh --name rota --title "Rota" \
#     --module github.com/example-owner/rota --owner example-owner --repo rota \
#     --codeowner example-approver --data-class none \
#     --contact "Demo Person" --contact-email demo@example.org \
#     --organisation "Example Organisation" \
#     --time-zone Australia/Melbourne --yes
#
# The design is the app's own palette unless you choose otherwise. The script
# offers the Backbar pack for the app's role (sailcloth for members,
# chartroom for staff, helm for operators), which brings dark mode and
# the native structure (docs/DESIGN.md). Give it with --pack, or --pack own
# to keep the palette; --yes keeps the palette.
#
# The time zone can also come from the environment, which skips its question
# even without --yes:
#
#   TIME_ZONE=Australia/Melbourne scripts/init.sh
#
# To start without "Use this template", clone a fresh copy and run the
# script in it, usually with --offline:
#
#   git clone --depth 1 https://github.com/backbar-dev/gas.git myapp
#   cd myapp && scripts/init.sh --offline
#
# The script then removes the remote, which points at the template.
#
# For a trial on this computer, before there is a GitHub repository, add
# --offline. The script then asks nothing about GitHub and never calls it:
# the owner is example-owner unless the git remote names one, and CODEOWNERS
# carries a TODO in place of an approver. Without --offline, the script still
# never looks up a name it has guessed: it checks only the approver's
# username that you typed, and refuses placeholder names.
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ ! -f backbar.yaml ]] || ! grep -q '^name: starterapp$' backbar.yaml; then
  echo "init.sh: this copy has already been initialised (backbar.yaml no longer names starterapp)." >&2
  exit 1
fi

name="" title="" module="" owner="" repo="" codeowner="" data_class="" contact="" contact_email="" organisation="" pack="" yes=0 offline=0
time_zone="${TIME_ZONE:-}"
# The tests at the end must not inherit the zone from this shell.
unset TIME_ZONE
while [[ $# -gt 0 ]]; do
  case "$1" in
    --name) name="$2"; shift 2 ;;
    --title) title="$2"; shift 2 ;;
    --module) module="$2"; shift 2 ;;
    --owner) owner="$2"; shift 2 ;;
    --repo) repo="$2"; shift 2 ;;
    --codeowner) codeowner="$2"; shift 2 ;;
    --data-class) data_class="$2"; shift 2 ;;
    --contact) contact="$2"; shift 2 ;;
    --contact-email) contact_email="$2"; shift 2 ;;
    --organisation) organisation="$2"; shift 2 ;;
    --time-zone) time_zone="$2"; shift 2 ;;
    --pack) pack="$2"; shift 2 ;;
    --yes) yes=1; shift ;;
    --offline) offline=1; shift ;;
    *) echo "init.sh: unknown option $1" >&2; exit 2 ;;
  esac
done

# Defaults from the git remote, when there is one. A copy cloned from the
# template itself, rather than made with "Use this template", still points
# at the template: that remote names nothing about this app, and the script
# removes it once the copy is set up, so that nothing is pushed back there.
is_template_url() {
  [[ "$1" =~ ^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)backbar-dev/gas(\.git)?/?$ ]]
}
remote="$(git remote get-url origin 2>/dev/null || true)"
template_fetch="" template_push=""
if is_template_url "$remote"; then
  template_fetch="$(git remote get-url --all origin 2>/dev/null || true)"
  template_push="$(git remote get-url --push --all origin 2>/dev/null || true)"
  remote=""
fi
if [[ "$remote" =~ github\.com[:/]([^/]+)/([^/.]+)(\.git)?$ ]]; then
  owner="${owner:-${BASH_REMATCH[1]}}"
  repo="${repo:-${BASH_REMATCH[2]}}"
fi

# Lower case, without bash 4 (macOS ships bash 3.2).
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

ask() { # ask VAR "question" "default"
  local var="$1" q="$2" def="${3:-}" ans
  if [[ -n "${!var}" ]]; then return; fi
  if [[ $yes -eq 1 ]]; then printf -v "$var" '%s' "$def"; return; fi
  read -r -p "$q${def:+ [$def]}: " ans
  printf -v "$var" '%s' "${ans:-$def}"
}

if [[ $offline -eq 1 ]]; then
  ask name "App name, used for the folder and service in the server repo (lower case, digits, hyphens)" ""
  owner="${owner:-example-owner}"
  repo="${repo:-$name}"
  codeowner="${codeowner:-TODO}"
else
  ask repo "GitHub repository name" ""
  ask owner "GitHub owner (user or organisation)" ""
  ask name "App name, used for the folder and service in the server repo (lower case, digits, hyphens)" "$(lc "$repo")"
fi
ask title "The app's name as people see it" ""
ask module "Go module path" "github.com/$owner/$repo"
# CODEOWNERS accepts a person or a team, never an organisation, so even a
# repository under an organisation names the person who approves changes to
# the app's data class, connections and compliance record. The script never
# guesses that person from the owner's name.
ask codeowner "GitHub username of the person who approves changes to backbar.yaml and compliance/" ""
ask data_class "Most sensitive information the app will hold: none, personal or health" "none"
ask contact "Your name, as the app's contact in its design docs" ""
ask contact_email "The address people should write to about the app" ""
ask organisation "The organisation the app belongs to, for the footer" ""
# The template has no organisation profile that names a zone, so the
# default is UTC.
ask time_zone "The time zone in which the app shows and reads dates and times, such as Australia/Melbourne" "UTC"
# A new app keeps its own palette. The pack for its role is offered as a
# choice and is never the default.
ask pack "The app's design: own for the app's own palette, or the pack for its role, which is sailcloth for members, chartroom for staff or helm for operators" "own"

fail() { echo "init.sh: $*" >&2; exit 1; }
# The CLI and this script use starterapp to recognise an untouched template.
[[ "$name" =~ ^[a-z][a-z0-9-]*$ && "$name" != starterapp ]] || fail "the app name must differ from starterapp and use lower-case letters, digits and hyphens, starting with a letter"
[[ -n "$title" && "$title" != *$'\n'* && "$title" != *'"'* && "$title" != *'\'* && "$title" != *$'\r'* ]] || fail "the title is required and must be one line without double quotes or backslashes"
[[ "$module" =~ ^[a-z0-9.-]+(/[A-Za-z0-9._-]+)+$ ]] || fail "the module path must look like github.com/owner/repo"
[[ "$owner" =~ ^[A-Za-z0-9-]+$ && "$repo" =~ ^[A-Za-z0-9._-]+$ ]] || fail "the GitHub owner and repository are required"
if [[ $offline -eq 1 ]]; then
  [[ "$codeowner" == TODO || "$codeowner" =~ ^[A-Za-z0-9-]+$ ]] || fail "the approver's GitHub username must be letters, digits and hyphens"
else
  [[ "$codeowner" =~ ^[A-Za-z0-9-]+$ ]] || fail "the GitHub username of the person who approves changes is required (--codeowner)"
  # A placeholder such as jsmith may be a stranger's real account, and
  # CODEOWNERS would then ask that stranger to approve the app's changes.
  case "$(lc "$codeowner")" in
    todo|example*|your-*|yourname|username|user|owner|jsmith|johndoe|janedoe|octocat|acme*)
      fail "$codeowner looks like a placeholder, which may be a stranger's GitHub account; give the real approver, or use --offline for a trial on this computer" ;;
  esac
  if command -v gh >/dev/null 2>&1; then
    codeowner_type="$(gh api "users/$codeowner" --jq .type 2>/dev/null || true)"
    [[ -z "$codeowner_type" || "$codeowner_type" == "User" ]] || fail "$codeowner is an organisation; CODEOWNERS needs a person's GitHub username"
  fi
fi
case "$data_class" in none|personal|health) ;; *) fail "the data class must be none, personal or health" ;; esac
pack="$(lc "$pack")"
case "$pack" in own|sailcloth|chartroom|helm) ;; *) fail "the design must be own, sailcloth, chartroom or helm" ;; esac
oneline() { [[ -n "$1" && "$1" != *'"'* && "$1" != *:* && "$1" != *$'\n'* ]]; }
oneline "$contact" || fail "your name is required, on one line without quotes or colons"
[[ "$contact_email" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || fail "the contact address must be an email address"
oneline "$organisation" || fail "the organisation is required, on one line without quotes or colons"
# The app reads the zone with the kit's embedded zone database, so the
# script checks it the same way.
time_zone="$(printf '%s' "$time_zone" | tr -d '[:space:]')"
[[ "$time_zone" =~ ^[A-Za-z0-9/_+-]+$ ]] \
  || fail "the time zone must be named as in the time-zone database, such as Australia/Melbourne or UTC"
go run ./cmd/server -check-zone "$time_zone"
# Names that take the app's name with underscores, such as the data volume
# and the member groups in the recipes, are renamed.
prefix="${name//-/_}"

if [[ $yes -ne 1 ]]; then
  echo
  echo "The app will be set up as follows."
  echo "  Name:        $name"
  echo "  Title:       $title"
  echo "  Address:     $name.<the server's domain>"
  echo "  Module:      $module"
  echo "  Image:       ghcr.io/$(lc "$owner")/$(lc "$repo")"
  if [[ "$codeowner" == TODO ]]; then
    echo "  Approver:    none yet; CODEOWNERS carries a TODO to fill in before the first push"
  else
    echo "  Approver:    @$codeowner (CODEOWNERS)"
  fi
  echo "  Data class:  $data_class"
  echo "  Time zone:   $time_zone"
  if [[ "$pack" == own ]]; then
    echo "  Design:      the app's own palette"
  else
    echo "  Design:      the $pack pack"
  fi
  echo "  Contact:     $contact <$contact_email>, $organisation"
  read -r -p "Continue? [y/N] " ok
  [[ "$ok" =~ ^[Yy] ]] || fail "nothing has been changed"
fi

export NAME="$name" TITLE="$title" MODULE="$module" \
  OWNER="$owner" IMAGE="ghcr.io/$(lc "$owner")/$(lc "$repo")" PREFIX="$prefix" DATA_CLASS="$data_class" \
  CONTACT="$contact" CONTACT_EMAIL="$contact_email" ORGANISATION="$organisation" ZONE="$time_zone"
# Ask the pinned reader to check the exact declaration before changing the copy.
preview="$(mktemp -d)"
trap 'rm -rf "$preview"' EXIT
perl -0pe '
  s{^name: starterapp$}{name: "$ENV{NAME}"}m;
  my $title = $ENV{TITLE};
  $title =~ s/\x27/\x27\x27/g;
  s{Starter app}{$title}g;
  s{^  class: none$}{  class: $ENV{DATA_CLASS}}m;
  s{^(  - name: TIME_ZONE\n    default: )"UTC"$}{$1"$ENV{ZONE}"}m;
' backbar.yaml >"$preview/backbar.yaml"
cat >"$preview/check.go" <<'GO'
package main

import (
	"log"
	"os"

	"github.com/backbar-dev/circuit/backbar"
)

func main() {
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		log.Fatal(err)
	}
	if _, err := backbar.Parse(data); err != nil {
		log.Fatal(err)
	}
}
GO
go run "$preview/check.go" "$preview/backbar.yaml"

# Files that belong to the template, not to an app.
# Drop only the shipped file. An author may already have written their own.
# Refresh this ID with git hash-object capabilities.yaml when it changes.
if [[ -f capabilities.yaml && ! -L capabilities.yaml &&
      "$(git hash-object capabilities.yaml)" == 5118e2507de7f72baee48996127d95acf41ab838 ]]; then
  rm -- capabilities.yaml
fi
# testdata/ holds the template's own checks.
# A copy without testdata/, such as run-unsafe.sh's, has nothing to remove.
if [[ -d testdata ]]; then
  find testdata -mindepth 1 -maxdepth 1 -exec rm -rf {} +
fi
rm -rf docs/design-note.md template-docs .github/workflows/template-selftest.yml
# The template's promise that apps on a version 1 pack, or on their own
# palette, render as before: tests of the template's own output, not the app's.
rm -rf brand/v1_golden_test.go brand/golden_cases_test.go brand/testdata/v1 internal/web/v1_golden_test.go internal/web/testdata/v1

# Only the template hosts the public demo. Keep the ordinary page blocks
# and any edits to their contents when turning the template into an app.
rm -f internal/web/public_starter.go internal/web/public_starter_test.go internal/web/templates/hosted/starter.html

# Every text file, excluding vendored code and images.
files=()
while IFS= read -r -d '' f; do files+=("$f"); done < <(
  find . -type f \
    -not -path './.git/*' -not -path './internal/web/static/js/vendor/*' \
    -not -path './capabilities.yaml' \
    -not -name '*.png' -not -name '*.woff2' -not -name 'init.sh' -not -path './backbar.yaml' -print0)

# The script renames the module path wherever code names it, but a web
# address such as https://github.com/backbar-dev/gas links to the
# template itself, which the app's README names as its origin, so the script
# leaves every such address alone.
perl -0pi -e '
  s{(?<!//)github\.com/backbar-dev/gas}{$ENV{MODULE}}g;
  if ($ARGV eq "./internal/web/render.go") {
    s{^\tpartials = withHostedStarter\(s, partials\)\n}{}m;
  }
  s{starterapp_}{$ENV{PREFIX}_}g;
  s{starterapp}{$ENV{NAME}}g;
  # Give the new app a working example. Keep the template previews and
  # any text the author has already replaced.
  if ($ARGV eq "./internal/web/templates/home.html") {
    s{\QReplace this page with a short description of what the app helps people do.\E}{Read the latest notes or leave one for the next person.};
    s!>Sign in to see the shared notes(?=\{\{|<)!>Open the shared notes!;
  }
  if ($ARGV eq "./internal/web/templates/notes.html") {
    s{\QThe page shows how a shared list works; see docs/RECIPES.md for records that belong to one person.\E}{The latest 50 notes appear here, newest first. Older notes stay saved.};
    # Without scripts the writer can return to a draft after an error.
    # Read the list in a separate tab so a check cannot resubmit the form.
    s!<p class="hint" x-text="remaining"></p>!$&\n  <noscript><p class="hint">If a save is interrupted, <a href="/notes" target="_blank" rel="noopener">check the latest notes in a new tab</a>. Saving again could add a duplicate.</p></noscript>!;
  }
  if ($ARGV eq "./design-docs/_index.md") {
    my $title = $ENV{TITLE};
    $title =~ s/\x27/\x27\x27/g;
    s{Starter app}{\x27$title\x27}g;
  } else {
    s{Starter app}{$ENV{TITLE}}g;
  }
  s{ghcr\.io/OWNER/REPO}{$ENV{IMAGE}}g;
' "${files[@]}"
cat "$preview/backbar.yaml" >backbar.yaml
# Quote the contact and organisation as YAML strings so a name such as
# Studio #3 keeps its number in both the design notes and the footer.
perl -pi -e '
  sub yaml_string {
    my $value = shift;
    $value =~ s/\x27/\x27\x27/g;
    return "\x27$value\x27";
  }
  s{^(contact|decided-by): Your name$}{"$1: " . yaml_string($ENV{CONTACT})}e;
  s{^organisation: .*$}{"organisation: " . yaml_string($ENV{ORGANISATION})}e;
  s{^contact_email: .*$}{"contact_email: " . yaml_string($ENV{CONTACT_EMAIL})}e;
' design-docs/_index.md brand/brand.yaml
# The app's README replaces the template's, which describes starting an app.
mv docs/README.app.md README.md
# The template's approver is replaced by yours, in CODEOWNERS only.
if [[ "$codeowner" == TODO ]]; then
  perl -0pi -e 's{\A}{# TODO: replace TODO--approver below with the GitHub username of the person\n# who approves these changes, before the first push. The double hyphen makes\n# it a name no GitHub account can have.\n}; s{\@uppertoe\b}{\@TODO--approver}g' .github/CODEOWNERS
else
  CODEOWNER="$codeowner" perl -pi -e 's{\@uppertoe\b}{\@$ENV{CODEOWNER}}g' .github/CODEOWNERS
fi

# The app's proxy subnet, 10.232.N.0/24, in the server bundle and the
# standalone profile. Each new app takes its own N, from the upper half so
# that it stays clear of the subnets the server's renderer gives from the
# bottom; the server's route renderer refuses two apps on one subnet.
SUBNET="$(( 128 + $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 127 ))" \
  perl -pi -e 's{\b10\.232\.201\.}{10.232.$ENV{SUBNET}.}g' deploy/apps/starterapp/docker-compose.yml deploy/standalone/docker-compose.yml
mv deploy/apps/starterapp "deploy/apps/$name"
[[ -f deploy/apps/$name/starterapp.caddy ]] && mv "deploy/apps/$name/starterapp.caddy" "deploy/apps/$name/$name.caddy"
# Keep make run and the standalone example on the same clock as the declaration.
perl -pi -e 's{^#?TIME_ZONE=.*$}{TIME_ZONE=$ENV{ZONE}}' \
  "deploy/apps/$name/.env.example" deploy/standalone/app.env.example

if [[ "$pack" != own ]]; then
  echo "Copying the $pack pack."
  PACK="$pack" perl -0pi -e 's{^(pack:\n  name: )""}{$1$ENV{PACK}}m' brand/brand.yaml
  grep -q "^  name: $pack\$" brand/brand.yaml || fail "brand/brand.yaml no longer has the template's pack: section; name the pack there by hand"
  if ! make pack || ! go run ./brand/gen; then
    perl -0pi -e 's{^(pack:\n  name: )\S+}{$1""}m' brand/brand.yaml
    # With no pack selected, the fetcher clears the copy and keeps the
    # README that makes brand/pack embeddable in an app on its own palette.
    make pack >/dev/null
    go run ./brand/gen >/dev/null
    echo "init.sh could not copy the $pack pack, so the app keeps its own palette for now." >&2
    echo "Once Go can reach the network, set pack.name to $pack in brand/brand.yaml, then run make pack and make generate." >&2
  fi
fi

echo "Regenerating the Caddy snippet, the connections page, the records page, the declaration and the database definition."
scripts/generate-files.sh

# Once generation succeeds, make test can rerun the checks on the new app.
# Detach origin only if both of its URLs still point at the original template.
if is_template_url "$template_fetch" && is_template_url "$template_push" \
  && [[ "$(git remote get-url --all origin 2>/dev/null)" == "$template_fetch" \
     && "$(git remote get-url --push --all origin 2>/dev/null)" == "$template_push" ]]; then
  git remote remove origin
  echo "Removed the remote, which pointed at the template."
  if [[ $offline -eq 0 ]]; then
    echo "Add your own repository with: git remote add origin <its address>"
  fi
fi
rm -- "$0"

echo "Running the tests."
go vet ./...
go test -tags kittest ./...

echo
if [[ $offline -eq 1 ]]; then
  echo "This copy is set up for a local trial. Read AGENTS.md before adding features."
  echo "Run it locally with: make run"
  echo "Commit the setup locally before adding features. See Deploying in README.md to move your work into your own repository."
  exit 0
fi
echo "The app is set up. Commit the result, then read AGENTS.md before adding features."
echo "Run it locally with: make run"
echo "For a separate Docker host, follow docs/STANDALONE.md and pin the published image by digest."
echo "On Backbar, follow docs/DEPLOYING.md. The platform owner turns on push to deploy with:"
echo "  gh secret set RENOVATE_DISPATCH_TOKEN -R $owner/$repo"
echo "Once CI on main has published the image, check whether the server can pull it"
echo "without signing in: make image-access"
