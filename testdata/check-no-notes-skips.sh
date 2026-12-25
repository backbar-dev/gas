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
PERF_HARNESS=1 go test -tags kittest -count=1 -v ./perf/... >"$work/bare.log" 2>&1 \
  || {
    grep -E -m 40 -- '--- FAIL|^FAIL' "$work/bare.log" >&2 || true
    tail -n 30 "$work/bare.log" >&2
    fail "the perf tests failed on an app with no notes record, rather than skipping"
  }
PERF_HARNESS=1 go test -tags kittest -count=1 -v -run '^TestQueryPlans$' ./internal/web >>"$work/bare.log" 2>&1 \
  || { tail -30 "$work/bare.log" >&2; fail "TestQueryPlans failed on an app with no notes record, rather than skipping"; }
skips="$(grep -A1 -- '--- SKIP' "$work/bare.log" | grep -v -- '--- SKIP' | grep -v '^--$' || true)"
[[ -n "$skips" ]] || fail "no test skipped on an app with no notes record"
grep -qi 'notes' <<<"$skips" || fail "the skips do not say that the app has no notes record:
$skips"
# go test -v prints a non-parallel test's log just before its SKIP line.
grep -B1 -- '--- SKIP: TestQueryPlans' "$work/bare.log" | grep -q 'declares no notes table' \
  || fail "TestQueryPlans did not skip, with its reason, on an app with no notes record"

echo "check-no-notes-skips: ok"
