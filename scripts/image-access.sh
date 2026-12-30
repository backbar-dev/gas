#!/usr/bin/env bash
# image-access.sh: say whether a server can pull this app's image without
# signing in to GitHub's container registry.
#
#   scripts/image-access.sh [ghcr.io/OWNER/REPO]
#
# Without an argument it reads OWNER/REPO from the git remote. It asks GHCR
# anonymously for the image's "main" tag, as a server that has not signed in
# would, and sends no credentials.
set -euo pipefail
cd "$(dirname "$0")/.."

image="${1:-}"
if [[ -z "$image" ]]; then
  remote="$(git remote get-url origin 2>/dev/null || true)"
  [[ "$remote" =~ github\.com[:/]([^/]+)/([^/]+)$ ]] \
    || { echo "image-access.sh: no GitHub remote; pass the image, such as ghcr.io/example-org/my-app" >&2; exit 2; }
  image="ghcr.io/${BASH_REMATCH[1]}/${BASH_REMATCH[2]%.git}"
fi
image="$(printf '%s' "${image#ghcr.io/}" | tr '[:upper:]' '[:lower:]')"

token="$(curl -fsS "https://ghcr.io/token?scope=repository:${image}:pull" 2>/dev/null \
  | python3 -c 'import json, sys; print(json.load(sys.stdin).get("token", ""))' 2>/dev/null || true)"
code="$(curl -s -o /dev/null -w '%{http_code}' -I \
  -H "Authorization: Bearer ${token}" \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
  "https://ghcr.io/v2/${image}/manifests/main")" || {
  status=$?
  echo "Could not reach GHCR to check ghcr.io/${image}:main (curl exit ${status}). Check your connection and try again." >&2
  exit "$status"
}

if [[ "$code" == 200 ]]; then
  echo "ghcr.io/${image}:main is public. A server pulls it without signing in."
  exit 0
fi
echo "GHCR did not confirm public access to ghcr.io/${image}:main (HTTP ${code})."
case "$code" in
  401|403|404)
    echo "Check that CI published the main tag and check the package visibility on GitHub."
    echo "If the image is private, follow 'A private image' in docs/DEPLOYING.md."
    ;;
  *)
    echo "Try again later. If the problem continues, check the status of GitHub Packages."
    ;;
esac
exit 1
