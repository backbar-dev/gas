#!/usr/bin/env bash
# check-init-links.sh: init.sh renames the template's module path to the
# app's, but links that name the template or the kit must keep naming them.
# The app's README says the app came from the template, with a link to it.
# init.sh also writes the time zone it is given into the server bundle, and
# refuses a zone the app would refuse, or a design it does not offer, before
# changing anything. A new app keeps its own palette unless its author
# chooses a pack. init.sh keeps the development key set in testdata/, and
# removes the rest of that folder, which holds the template's own checks.
# The check runs init.sh in a copy of this checkout and reads the result.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
fail() { echo "check-init-links: $*" >&2; exit 1; }

copy() { mkdir "$1"; (cd "$root" && git ls-files -z | xargs -0 tar -cf -) | tar -xf - -C "$1"; }

# A refusal must leave the entire copy available for another attempt.
copy "$work/original"
copy "$work/retry"
for invalid in starterapp rota--demo auth-portal longtitle backslash; do
  title=Rota
  if [[ "$invalid" == backslash ]]; then title='Ward\rota'; fi
  if [[ "$invalid" == longtitle ]]; then title="$(printf '%0201d' 0)"; fi
  if (cd "$work/retry" && scripts/init.sh --offline --yes --name "$invalid" --title "$title" \
    --module github.com/example-owner/rota --time-zone UTC \
    --contact "Check Person" --contact-email check@example.org \
    --organisation "Check Hospital" >"$work/retry.log" 2>&1); then
    fail "init.sh accepted $invalid"
  fi
  diff -qr "$work/original" "$work/retry" || fail "init.sh changed the copy before refusing $invalid"
done

# An invalid declaration must leave all previous outputs intact.
perl -0pe 's/^site:\n(?:[ \t]+.*\n)+/site: false\n/m' "$work/original/backbar.yaml" >"$work/retry/backbar.yaml"
if (cd "$work/retry" && make generate >"$work/generate.log" 2>&1); then
  fail "make generate accepted site: false"
fi
grep -Fq '$.site: expected object' "$work/generate.log" || { cat "$work/generate.log" >&2; fail "expected a site error"; }
early_outputs=(deploy/apps/starterapp/starterapp.caddy design-docs/connections.md design-docs/records.md)
for output in "${early_outputs[@]}" deploy/declaration.json deploy/data.json Dockerfile; do
  cmp "$work/original/$output" "$work/retry/$output" || fail "a failed generation changed $output"
done

# A read-only stdout must fail generation even when the data is valid.
(cd "$work/original" && go build -o "$work/render" ./cmd/server)
for flag in -caddy -connections -records -declaration -data-definition -data-labels -routes; do
  "$work/render" "$flag" >/dev/null
  if "$work/render" "$flag" 1<"$work/original/backbar.yaml" 2>"$work/write.log"; then
    fail "$flag ignored a failed write"
  fi
done

# A blocked final destination must leave earlier outputs intact.
cp "$work/original/backbar.yaml" "$work/retry/backbar.yaml"
rm "$work/retry/deploy/declaration.json"
mkdir "$work/retry/deploy/declaration.json"
for output in "${early_outputs[@]}"; do
  printf 'Previous output: %s\n' "$output" >"$work/retry/$output"
done
if (cd "$work/retry" && make generate >"$work/blocked-output.log" 2>&1); then
  fail "make generate accepted a directory at deploy/declaration.json"
fi
for output in "${early_outputs[@]}"; do
  printf 'Previous output: %s\n' "$output" | cmp - "$work/retry/$output" \
    || fail "a blocked declaration destination changed $output"
done

bad="$work/bad"
copy "$bad"
if (cd "$bad" && scripts/init.sh --offline --yes --name rota --title "Rota" \
  --module github.com/example-owner/rota --time-zone Australia/Nowhere \
  --contact "Check Person" --contact-email check@example.org \
  --organisation "Check Hospital" >"$work/bad.log" 2>&1); then
  fail "init.sh accepted the time zone Australia/Nowhere"
fi
grep -Fq 'TIME_ZONE must name a time zone' "$work/bad.log" || { cat "$work/bad.log" >&2; fail "init.sh refused the time zone without saying why"; }
grep -q '^name: starterapp$' "$bad/backbar.yaml" || fail "init.sh changed the copy before refusing the time zone"

