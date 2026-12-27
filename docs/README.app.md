# Starter app

People can leave a note for the next person and read the latest 50 notes.

This app started from [Gas](https://github.com/backbar-dev/gas). You can
run it on Backbar or on a [separate Docker host](#portability). Renovate
keeps the shared parts from [Circuit](https://github.com/backbar-dev/circuit)
up to date.

## Working on the app

You need Git, Go 1.21 or later and `make`. The `toolchain` line in `go.mod`
names one exact Go release, which Go downloads the first time it runs; every
`make` target, every checking tool and the Dockerfile's build stage use that
release. Docker is needed only to build the image and run `make ci` in full,
and Python with Playwright only to run the browser check.

- Run `make run`. Open `http://127.0.0.1:8080/dev/identity` and choose
  a fictional person with the `user` role. The local build lets you try
  different roles. Separate them with commas, as in `user,admin`.
- Open the shared notes and save a note. Return to `/dev/identity`,
  choose another person with the same role and check that they can
  read it. The app records no author.
- When you adapt the notes, change the description here and in
  `internal/web/templates/home.html`. The app embeds its templates.
  Press `Ctrl+C` in the terminal, run `make run` again and refresh the page.
- If you work with an AI assistant such as Claude Code, ask it to read
  `AGENTS.md` first; the rules there are the ones CI enforces.
  `docs/RECIPES.md` has worked examples of the usual changes, and
  `docs/SECURITY.md` sets out what keeps the app safe.
- Commit the setup before building your first feature. In the app root,
  run `BASE=$(git rev-parse HEAD)` to record that starting point.
  See how to [adapt the starter's notes](docs/RECIPES.md#adapting-the-starters-notes)
  and [check the change against that commit](docs/RECIPES.md#changing-the-data-an-app-stores).
- If you change the `TIME_ZONE` default in `backbar.yaml` after setup,
  `make generate` leaves both example files unchanged. To change the
  default for `make run`, edit `deploy/apps/starterapp/.env.example`.
  Set the same zone in `deploy/standalone/app.env.example`. If you already
  copied it to `app.env`, update that local file too.
- Before each push, run `make generate` and commit what changed, then run
  `make ci`, which runs everything CI runs and lists anything it skipped.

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

For a repository under your own account, install the [Renovate GitHub
app](https://github.com/apps/renovate). For a repository in the server
organisation, ask the platform owner to add it to the update bot.

## Commands

| Command | Does |
|---|---|
| `make run` | Runs the app locally with the dev sign-in stand-in |
| `make test` | Vets and tests the code, with `go test -tags kittest ./...` |
| `make lint` | Runs formatting, staticcheck, govulncheck and the platform's checks |
| `make ci` | Runs everything CI runs: lint, the race tests and `make check-generated`, then gitleaks, the image, the locked-down probe, kitgate and the standalone profile when Docker is running, and kitmutate |
| `make generate` | Rebuilds the stylesheet, Caddy snippet, connections and records pages, app declaration, data definition and image labels |
| `make check-generated` | Fails when `make generate` would change a committed file, as CI does; if it fails, check the diff it prints and commit it |
| `make pack` | Copies the brand pack that `brand/brand.yaml` names into `brand/pack/`; run `make generate` after it |
| `make image` | Builds the container image |
| `make standalone` | Runs the app behind Caddy and Authelia without the platform, and checks who can reach it (`docs/STANDALONE.md`) |

## Deploying

If you started with `--offline`, keep the trial and its data on your
computer. On [Gas](https://github.com/backbar-dev/gas), choose **Use this
template** and create your own repository. Clone it into a separate folder.

In the new folder, run `BASE=$(git rev-parse HEAD)`, then `scripts/init.sh`
without `--offline`. Name the person who will approve changes.
[Check the setup](docs/RECIPES.md#changing-the-data-an-app-stores),
commit it and run `BASE=$(git rev-parse HEAD)` again.

Review your changes since the trial’s setup commit. Bring across the
features, tests and design decisions you want to keep. Use the new module
path in imports and review changes to `backbar.yaml` with the app owner.
Keep the new repository’s settings, approver and deployment files.
Run `make generate` and `make ci`, then repeat the task you tried locally.

When checks pass on `main`, CI publishes the image.

- **On Backbar**, [give the platform owner](docs/DEPLOYING.md) the reviewed
  declaration and the image digest.
- **On your own Linux host with Docker**, [set up the app](docs/STANDALONE.md#setting-it-up)
  with `deploy/standalone/` and `deploy/apps/starterapp/` from the repository
  that published the image. Pin that image by its digest.

## Portability

The app does not need the platform to run. `deploy/standalone/` runs it on
any Linux host with Docker, behind Caddy and Authelia. The app generates
the standalone routes. On Backbar, Machine generates the routes for each
copy from the app's declaration and the server owner's decisions.

[Running the app without the platform](docs/STANDALONE.md) explains how
to set it up, what you take responsibility for and how to move your data.
`make standalone` checks the profile on your computer, and `make ci` runs
the same check.
