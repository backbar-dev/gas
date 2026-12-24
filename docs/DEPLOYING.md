# Deploying the app

The app runs on a server that someone else looks after: the platform owner.
Building the app falls to you; putting it on the server falls to them. This
page sets out what each of you does.

## What you do

1. **Get CI green on `main`.** Every push to `main` builds the image and
   publishes it as `ghcr.io/<owner>/<repo>`, tagged `main` and
   `sha-<commit>`. The app is ready to hand over once the CI run on `main`
   has passed.
2. **Fill in the design docs.** `design-docs/_index.md` says what the app is
   for, who uses it and who decides its rules. If the app holds personal or
   health information, `design-docs/privacy.md` and the `/privacy` page must
   say what it holds and for how long.
3. **Check `backbar.yaml`.** The data class must be honest, and every outside
   service the app talks to must be listed.
4. **Check who can pull the image.** Run `make image-access`. An image
   from a public repository is public, and the server pulls it without
   signing in. An image from a private repository is private: the server
   must be signed in to GHCR with a token that can read it, as "A private
   image" below describes, and the platform owner's account needs read
   access to the package (on GitHub: Packages, then the image, then Package
   settings) so that the server's update bot can see new builds. An image
   in the same organisation as the server's token needs no extra access.
5. **Hand over the declaration.** Give the platform owner the reviewed
   `backbar.yaml` and the image reference pinned by digest. Confirm the app's
   address, the names of its settings and who needs each role. Keep credentials
   out of the declaration and decisions.

## What the platform owner does

Use the Machine checkout pinned at `scaffold/` in the server repo.
`scaffold/docs/04-server-repo.md` describes how to add a copy, and
`scaffold/docs/16-working-on-a-server.md` covers settings and one-off commands.

Gateway deployments require contract 6. By default,
**Sign out** sends a POST to `/_backbar/sign-out` on the app's own address.
The [standalone profile](STANDALONE.md) keeps Authelia's sign-out link.

1. **Prepare the copy.** Follow **An app declared in backbar.yaml** in
   `scaffold/docs/04-server-repo.md`. If the section is missing or the
   pinned release does not support the app, wait for the server to adopt
   a compatible release. Put the reviewed `backbar.yaml` in `apps/<copy>/`
   and record the pinned image and grants in `backbar-decisions.yaml`
   beside it. From the server repository root, check the pair and generate
   the server files. Add `apps/<copy>/docker-compose.yml` to the `include:`
   list in the root `docker-compose.yml`, then render and check the routes.
2. **Check the settings and backups.** Use the copy's generated `.env.example`
   for app settings and the server repository's encrypted settings for
   private values. Machine supplies `PUBLIC_URL`. For a directory grant,
   Machine also supplies `GATEWAY_MEMBERS_URL`. The administrator sets
   the copy's token as described in [A10.5](https://github.com/backbar-dev/machine/blob/main/spec/backbar-yaml/v1/README.md#a105-optional-extensions).
   If Machine generates `backup.plan`, check it against the storage the app declares.
3. **Approve the copy.** Confirm DNS for the app's address and check the
   generated files. A new copy needs an administrator's SSH signature
   under [the two-signature rule](https://github.com/backbar-dev/machine/blob/main/spec/backbar-yaml/v1/README.md#a71-how-a-change-is-accepted-the-two-signature-rule).
   After deployment, verify the app and give the agreed roles through
   the sign-in service's admin pages.
4. **Update an image.** Check the new `deploy/data.json` and release notes.
   Use the `backbar.yaml` from the same release as the image, then change
   the digest in `backbar-decisions.yaml`.
   Check the pair, regenerate the server files and review the changes
   together. Editing only the generated Compose file fails the check.

### A private image

The server pulls each image when it deploys. For a private image it must
already be signed in to GHCR, or the deploy fails with "unauthorized".
`make image-access` in the app's repository says whether the image is
private. The sign-in is made once per server and covers every private image
the token can read.

1. Create a classic GitHub token with only the `read:packages` scope (GHCR
   does not accept fine-grained tokens), from an account that can read the
   app's package, and note its expiry date.
2. From your own computer, sign the server in, and store the same token as
   the server repo's `GHCR_READ_TOKEN` repository secret, which its CI uses
   to check the image's provenance. The token is typed unseen and passed on
   stdin, so it appears in no command line on either machine:

   ```bash
   printf 'GHCR token: '; read -rs GHCR_TOKEN; echo
   printf '%s' "$GHCR_TOKEN" | ssh <admin-alias> 'sudo -n docker login ghcr.io -u <github-user> --password-stdin'
   printf '%s' "$GHCR_TOKEN" | gh secret set GHCR_READ_TOKEN -R <owner>/<server-repo>
   unset GHCR_TOKEN
   ```

   `<admin-alias>` is the server's admin SSH alias, and `<github-user>` is
   the account that owns the token. On a server in restricted mode the
   deploy pulls as root, so the sign-in is root's. On a server that is not
   in restricted mode, sign in as the deploy user instead: drop `sudo -n`
   and use the deploy user's alias.

Before the token expires, repeat step 2 with a new one.

### Checking the image's provenance

An image from a public repository carries a signed record of the commit and
workflow that built it. GitHub does not sign one for a private repository on
most plans; such an image still carries its source repository and commit as
labels, which the server repo's provenance check reads. For a signed record,
the signer is the kit's shared CI workflow, so name it when verifying:

```
gh attestation verify oci://ghcr.io/<owner>/<repo>:main --owner <owner> \
  --signer-workflow backbar-dev/circuit/.github/workflows/app-ci.yml
```

### An app with sensitive information

If `backbar.yaml` says `data: {class: health}`, the app shows a prototype banner on
every page until `compliance/health-attestation.md` exists in its
repository. Before real sensitive information goes in, the server must
meet the tripwire in its compliance pack: hosting in the jurisdiction the server's compliance pack requires, TOTP for
administrators and encryption at rest. The attestation records that it does.
