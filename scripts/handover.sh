#!/usr/bin/env bash
# handover.sh — write handover.json (make handover; docs/DEPLOYING.md).
#
# The digest of ghcr.io/<owner>/<repo>:main comes from IMAGE_DIGEST when it is
# set, which suits an offline computer, and from the registry otherwise: docker
# buildx imagetools inspect, or crane digest when Docker is not installed.
# Everything else is in cmd/handover, which holds no secret.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${IMAGE_DIGEST:-}" ]]; then
  ref="$(go run ./cmd/handover -image)"
  if command -v docker >/dev/null 2>&1 && IMAGE_DIGEST="$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}' 2>/dev/null)"; then
    :
  elif command -v crane >/dev/null 2>&1 && IMAGE_DIGEST="$(crane digest "$ref" 2>/dev/null)"; then
    :
  else
    echo "handover: could not read the digest of $ref." >&2
    echo "Check that CI has passed on main and that GHCR is reachable (docker or crane is needed)," >&2
    echo "or give the digest yourself: IMAGE_DIGEST=sha256:<digest> make handover" >&2
    exit 1
  fi
fi
export IMAGE_DIGEST
exec go run ./cmd/handover