rm -rf "$bad"; copy "$bad"
if (cd "$bad" && scripts/init.sh --offline --yes --name rota --title "Rota" \
  --module github.com/example-owner/rota --time-zone UTC --pack plaid \
  --contact "Check Person" --contact-email check@example.org \
  --organisation "Check Hospital" >"$work/bad.log" 2>&1); then
  fail "init.sh accepted the design plaid"
fi
grep -q 'design must be own' "$work/bad.log" || { cat "$work/bad.log" >&2; fail "init.sh refused the design without saying why"; }
grep -q '^name: starterapp$' "$bad/backbar.yaml" || fail "init.sh changed the copy before refusing the design"

# Exercise a real operator pack. A successful setup alone could hide a
# fallback to the palette if the offered name no longer exists in Label.
# The legal app name on must stay text in the declaration and Compose.
init_operator() {
  (cd "$1" && scripts/init.sh --offline --yes --name on --title "Rota" \
    --pack helm --contact "Check Person" --contact-email check@example.org \
    --organisation "Check Hospital") >"$work/operator.log" 2>&1 \
    || { tail -40 "$work/operator.log" >&2; fail "operator setup failed"; }
}
copy "$work/operator"
printf 'schema: 1\ncomponent: Rota\n# starterapp\n' >"$work/author.yaml"
cp "$work/author.yaml" "$work/operator/capabilities.yaml"
init_operator "$work/operator"
cmp "$work/author.yaml" "$work/operator/capabilities.yaml" || fail "setup changed the app's own feature register"
grep -Fxq '  "on":' "$work/operator/deploy/apps/on/docker-compose.yml" || fail "the server service lost its name"
grep -Fxq 'name: "on"' "$work/operator/deploy/standalone/docker-compose.yml" || fail "the standalone project lost its name"
grep -Fxq 'pack helm' "$work/operator/brand/pack/SOURCE" || fail "the operator pack was not installed"
grep -Fxq '  name: helm' "$work/operator/brand/brand.yaml" || fail "the operator pack was not selected"

# An unavailable release must leave a buildable app with its own palette.
copy "$work/unavailable"
perl -pi -e 's/^  version: .*/  version: v0.0.0-unavailable/' "$work/unavailable/brand/brand.yaml"
GOPROXY=off init_operator "$work/unavailable"
grep -Fxq '  name: ""' "$work/unavailable/brand/brand.yaml" || fail "the missing pack is still selected"
diff -qr "$root/brand/pack" "$work/unavailable/brand/pack" || fail "the empty pack folder changed"
cmp "$root/brand/brand.css" "$work/unavailable/brand/brand.css" || fail "the palette was not restored"

app="$work/app"
copy "$app"
(cd "$app" && TIME_ZONE=Australia/Melbourne scripts/init.sh --offline --yes --name rota --title "O'Brien's rota: #1" \
  --module github.com/example-owner/rota \
  --contact "Studio #3" --contact-email "o'brien@example.org" \
  --organisation "O'Brien's Co-op #12" >"$work/init.log" 2>&1) \
  || { tail -40 "$work/init.log" >&2; fail "init.sh failed"; }

grep -Fq 'make run' "$work/init.log" || fail "the trial lost its local start command"
if grep -Eq 'git remote add|gh secret set|make image-access' "$work/init.log"; then
  fail "offline setup gave deployment steps for a trial repository"
fi

for project in "$app" "$work/operator"; do
  [[ ! -e "$project/internal/web/public_starter_test.go" && ! -e "$project/internal/web/public_starter.go" &&
     ! -e "$project/internal/web/templates/hosted/starter.html" ]] || fail "the new app inherited the hosted starter example"
  grep -Fq 'href="/notes">Open the shared notes' "$project/internal/web/templates/home.html" \
    || fail "the public home page must describe the same action before and after sign-in"
  if grep -Eq 'Replace this page|docs/RECIPES[.]md' "$project"/internal/web/templates/{home,notes}.html; then
    fail "the shared notes example shows instructions for its author"
  fi
done

