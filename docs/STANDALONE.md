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
| Backups | The nightly backup includes separate copies of the database and the hourly snapshot. Backbar checks the backup repository weekly. | The hourly snapshot stays on the host until you copy it off. |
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

In a nightly Backbar backup, check the copy of the live database for
the last known save. Backbar uses SQLite to take a consistent copy.
With the default paths, this is `app.db` at the root of the volume.
The hourly copy in `snapshot/app.db` can be missing that save even
when both files open successfully.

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

Prepare a fresh backup folder each night, readable only by its owner
(mode `0700`). Keep it outside the repository and the live volumes.
For example, with that folder at `/backup` on the host, copy the app's
hourly snapshot from `deploy/standalone/`.

```sh
docker compose cp starterapp:/data/snapshot/app.db /backup/app.db
```

Authelia keeps second-factor secrets in a live SQLite database,
`/var/lib/authelia/db.sqlite3` on the `authelia_data` volume. A file
copy can miss a saved change. Use [SQLite’s online backup](https://www.sqlite.org/backup.html)
instead. Use a trusted backup environment with the SQLite command-line
tools installed, the volume mounted at `/var/lib/authelia` and the same
private folder at `/backup`. The Authelia image need not contain `sqlite3`.

```sh
umask 077
sqlite3 -readonly /var/lib/authelia/db.sqlite3 '.backup /backup/authelia.db'
```

If either command fails, stop and keep the previous backup. Encrypt both
copies before sending them off the host. Keep `.env`, `app.env`,
`authelia/users.yml` and `authelia.env` separately in the password manager.
You need the `AUTHELIA_STORAGE_ENCRYPTION_KEY` from the matching
`authelia.env` to recover the authenticators.

### Restoring sign-in

1. Close the app and the sign-in address to everyone except the operator.
   Keep them closed through the checks. From `deploy/standalone/` run
   `docker compose stop authelia` and confirm it has stopped. Check that
   the decrypted backup opens and that you have the matching storage key
   before replacing anything.
2. Preserve the current database and any journal files together in a
   separate protected folder. With Authelia still stopped, clear the old
   `db.sqlite3-wal`, `db.sqlite3-shm` and `db.sqlite3-journal` files from
   `authelia_data`. Restore the decrypted online backup as `db.sqlite3`
   there, owned by `65530:65530` with mode `0600`. If any step fails,
   leave Authelia stopped.
3. Set the matching storage key in `authelia.env`. Use the current
   `authelia/users.yml` for people, passwords and groups. An older copy
   can bring back a removed person or role. Reapply any removals before
   starting the service.
4. Run `docker compose up -d --no-deps --force-recreate authelia`.
   The database can bring back a second factor removed since the backup.
   Revoke it again before allowing anyone else in. If you cannot account
   for the changes since the backup, keep the site closed.
5. In a fresh browser session, sign in with an existing second factor
   and check access to the app. Check that revoked access stays revoked
   before reopening. Rehearse this on an isolated copy with a fictional
   account and the same factor before relying on the backup.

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
