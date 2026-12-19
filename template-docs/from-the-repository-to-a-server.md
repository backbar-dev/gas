---
title: From the repository to a server
summary: How an app goes from its repository to the department's server, what the maker and the platform owner each do, and how the app is kept up to date.
weight: 4
lastmod: 2026-12-05
---

The maker builds the app, and the platform owner puts it on the server. The
template's `docs/DEPLOYING.md` sets out each side's steps in full. This page
describes the path in outline.

```mermaid
flowchart LR
  A[Push to main] --> B[CI checks]
  B --> C[Image published]
  C --> D[Server repo pins the image]
  D --> E[Administrator signs the new copy]
  E --> F[The server deploys the push]
```

## What the maker does

Every push to `main` that passes CI publishes the app's container image to
GitHub's registry. The maker hands the app over once CI is green on `main`,
the design docs say what the app is for and who decides its rules, and the
declaration describes the app accurately. The maker sends the platform
owner the reviewed `backbar.yaml`, the image pinned by digest and the
repository's address. They agree on the app's address, the names of its
settings and who needs each role. Keep setting values such as API keys out
of email and chat.

## What the platform owner does

The owner waits for a Machine release that supports the app. In the server
repository, the owner records the pinned image and grants for this copy in
`backbar-decisions.yaml` beside the reviewed `backbar.yaml`. Machine checks
the pair and generates the Compose file and Caddy site. The owner adds the
copy to the server's `include:` list and renders the routes.

The owner checks the app's settings and the generated backup plan. An
administrator signs the new copy with a trusted SSH key. After deployment
the owner verifies the app and gives the agreed roles to the people who
need them. [Deploying the app](https://github.com/backbar-dev/gas/blob/main/docs/DEPLOYING.md) describes these steps.

## Keeping the app up to date

The owner pins the new image digest in `backbar-decisions.yaml` and runs
the same checks and rendering steps. The server checks the generated
files against the declaration and the decisions.

The app's shared parts come from the app kit, pinned to a version in the
app's `go.mod` and CI workflow. The update bot proposes each new kit version
to the app's repository. A patch release merges on its own once CI passes,
and a minor or major release, or a change to the CI workflow, waits for the
maker to merge it. Files copied from the template when the app was created,
such as `AGENTS.md`, the docs and the starter code, are never updated.

## An app with sensitive information

An app whose manifest sets `data.class` to `health` may be deployed and shown as
a prototype. Before real sensitive information goes in, the server
must meet the platform's tripwire, and the app's compliance record must say
so, as [the manifest](the-manifest.md) describes.
