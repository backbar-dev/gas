# Gas

Backbar lets small organisations run small, secure and inexpensive apps
built largely with AI help.
[How it fits together](https://github.com/backbar-dev/machine/blob/main/design-docs/how-it-fits-together.md) describes the whole platform. An app made from Gas
can run on Backbar or on a [separate Docker host](#portability).

Gas is a starting point for a small web app on Backbar: Go, htmx
and Alpine, SQLite, sign-in through the platform's gateway, design docs, and
the platform's checks already passing. The shared parts come from
[Circuit](https://github.com/backbar-dev/circuit), which Renovate keeps
up to date.

The template is meant to be safe to build on with an AI assistant. The kit
makes the risky things hard to write, and CI fails on the rest; `AGENTS.md`
sets out the rules in the form an assistant follows.

Before you start, read `docs/DECISIONS.md`. It sets out the seven decisions
that decide who can reach the app and what happens to the information in
it, with what each choice means, and the assistant goes through them with
you.

## Starting an app

You need Git, Go 1.21 or later and `make`. For a local trial without a
GitHub account, skip to the `--offline` instructions in step 2. The app's
`go.mod` names one exact Go release on its `toolchain` line, and Go
downloads that release the first time it runs; every `make` target and
every checking tool then uses it, as CI does. Docker is needed only to build
the image and run `make ci` in full, and Python with Playwright only to run
the browser check.

1. On GitHub, choose **Use this template**, then **Create a new
   repository**. A private repository suits most apps. Create it in the
   GitHub organisation that holds the server's other apps, if there is one
   (ask the platform owner to add you): the server's update bot then keeps
   the app's shared parts current, as "Keeping the app up to date" below
   describes. A repository under your own account works too, but you set up
   those updates yourself.
2. Clone your repository. From its root, run `BASE=$(git rev-parse HEAD)`
   to record the starter commit, then run `scripts/init.sh`. The script
   asks for the app's name, title, data class and time zone, your organisation
   and contact email, and who approves changes. It renames the app and runs
   the tests. Commit the result. Check setup as described below before
   pushing. CI runs on every push. If you use Backbar, agree on the app's web
   address with the platform owner [when you deploy it](docs/DEPLOYING.md).

   For a local trial without a GitHub account, start from a fresh copy.
   `--offline` skips GitHub setup. The clone still needs a connection, and
   Go may need to download the toolchain and dependencies.

   ```sh
   git clone --depth 1 https://github.com/backbar-dev/gas.git myapp
   cd myapp
   BASE=$(git rev-parse HEAD)
   scripts/init.sh --offline
   ```

   In this clone, `init.sh` removes the template remote, uses `example-owner`
   and leaves a TODO for the approver in `.github/CODEOWNERS`. Commit the setup
   locally before adding features. That gives you a starting point for
   [moving your work into your own repository](docs/README.app.md#deploying).

   In either case, [check setup against the starter](docs/RECIPES.md#changing-the-data-an-app-stores)
   with the `BASE` you recorded. Once setup is committed, run
   `BASE=$(git rev-parse HEAD)` again before starting the first feature.
3. Run the app with `make run` and open `http://127.0.0.1:8080/`. To change
   the home page description, edit `internal/web/templates/home.html`.
   The app embeds its templates, so press `Ctrl+C` in the terminal, run
   `make run` again and refresh the page.

   Open `http://127.0.0.1:8080/dev/identity` and choose who you are signed in as.
   Enter the roles that person holds in the app, separated by commas, such
   as `user` or `user,admin`. This stand-in for the sign-in service exists
   only in the local build.
4. Build the app. If you work with an AI assistant such as Claude Code, ask
   it to read `AGENTS.md` first; the rules there are the ones CI enforces.
   `docs/RECIPES.md` has worked examples of the usual changes: a new page,
   a database change, an outside service, email, a webhook and a scheduled
   job.
5. Before each push, run `make generate` and commit what changed, then run
   `make ci`, which runs everything CI runs.
6. For a local trial, [move your changes into your own repository](docs/README.app.md#deploying)
   before deploying. Once CI has published the image, choose a host. On Backbar,
   [hand the app to the platform owner](docs/DEPLOYING.md). On your own
   [Linux host with Docker](docs/STANDALONE.md#setting-it-up), use the
   deployment files from the repository that published the image.

## What you get

| Path | Holds |
|---|---|
| `backbar.yaml` | The app's name, title, data class and every outside connection |
| `internal/web/server.go` | Every route, each with its access level |
| `internal/web/templates/`, `static/` | Pages, styles and Alpine components |
| `internal/store/` | SQLite access and numbered migrations |
| `brand/` | Logo, icons, the palette or an organisation's pack, and fonts; a default brand fills every slot (see docs/DESIGN.md) |
| `deploy/apps/<name>/` | The app's deployment files. For a `backbar.yaml` copy, Machine generates the server files from the declaration and the owner's decisions |
| `deploy/standalone/` | Caddy, Authelia and the app for an ordinary Docker host, without the platform (`docs/STANDALONE.md`) |
| `deploy/declaration.json` | What the app holds, whom it sends information to and which pages it opens, generated for the image's label, which the server's policy check reads |
| `design-docs/` | Pages for the design docs site; `connections.md` and `records.md` are generated, and `access-matrix.md` says what each kind of reader may do with the app's records |
| `template-docs/` | Pages that explain the template itself on the docs sites; `scripts/init.sh` removes them from a new app |
| `compliance/` | Where a `health` app records that its safeguards are in place |
| `docs/SECURITY.md` | The app's security invariants and the tests that prove each |

## Keeping the app up to date

Updating Circuit in `go.mod` changes the library the app uses. To run the
GitHub checks from the same release, set the Circuit `uses:` lines in
`.github/workflows/ci.yml` and `.github/workflows/mutation.yml` to that
release’s full commit SHA.

Renovate proposes updates and can merge patch releases of Circuit’s Go
module once CI passes.
Review and merge minor and major releases and changes to either workflow.
If CI reports a generated file has changed, run `make generate` on the
update branch, commit the changes and push them.

- **In the organisation that holds the server's apps:** ask the platform
  owner to add the repository to the update bot. Nothing else is needed.
- **Under your own account:** install the Renovate GitHub app
  (github.com/apps/renovate) on the repository. The repository's
  `renovate.json` already holds the right settings.

Files copied from the template when the repository was created, such as
`AGENTS.md`, the docs and the starter code, are never updated: later
improvements to the template do not reach an existing app.

## Everyday commands

| Command | Does |
|---|---|
| `make run` | Runs the app locally with the dev sign-in stand-in |
| `make test` | Vets and tests the code, with `go test -tags kittest ./...` |
| `make lint` | Runs formatting, staticcheck, govulncheck and the platform's checks |
| `make ci` | Runs everything CI runs: lint, the race tests and `make check-generated`, then gitleaks, the image, the locked-down probe, kitgate and the standalone profile when Docker is running, and kitmutate; it lists anything it skipped |
| `make doctor` | Checks that this computer has the tools the project pins in `mise.toml`, and Docker, says how to fix anything missing, and writes `doctor.json` |
| `make perf` | Load-tests a local build with k6 and profiles it (`docs/PERFORMANCE.md`) |
| `make seed SIZE=10k` | Builds a deterministic dataset for `make perf DATA=10k` (`docs/PERFORMANCE.md`) |
| `make generate` | Rebuilds the stylesheet, Caddy snippet, connections and records pages, app declaration, data definition and image labels |
| `make check-generated` | Fails when `make generate` would change a committed file, as CI does; if it fails, check the diff it prints and commit it |
| `make pack` | Copies the brand pack that `brand/brand.yaml` names into `brand/pack/`; run `make generate` after it |
| `make image` | Builds the container image |
| `make standalone` | Runs the app behind Caddy and Authelia without the platform, and checks who can reach it (`docs/STANDALONE.md`) |

## Deploying

Locally, `make ci` runs kitgate, which signs in through the production proxy
and the published sign-in gateway as several kinds of person and checks
every route. It is the nearest thing to a deploy that runs on your computer.
The server repo's own stack, run locally, serves the public pages, but its
gateway ships switched off and needs the server's encrypted settings, so
signed-in pages answer 502 there.

CI publishes the image after a successful build on `main`.
[Deploying the app](docs/DEPLOYING.md) covers what to give the platform
owner, how the owner approves the first copy and how to update the image
in the server's decisions.

## Portability

An app made from the template does not need the platform to run.
`deploy/standalone/` runs it on any Linux host with Docker, behind Caddy and
Authelia. The app generates the standalone routes. On Backbar, Machine
generates the routes for each copy from the app's declaration and the
server owner's decisions.
[Running the app without the platform](docs/STANDALONE.md) explains how
to set it up, what you take responsibility for and how to move your data. The
template's CI checks the profile on every change, and `make standalone` checks
it on your computer.

## Data class

Set `data.class` in `backbar.yaml` honestly. A `personal` app holds information
about identifiable people and needs a privacy page. A `health` app holds
sensitive information about identifiable people, such as health records.
Until its safeguards are recorded in `compliance/`, every page carries a
banner stating that it is a prototype and must not hold real sensitive
information, and CI warns on every run. Nothing is
blocked, so prototypes can be built and shown.
