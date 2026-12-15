#!/usr/bin/env bash
# check-ci-plumbing.sh: the plumbing of make ci (scripts/ci.sh) (Gas #59).
# CI_SMOKE_HTTP_PORT is validated before any tool runs; the locked-down
# probe publishes, and curl reads, the smoke port; kitgate runs on the one
# image CI built, with the app's own matrix; and only one image is built.
#
# ci.sh runs in copies of this checkout with stand-ins for go, make, docker
# and curl, which record what they are asked to do and succeed.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
fail() { echo "check-ci-plumbing: $*" >&2; exit 1; }

unset CI_SMOKE_HTTP_PORT
fakes="$work/bin"
mkdir -p "$fakes"
cat >"$fakes/go" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_DIR/go.log"
case "$*" in
  "list -m -f {{.Version}} github.com/backbar-dev/circuit") echo v0.0.0-check ;;
  "run ./cmd/handover "*)
    while [ "$#" -gt 1 ]; do
      if [ "$1" = -o ]; then printf 'fixture\n' > "$2"; exit $?; fi
      shift
    done
    exit 1 ;;
  "env GOVERSION") echo go1.27.4 ;;
esac
exit 0
SH
cat >"$fakes/make" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_DIR/make.log"
exit 0
SH
cat >"$fakes/docker" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_DIR/docker.log"
case "$1" in
run)
  case " $* " in *" --name app-ci "*) printf '%s\n' "$@" > "$FAKE_DIR/run.args" ;; esac
  echo cafe ;;
create) echo cafe ;;
cp) last=""; for a in "$@"; do last="$a"; done; : > "$last" ;;
exec) case " $* " in *" -routes "*) printf 'GET /notes role user\n' ;; esac ;;
inspect) echo 10001 ;;
esac
exit 0
SH
cat >"$fakes/curl" <<'SH'
#!/bin/sh
for a in "$@"; do last="$a"; done
printf '%s\n' "$last" >> "$FAKE_DIR/curl.log"
case "$last" in */dev/identity) printf 404 ;; *) printf 401 ;; esac
SH
printf '#!/bin/sh\nexit 0\n' >"$fakes/sleep"
chmod +x "$fakes"/*

# The fake curl only answers HTTP probes. Keep registration local and
# check that the validator receives the file written by the fake Go tool.
cat >"$work/register-app.py" <<'PYTHON'
import os
from pathlib import Path
import sys

if len(sys.argv) != 3 or sys.argv[1] != "--check" or Path(sys.argv[2]).read_text() != "fixture\n":
    sys.exit("expected --check and the handover output")
(Path(os.environ["FAKE_DIR"]) / "handover.checked").touch()
PYTHON

# runci <name>: a copy, ci.sh, and its logs in $work/<name>.
runci() {
  local name=$1 app="$work/$1/app"
  mkdir -p "$work/$name/fake" "$app"
  (cd "$root" && git ls-files -z | xargs -0 tar -cf -) | tar -xf - -C "$app"
  printf '#!/bin/sh\nexit 0\n' >"$app/scripts/standalone-check.sh"
  set +e
  (cd "$app" && PATH="$fakes:$PATH" FAKE_DIR="$work/$name/fake" REGISTER_APP="$work/register-app.py" SKIP_MUTATE=1 scripts/ci.sh) >"$work/$name/out" 2>&1
  echo $? >"$work/$name/code"
  set -e
}
arg_after() { awk -v k="$2" 'p {print; exit} $0 == k {p=1}' "$1"; }
assert_probe_port() {
  local dir=$1 port=$2
  [[ -f "$dir/fake/handover.checked" ]] || fail "handover output was not checked"
  [[ "$(arg_after "$dir/fake/run.args" -p)" == "127.0.0.1:$port:8080" ]] || fail "wrong probe port mapping"
  printf 'http://127.0.0.1:%s/dev/identity\nhttp://127.0.0.1:%s/notes\n' "$port" "$port" > "$dir/want.urls"
  cmp "$dir/want.urls" "$dir/fake/curl.log" || fail "probe URLs do not match the published port"
}

# --- The default smoke port.
runci default
d="$work/default"
[[ "$(cat "$d/code")" == 0 ]] || { tail -30 "$d/out" >&2; fail "ci.sh failed with the stand-in tools"; }
assert_probe_port "$d" 18080
[[ -f "$d/fake/run.args" ]] || fail "the locked-down probe never started the image"
grep -E 'cmd/kitgate@' "$d/fake/go.log" >"$d/kitgate" || fail "kitgate did not run"
grep -q -- '-image app:ci' "$d/kitgate" || fail "kitgate did not run on the image CI built: $(cat "$d/kitgate")"
grep -q -- '-matrix' "$d/kitgate" && fail "kitgate was given a matrix other than the app's own: $(cat "$d/kitgate")"
[[ "$(grep -c '^build ' "$d/fake/docker.log")" == 1 ]] || fail "ci.sh built more than one image:
$(grep '^build ' "$d/fake/docker.log")"

# --- A configured smoke port, with leading zeros.
CI_SMOKE_HTTP_PORT=0043210 runci custom
d="$work/custom"
[[ "$(cat "$d/code")" == 0 ]] || { tail -30 "$d/out" >&2; fail "ci.sh failed with CI_SMOKE_HTTP_PORT set"; }
assert_probe_port "$d" 43210

# Invalid input stops before the Go tool, make or Docker can write or clean up.
mkdir "$work/invalid"
for value in '' 0 65536 -1 1e2 '80:80' 999999999999999999; do
  if (cd "$d/app" && CI_SMOKE_HTTP_PORT="$value" PATH="$fakes:$PATH" FAKE_DIR="$work/invalid" scripts/ci.sh) > "$work/invalid.out" 2>&1; then
    fail "ci.sh accepted an invalid smoke port"
  fi
  grep -q 'CI_SMOKE_HTTP_PORT must be a decimal port' "$work/invalid.out" || fail "missing port diagnostic"
  [[ -z "$(ls -A "$work/invalid")" ]] || fail "ci.sh ran tools before validating the port"
done

echo "check-ci-plumbing: ok"
