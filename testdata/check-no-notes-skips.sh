#!/usr/bin/env bash
# check-no-notes-skips.sh: the template's notes-specific perf and query-plan
# tests skip, with their reason, on an app whose backbar.yaml declares no notes
# table, rather than failing (Gas #57). The make perf script itself is
# covered by perf/perftest.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
fail() { echo "check-no-notes-skips: $*" >&2; exit 1; }

bare="$work/bare"
mkdir "$bare"
(cd "$root" && git ls-files -z | xargs -0 tar -cf -) | tar -xf - -C "$bare"
cd "$bare"
perl -0pi -e 's{^  records:\n    - table: notes\n(?:      .*\n)+}{}m' backbar.yaml
grep -q 'table: notes' backbar.yaml && fail "could not drop the notes record from the copy's backbar.yaml"
git init -q && git add -A && git -c user.name=check -c user.email=check@example.invalid -c commit.gpgsign=false commit -q -m bare
echo "The notes-specific tests on a copy with no notes record"
# CI runs the complete perf suite on the starter. On this copy exercise the
# tests that read the notes declaration, without repeating the load harness.
check_skips() {
  local package=$1 pattern=$2
  PERF_HARNESS=1 go test -tags kittest -count=1 -v -run "$pattern" "$package" >"$work/bare.log" 2>&1 \
    || { tail -n 30 "$work/bare.log" >&2; fail "$package failed without the notes record"; }
  # These tests check the declaration before t.Parallel. Go prints the
  # reason immediately before the SKIP line.
  grep -B1 -- '--- SKIP:' "$work/bare.log" | grep -Fq 'backbar.yaml declares no notes table' \
    || fail "$package did not skip with the reason that the notes record is absent"
}

check_skips ./perf/perftest '^Test(Baseline|DataIsTheAppsDatabase|MakeSeed)'
check_skips ./perf/plantest '^Test'
check_skips ./internal/web '^TestQueryPlans$'

echo "check-no-notes-skips: ok"
