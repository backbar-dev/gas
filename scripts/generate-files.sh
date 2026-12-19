#!/usr/bin/env bash
# init.sh and make generate use the same app binary for all four files.
# Finish every render before replacing any previous output.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d ./.generate.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT

go build -o "$work/server" ./cmd/server
"$work/server" -caddy >"$work/starterapp.caddy"
"$work/server" -connections >"$work/connections.md"
"$work/server" -records >"$work/records.md"
"$work/server" -declaration >"$work/declaration.json"

mv "$work/starterapp.caddy" deploy/apps/starterapp/
mv "$work/connections.md" "$work/records.md" design-docs/
mv "$work/declaration.json" deploy/
