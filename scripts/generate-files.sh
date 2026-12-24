#!/usr/bin/env bash
# init.sh and make generate use the same app binary for all generated files.
# Finish every render before replacing any previous output.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d ./.generate.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT

outputs=()
render() {
  local target=$1 parent=${1%/*} staged="$work/${1##*/}"
  if [[ ! -d $parent || ! -w $parent || ! -x $parent ]]; then
    echo "generate-files.sh: cannot write to $parent/" >&2
    exit 1
  fi
  if [[ -L $target || ( -e $target && ! -f $target ) ]]; then
    echo "generate-files.sh: expected a regular file or no file at $target" >&2
    exit 1
  fi
  # Keep an existing file's mode. A new file follows the caller's umask.
  if [[ -f $target ]]; then
    cp -p "$target" "$staged"
  fi
  if [[ $target == ./Dockerfile ]]; then
    sed -E '/^LABEL run\.backbar\.data(-changes)?=/d' "$target" >"$staged"
    "$work/server" "$2" >>"$staged"
  else
    "$work/server" "$2" >"$staged"
  fi
  outputs+=("$target")
}

go build -o "$work/server" ./cmd/server
render deploy/apps/starterapp/starterapp.caddy -caddy
render design-docs/connections.md -connections
render design-docs/records.md -records
render deploy/declaration.json -declaration
render deploy/data.json -data-definition
render ./Dockerfile -data-labels

for target in "${outputs[@]}"; do
  mv "$work/${target##*/}" "$target"
done
