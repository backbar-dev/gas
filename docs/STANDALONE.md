# Running the app without the platform

The app can run on any Linux host with Docker, without the platform
and its sign-in gateway. The files in `deploy/standalone/` start the app
alongside Caddy, which serves it over HTTPS, and Authelia, which signs
people in.

For this profile, Caddy reads `deploy/apps/starterapp/starterapp.caddy`,
which `make generate` builds from the app's code. On Backbar, Machine
generates each copy's routes from `backbar.yaml` and `backbar-decisions.yaml`
as described in [Deploying the app](DEPLOYING.md).

`scripts/standalone-check.sh` starts this profile with test people and checks
its boundary. `make standalone` and `make ci` run the check on your computer,
and the template's CI runs it on every change to the template.

## What changes without the platform

| | On the platform | In this profile |
|---|---|---|
| Signing in | The gateway signs people in with a one-time code sent by email. | Authelia signs people in with a password and an authenticator app. Only the people listed in `users.yml` can sign in. |
| Who holds each role | The platform owner sets each role on the gateway's admin pages, by domain, list or named person. | Each person's groups in `users.yml` are their roles. A group gives the same role in every app on the host. |
| Guests, network access and break-glass cards | The gateway offers all three. | None of the three exists. A page that a network or a card could open on the platform needs a signed-in person here. |
| Signed identity | The gateway signs every identity it sends, and an app set to enforce refuses any identity the gateway did not sign. | Signed identity is off. The app trusts the identity headers because Caddy is the only way in, as the next section explains. |
| The host | The platform hardens the host to CIS Level 2, audits it, and applies security updates. | The host's owner hardens and updates the host. |
| Backups | Machine uses SQLite to take a consistent copy of the database for the scheduled backup. Backbar checks the backup repository weekly. | The hourly snapshot stays on the host until you copy it off. |
| Deploying | Once push to deploy is on, each push to `main` reaches the server within about fifteen minutes. | You pin the new image and restart the app. |
| Updates | Renovate keeps every image on the server current. | Renovate proposes new Caddy and Authelia images in the app's repository, and you apply them on the host. |
| Alerts and logs | The platform sends alerts, keeps the access log and exports the logs. | Docker keeps each container's log on the host. |
| Health information | The server's compliance pack records the safeguards. | You meet the obligations for health information yourself. |
| The containers | Every container runs as a non-root user, with no capabilities, a read-only file system and memory limits. | The containers carry the same hardening. |
| The app's own checks | The app checks every role, every record rule and every write's origin. | The app makes the same checks. |

## Setting it up