cd "$app"
grep -Fxq "title: 'O''Brien''s rota: #1'" design-docs/_index.md || fail "incorrect design title"
grep -Fxq "title: 'O''Brien''s rota: #1'" backbar.yaml || fail "incorrect declaration title"
grep -Fxq "contact: 'Studio #3'" design-docs/_index.md || fail "incorrect design contact"
grep -Fxq "decided-by: 'Studio #3'" design-docs/_index.md || fail "incorrect decision maker"
grep -Fxq "organisation: 'O''Brien''s Co-op #12'" brand/brand.yaml || fail "incorrect organisation"
grep -Fxq "contact_email: 'o''brien@example.org'" brand/brand.yaml || fail "incorrect contact address"
grep -Fxq '#MAIL_FROM=rota@example.org' deploy/apps/rota/.env.example \
  || fail "the example sender must use the app name even when the title contains punctuation"
grep -A1 -Fx '  - name: TIME_ZONE' backbar.yaml | grep -Fxq '    default: "Australia/Melbourne"' \
  || fail "the app declaration lost the chosen time zone"
for example in deploy/apps/rota/.env.example deploy/standalone/app.env.example; do
  grep -Fxq 'TIME_ZONE=Australia/Melbourne' "$example" || fail "incorrect time zone in $example"
done
grep -q '^  name: ""$' brand/brand.yaml || fail "init.sh with --yes named a pack; a new app keeps its own palette unless its author chooses a pack"
[[ ! -e capabilities.yaml ]] || fail "setup left Gas features in the app's register"
[[ ! -e internal/web/v1_golden_test.go && ! -e brand/v1_golden_test.go ]] || fail "init.sh left the template's version 1 golden tests in the app"
others="$(find testdata -mindepth 1 2>/dev/null || true)"
[[ -z "$others" ]] || fail "init.sh left the template's own checks in testdata/:
$others"
# The app has a proxy subnet of its own, the same in the server bundle and
# the standalone profile, with Caddy at .2 and the app told so.
n="$(sed -n 's|^# scaffold-proxy-subnet: 10\.232\.\([0-9]*\)\.0/24$|\1|p' deploy/apps/rota/docker-compose.yml)"
[[ "$n" =~ ^[0-9]+$ ]] && (( n >= 128 && n <= 254 )) || fail "init.sh gave the app the proxy subnet '$n', not one from 128 to 254"
[[ "$(grep -c '10\.232\.' deploy/apps/rota/docker-compose.yml)" == "$(grep -c "10\.232\.$n\." deploy/apps/rota/docker-compose.yml)" ]] \
  && [[ "$(grep -c '10\.232\.' deploy/standalone/docker-compose.yml)" == "$(grep -c "10\.232\.$n\." deploy/standalone/docker-compose.yml)" ]] \
  || fail "the server bundle and the standalone profile do not both use 10.232.$n.0/24 throughout"
grep -qx "      BACKBAR_PROXY_ADDRESS: 10.232.$n.2" deploy/apps/rota/docker-compose.yml \
  && grep -qx "      BACKBAR_PROXY_ADDRESS: 10.232.$n.2" deploy/standalone/docker-compose.yml \
  && grep -qx "        ipv4_address: 10.232.$n.2" deploy/standalone/docker-compose.yml \
  || fail "the app is not told Caddy's address, 10.232.$n.2, in both profiles"
grep -q '^module github.com/example-owner/rota$' go.mod || fail "go.mod does not name the app's module path"
# The app's module path can sort on either side of the Label imports.
unformatted="$(gofmt -l .)"
[[ -z "$unformatted" ]] || fail "the new app needs gofmt after the module rename:
$unformatted"
grep -q '(https://github.com/backbar-dev/gas)' README.md \
  || fail "the README's link to the template no longer names backbar-dev/gas"
grep -q '(https://github.com/backbar-dev/circuit)' README.md \
  || fail "the README's link to the kit no longer names backbar-dev/circuit"
grep -q 'uses: backbar-dev/circuit/.github/workflows/app-ci.yml@' .github/workflows/ci.yml \
  || fail "CI no longer calls the kit's workflow"
left="$(grep -rn 'github\.com/backbar-dev/gas' . --exclude-dir=.git \
  | grep -v 'https://github\.com/backbar-dev/gas' || true)"
[[ -z "$left" ]] || fail "the template's module path survives outside a link to the template:
$left"

echo "check-init-links: ok"
