#!/usr/bin/env bash
# handover-check.sh — check that make handover writes a file the platform's
# register-app.py accepts, so the two formats cannot drift apart unseen.
#
# It builds handover.json from this app's own files with a fixture digest (no
# registry is asked), then runs Machine's register-app.py --check on it. The
# script is fetched from a pinned Machine commit and its checksum verified.
# To follow a newer Machine release, change MACHINE_COMMIT and
# REGISTER_APP_SHA256 together: the checksum is that of
# scripts/server/register-app.py at that commit.
#
# Until scripts/init.sh has set the real image, and until the author has
# replaced each TODO in handover.answers.yaml, the check uses a stand-in image
# and stand-in answers, and says so. REGISTER_APP=<path> uses a local copy of
# the script instead of fetching it.
set -euo pipefail

MACHINE_COMMIT=aa3958e6a6b020c0bec7f3c1155fc89ad96ceecb # v2026.12.15
REGISTER_APP_SHA256=d46cbc0e44c1e6d1ec957a9119ec02a5b501678c65e726ba47a0c7140d6d5291
FIXTURE_DIGEST=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

script="${REGISTER_APP:-}"
if [[ -z "$script" ]]; then
  script="$work/register-app.py"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "$script" \
    "https://raw.githubusercontent.com/backbar-dev/machine/$MACHINE_COMMIT/scripts/server/register-app.py"
  got="$(shasum -a 256 "$script" | cut -d' ' -f1)"
  [[ "$got" == "$REGISTER_APP_SHA256" ]] || { echo "register-app.py at $MACHINE_COMMIT has checksum $got, not $REGISTER_APP_SHA256" >&2; exit 1; }
fi

name="$(sed -n 's/^name:[[:space:]]*//p' app.yaml | head -n 1)"
bundle="$work/bundle"
mkdir -p "$bundle"
cp -R "deploy/apps/$name/." "$bundle/"

# A copy that has not been through scripts/init.sh still names OWNER/REPO.
if grep -q 'ghcr.io/OWNER/REPO' "$bundle/docker-compose.yml"; then
  echo "note: the image is still ghcr.io/OWNER/REPO, so the check uses ghcr.io/example/app."
  sed 's#ghcr.io/OWNER/REPO#ghcr.io/example/app#' "$bundle/docker-compose.yml" >"$bundle/docker-compose.yml.new"
  mv "$bundle/docker-compose.yml.new" "$bundle/docker-compose.yml"
fi

# The author's own answers, once none begins with TODO; otherwise stand-ins
# that name every declared role.
answers=handover.answers.yaml
if grep -Eq '^[[:space:]]+[A-Za-z0-9_-]+:[[:space:]]*"?TODO' handover.answers.yaml; then
  echo "note: handover.answers.yaml still has TODO answers, so the check uses stand-in answers."
  answers="$work/answers.yaml"
  python3 -I - deploy/declaration.json >"$answers" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print("roles:")
for r in ["user"] + d.get("roles", []) + d.get("card_roles", []):
    print(f"  {r}: stand-in answer for the check")
print("accounts: []")
print("notes: []")
PY
fi

IMAGE_DIGEST="$FIXTURE_DIGEST" go run ./cmd/handover -bundle "$bundle" -answers "$answers" -o "$work/handover.json"
python3 -I "$script" --check "$work/handover.json"