If you started with `--offline`, follow [Deploying](../README.md#deploying)
in your app’s README first. The trial’s image name may be a placeholder.
Use the deployment files from the repository that published your app.

1. **Prepare the host.** Any Linux host with Docker Engine and Compose
   v2.24 or later will do. Point two DNS names at the host:
   `starterapp.<DOMAIN>` for the app and `auth.<DOMAIN>` for Authelia. Open
   ports 80 and 443.
2. **Copy the files.** Copy `deploy/standalone/` and
   `deploy/apps/starterapp/` from the app's repository to the host, side by
   side under one `deploy/` folder. Run the commands below in
   `deploy/standalone/`.
3. **Fill in the settings.** Copy each example file, then edit the copy:

   ```sh
   cp .env.example .env
   cp authelia.env.example authelia.env
   cp app.env.example app.env
   cp authelia/users.yml.example authelia/users.yml
   ```

   Set `DOMAIN` and `ACME_EMAIL` in `.env`. Replace each value in
   `authelia.env` with the output of `openssl rand -hex 32`, and keep a copy
   in the password manager. Set `PUBLIC_URL` in `app.env` to
   `https://starterapp.<DOMAIN>`.
4. **Pin the app's image.** Use the image from the successful `main` build
   for the commit you want to run. For a private image, sign in on the
   host with `docker login ghcr.io` and a token that can read packages.

   Run `docker buildx imagetools inspect IMAGE:sha-COMMIT`. Replace `IMAGE`
   with the full image name from that build and `COMMIT` with the full
   commit ID. Copy the top-level `Digest`. In `docker-compose.yml`, set the
   `image` of the `starterapp` service to `IMAGE@DIGEST`, including the
   `sha256:` prefix in the digest.
5. **List the people.** Each person in `authelia/users.yml` needs a password
   hash, an address and their groups; the example file says how to make a
   hash. Everyone who may use the app belongs in the `user` group, and an
   administrator belongs in `admin` as well. Group names must use only
   lower-case letters, digits, hyphens and underscores, because the app
   refuses a request that carries any other role name.
6. **Start the stack** with `docker compose up -d`. Caddy obtains the
   certificates from Let's Encrypt when the stack starts.
7. **Add an authenticator for each person.** Each person signs in at
   `https://auth.<DOMAIN>` with their password, and Authelia then asks them
   to add an authenticator app. Before that, Authelia sends the person a
   one-time code by email. Until SMTP is set up under `notifier` in
   `authelia/configuration.yml`, Authelia writes the code to a file instead,
   and you can read it with
   `docker compose exec authelia cat /var/lib/authelia/notification.txt`.

After a change to `users.yml`, restart Authelia with
`docker compose restart authelia`. To update the app, pin the new digest in
`docker-compose.yml`, then run `docker compose up -d`.

## The trust boundary

The app learns who is signed in from three request headers: `Remote-Email`,
`Remote-User` and `Remote-Roles`. On every page that needs a role, Caddy
deletes any identity header the client sent, asks Authelia who is signed in,
and copies Authelia's answer into those three headers. Caddy then refuses a
person who does not hold the page's role, and the app checks the role again
itself. On a public page, Caddy deletes the identity headers and Authelia's
session cookie, and the app ignores any that remain.

Signed identity is off in this profile. On the platform, the gateway also signs
each identity, so an app set to enforce can refuse a request that reached it
by any path other than the gateway. Authelia does not sign identities, so here
the app accepts the headers only on a connection from Caddy's address. The
headers can be trusted only because Caddy is the only way to reach the app:

- The app publishes no port.
- The app's network is shared only with Caddy and has no route to the
  internet.
- Caddy has a fixed address on the app's network, and the app believes the
  identity headers from that address alone. `docker-compose.yml` sets the
  address as `BACKBAR_PROXY_ADDRESS`, and the app does not start without it.

A container added to the app's network is refused if it claims an identity.
Anyone who can send a request from Caddy's address, such as someone with root
on the host, can still claim to be anyone. Keep the app's
network to the app and Caddy, and treat anyone with root on the host as able
to read and change everything the app holds.

A group in `users.yml` gives the role of that name in every app on the host
that declares it. If two apps on one host need different administrators, run
a separate Authelia for each app, or give the roles different names in each
app's `backbar.yaml`.

## Moving the data

By default, the app stores its data in `/data/app.db` on the `app_data`
volume and writes an hourly snapshot to `/data/snapshot/app.db`. If your
app sets `SQLITE_PATH` or `SNAPSHOT_PATH`, use those paths in the steps
below.

For a planned move from a running server, check the last save in the
hourly snapshot before moving it. Copying the live file during a write
can leave you with an unusable database.

For a restore from Backbar, check the backup settings for that
installation. The Compose example selects the whole data volume and
excludes the app's hourly copy. Machine uses SQLite to take a consistent
copy and restores `app.db` to the volume root. After changing these settings
on an existing installation, run a backup and check that a test restore
puts `app.db` at the volume root.

If an older backup contains only `snapshot/app.db`, keep the original
backup and check the copy for the last known save. If a save is missing,
stop and find a newer copy. Before the app starts, remove any `app.db-wal`
and `app.db-shm` at the volume root, then copy the checked file to
`app.db` there, with the owner and mode the app needs.
The app does not read `snapshot/app.db`, and its next hourly copy
replaces that file.

### Bringing the data from the platform

The starter shares notes with everyone in the `user` group and does not
record who wrote them. Before moving any owned or assigned records,
including shared records that only their owner can edit, check every
address stored as an owner or an assignee. Circuit gives access to
whoever signs in with that address. Confirm that the same person will
use that exact lower-case address on the new host. If anyone has left,
do not give their address to anyone else. Stop if a match is uncertain
or an address contains capitals. Have the address corrected first.

Set up the new host with only the person checking the move in
`authelia/users.yml`. Give that person only their usual groups. Keep
everyone else on the old host until the checks below are complete. If
the new host is already running, restart Authelia with
`docker compose restart authelia` before copying the data, and confirm
that nobody else can sign in.

Pause edits and leave the source app running. For the starter's shared
notes, ask the platform owner to check the last save in the live database.
Use `sqlite3` on the source host, in the mounted directory containing
the live `app.db`. Run the query as root or as the app’s user.
The app image has no `sqlite3`. This read-only query
shows the note number and UTC time without printing the note. Stop the
move if the query fails at any point.

```sh
sqlite3 -readonly app.db 'SELECT id, created_at FROM notes ORDER BY id DESC LIMIT 1;'
```

Ask for both values and an hourly snapshot of that app taken after the
save. On a fresh destination, put it in `deploy/standalone/` as `app.db`
and run the query on the destination host in that folder. If either value
differs or a note you expect is missing, stop and check the next hourly
snapshot. For any other schema, compare the last save on both sides.

Once you have verified the snapshot, ask the platform owner to stop
the source app and run the query on the source host once more. If
either value has changed, restart the source app, wait for a newer
snapshot and repeat the checks. Otherwise keep the source app stopped.

The following commands replace the destination database.
Run them from `deploy/standalone/` once you have verified the copy.

```sh
docker compose stop starterapp
docker compose run --rm --no-deps -v "$PWD/app.db:/in/app.db:ro" --entrypoint sh volume-init \
  -c 'rm -f /app-data/app.db-wal /app-data/app.db-shm && cp /in/app.db /app-data/app.db && chown 65532:65532 /app-data/app.db'
docker compose up -d
```

Have the checker open the new app and confirm that the last saved note
is visible. For an app with owned records, check which ones the person
can see and, where applicable, edit. The checker can only verify their
own access. Confirming each address before the move protects everyone
else’s records. Keep edits paused. If anything
differs, keep the new host closed. After the checks pass, add the other
confirmed people to `authelia/users.yml` with their own groups and exact lower-case
addresses. Restart Authelia as above and resume edits on the new host only.

### Backing up

The app makes an hourly snapshot. Authelia keeps the secrets for second
factors in a live database on the `authelia_data` volume. Copying that
file while it is open can miss a change. Use [SQLite’s online backup](https://www.sqlite.org/backup.html).

Run these commands on the Linux host from `deploy/standalone/`, in a
private root shell with access to the same Docker Engine and Compose
project. Use a separate shell. The commands use `set -eu`, so an
error can close it. Stop there. Before resuming, return to this directory
and check the printed folder name. A new shell has forgotten the old
shell’s variables. Prepare an encrypted disk with a private
`/backup` folder outside the repository. Build the helper once. The
[Alpine package](https://pkgs.alpinelinux.org/package/v3.22/main/x86_64/sqlite)
supplies `sqlite3`. The Authelia image has no `sqlite3`.

```sh
docker build -t local/signin-backup - <<'EOF'
FROM alpine:3.22.2@sha256:4b7ce07002c69e8f3d704a9c5d6fd3053be500b7f1c69fc0d80990c2ad8dd412
RUN apk add --no-cache sqlite
EOF
```

Each night make a new folder. Keep the earlier copies. The helper mounts
the sign-in volume read-only and runs as root without networking.
Set the journal mode on the new copy so it can open on its own.
For the default project the volume is `starterapp_authelia_data`. Look
it up on the running container so a different project name works too.

```sh
set -eu
umask 077
dest=$(mktemp -d "/backup/$(date -u +%Y%m%d)-XXXXXXXX")
echo "$dest"
docker compose cp starterapp:/data/snapshot/app.db "$dest/app.db"
test -s "$dest/app.db"
volume=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/authelia"}}{{.Name}}{{end}}{{end}}' "$(docker compose ps -q authelia)")
test -n "$volume"
docker run --rm --pull=never --network none --user 0:0 --cap-drop ALL --cap-add DAC_OVERRIDE \
  --mount "type=volume,src=$volume,dst=/source,readonly" \
  --mount "type=bind,src=$dest,dst=/out" local/signin-backup sh -ec '
    umask 077
    test -s /source/db.sqlite3
    sqlite3 -readonly /source/db.sqlite3 ".backup /out/authelia.db"
    test "$(sqlite3 /out/authelia.db "PRAGMA journal_mode=DELETE")" = delete
    test "$(sqlite3 -readonly /out/authelia.db "PRAGMA integrity_check")" = ok
    test "$(sqlite3 -readonly /out/authelia.db "SELECT count(*) FROM sqlite_schema")" -gt 0
  '
chmod 600 "$dest/app.db" "$dest/authelia.db"
```

A dated folder counts as a backup only if the whole block finished
without error. Keep it at mode `0700`. Encrypt both copies before
sending them off the host. Verify that you can decrypt both files.
Keep the encrypted backup outside the dated folder. Then remove these
plaintext copies. If `rmdir` reports other files, inspect them first.

```sh
set -eu
rm -- "${dest:?}/app.db" "$dest/authelia.db"
rmdir -- "$dest"
```

Keep `.env`, `app.env`, `authelia/users.yml` and `authelia.env`
separately in your password manager. Without the matching
`AUTHELIA_STORAGE_ENCRYPTION_KEY` you cannot recover the authenticators.

### Restoring sign-in

Rehearse on an isolated copy with a fictional person and an enrolled
authenticator. These steps restore sign-in on an existing installation.
Keep the app and sign-in closed on any error. Run the commands in the
same directory and kind of shell as for the backup. Work through one
block at a time. A shell that exits on error loses `work` and `set -eu`.

**Close both addresses.** Stop Caddy to end existing connections, then
stop Authelia. Confirm both show as stopped.

```sh
set -eu
docker compose stop caddy
docker compose stop authelia
docker compose ps -a
```

On a directly reachable host, save the rules in your hosting provider’s
firewall. For example, in [Hetzner Cloud](https://docs.hetzner.com/cloud/firewalls/faq/),
check all the firewalls attached to this server.
Keep SSH access. Temporarily replace every rule allowing web traffic
with just TCP 443 from the operator’s dedicated public address (one IPv4
`/32` or IPv6 `/128`). Block all other sources on TCP 80 and 443 and UDP
443 for both IP versions. If the address is shared, a proxy is in front
or another route into the host exists, leave Caddy stopped.

**Check the copy.** Use the storage key from the `authelia.env` that
matches the backup. Keep the current `authelia/users.yml`.
An old one can restore removed people, passwords and roles.

```sh
set -eu
umask 077
work=$(mktemp -d /backup/restore-XXXXXXXX)
echo "$work"
```

Decrypt the chosen sign-in backup as `$work/authelia.db`. Check it and
stage it beside the stopped database. If an earlier attempt left
`incoming` or `before-restore` on the volume, stop and inspect it.

```sh
set -eu
test -s "${work:?}/authelia.db"
chmod 600 "$work/authelia.db"
docker run --rm --pull=never --network none --user 0:0 --cap-drop ALL \
  --mount "type=bind,src=$work,dst=/in,readonly" local/signin-backup sh -ec '
    test "$(sqlite3 -readonly /in/authelia.db "PRAGMA integrity_check")" = ok
    test "$(sqlite3 -readonly /in/authelia.db "SELECT count(*) FROM sqlite_schema")" -gt 0
  '
docker compose run --rm --no-deps --entrypoint sh -v "$work:/in:ro" volume-init -ec '
  cd /authelia
  umask 077
  mkdir incoming
  cp /in/authelia.db incoming/db.sqlite3
  chmod 600 incoming/db.sqlite3
  chown 65530:65530 incoming/db.sqlite3 incoming
'
```

Run the [encryption check](https://www.authelia.com/reference/cli/authelia/authelia_storage_encryption_check/).
If it fails, the staged copy stays in `incoming`. Keep both services
stopped. Check the storage key, then repeat **only this check**. After
a shell exit, first set `work` to the exact folder printed above.
If you cannot verify this copy, see “Abandoning a staged copy” below.

```sh
set -eu
test -s "${work:?}/authelia.db"
docker compose run --rm --no-deps authelia --config /config/configuration.yml \
  storage encryption check --sqlite.path /var/lib/authelia/incoming/db.sqlite3
```

**Switch databases.** Proceed only if the encryption check reported
`SUCCESS` for the copy still in `incoming`. Keep the old database and
its journal files together. Move the checked copy into place and start
only Authelia. If the move fails, leave both services stopped. Inspect
`before-restore` before doing anything else.

```sh
set -eu
test -s "${work:?}/authelia.db"
docker compose run --rm --no-deps --entrypoint sh volume-init -ec '
  cd /authelia
  umask 077
  test -s incoming/db.sqlite3
  mkdir before-restore
  for f in db.sqlite3 db.sqlite3-wal db.sqlite3-shm db.sqlite3-journal; do
    if [ -e "$f" ]; then mv "$f" before-restore/; fi
  done
  mv incoming/db.sqlite3 .
  rmdir incoming
'
docker compose up -d --no-deps --force-recreate --wait authelia
```

**Reapply removals.** A factor removed after the backup works again.
A factor added later is lost. Compare your record of changes
with the current people and groups. For each affected person, run the
following lines and enter their username at the prompt.

```sh
printf 'Username from users.yml? '
IFS= read -r name
```

To revoke a restored authenticator app, run this command.

```sh
docker compose exec authelia authelia --config /config/configuration.yml \
  storage user totp delete -- "${name:?missing username}"
```

For a revoked passkey, list the person's keys. If you can identify exactly one
entry for the [key to remove](https://www.authelia.com/reference/cli/authelia/authelia_storage_user_webauthn_delete/),
enter its exact description at the prompt. Otherwise leave Caddy stopped.

```sh
docker compose exec authelia authelia --config /config/configuration.yml \
  storage user webauthn list -- "${name:?missing username}"
```

```sh
printf 'Key description? '
IFS= read -r description
```

Check the username and description before deleting. Authelia can report
success even for an unknown description. Compare the [second list](https://www.authelia.com/reference/cli/authelia/authelia_storage_user_webauthn_list/)
with the first. Only the intended key should be gone. After the last
key you should see “no WebAuthn credentials”.

```sh
docker compose exec authelia authelia --config /config/configuration.yml \
  storage user webauthn delete --description "${description:?missing description}" -- "${name:?missing username}"
docker compose exec authelia authelia --config /config/configuration.yml \
  storage user webauthn list -- "${name:?missing username}"
```

**Check before reopening.** If you cannot account for every change,
leave Caddy stopped. Wait several minutes for codes used just before
the restore to expire. With the firewall restriction still in place,
run `docker compose up -d --no-deps --wait caddy`. From another network,
check that neither address opens. If either opens, stop Caddy immediately.
From the operator’s address, use a fresh browser session to sign in with
the same retained factor and open the app. Check that revoked access
stays revoked. Stop Caddy if any check fails.

Only then put the original firewall rules back. Once you accept the
restore, check the printed work folder and keep the encrypted backup.
These commands remove the decrypted working copy and the previous
database. You lose the option to switch back to that database.
If cleanup stops partway, check the printed `/backup/restore-` folder
and repeat the block. Use the same folder for the same attempt.

```sh
set -eu
case "${work:?}" in
  /backup/restore-????????) ;;
  *) echo "Use the printed restore folder." >&2; exit 1 ;;
esac
test "$work" = "/backup/${work##*/}"
test ! -L "$work"
test ! -e "$work/app.db"
if [ -e "$work" ]; then
  test -d "$work"
  docker compose run --rm --no-deps --entrypoint sh volume-init -ec '
    cd /authelia
    test -s db.sqlite3
    test ! -e incoming
    test ! -L incoming
    test ! -L before-restore
    if [ -e before-restore ]; then
      cd ./before-restore
      rm -f db.sqlite3 db.sqlite3-wal db.sqlite3-shm db.sqlite3-journal
      cd ..
      rmdir before-restore
    fi
  '
  rm -f -- "$work/authelia.db"
  rmdir -- "$work"
else
  echo "The work folder is missing. Check the printed path and the volume."
fi
```

#### Abandoning a staged copy

Use this step only if you stopped **before the switch**. Keep both
services stopped. Confirm that `incoming` and the decrypted file in
`work` came from the failed attempt. Then remove them and go back to
“Check the copy”. If cleanup stops partway, repeat the block with
the same work folder.

```sh
set -eu
case "${work:?}" in
  /backup/restore-????????) ;;
  *) echo "Use the printed restore folder." >&2; exit 1 ;;
esac
test "$work" = "/backup/${work##*/}"
test ! -L "$work"
test ! -e "$work/app.db"
if [ -e "$work" ]; then
  test -d "$work"
  docker compose run --rm --no-deps --entrypoint sh volume-init -ec '
    cd /authelia
    test ! -e before-restore
    test ! -L before-restore
    test ! -L incoming
    if [ -e incoming ]; then
      cd ./incoming
      rm -f db.sqlite3 db.sqlite3-wal db.sqlite3-shm db.sqlite3-journal
      cd ..
      rmdir incoming
    fi
  '
  rm -f -- "$work/authelia.db"
  rmdir -- "$work"
else
  echo "The work folder is missing. Check the printed path and the volume."
fi
```

## Using oauth2-proxy instead of Authelia

Authelia is the profile's choice because it holds the people, their groups and
their second factor itself, so the profile needs nothing outside the host. An
organisation that already signs its staff in through an OpenID Connect
provider, such as Microsoft Entra ID or Google, may prefer oauth2-proxy in
front of that provider. The template does not test this arrangement. Three
changes adapt the profile:

- Replace the `authelia` service with oauth2-proxy, served at
  `auth.<DOMAIN>` with its cookie set for `.<DOMAIN>`, and started with
  `--reverse-proxy`, `--set-xauthrequest` and the provider's settings.
- In the Caddyfile's `authelia_role` snippet, send `forward_auth` to
  `oauth2-proxy:4180` with `uri /oauth2/auth`, copy
  `X-Auth-Request-Email>Remote-Email`, `X-Auth-Request-User>Remote-User` and
  `X-Auth-Request-Groups>Remote-Roles`, and redirect a 401 answer to
  `https://auth.<DOMAIN>/oauth2/start` with the page's address as `rd`.
- Make sure the provider sends groups named as the app's roles. A provider
  that sends group identifiers, as Entra ID does by default, needs app roles
  or a mapping set up on the provider first.
