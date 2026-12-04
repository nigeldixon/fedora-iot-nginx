# fedora-iot-nginx

A [bootc](https://bootc.dev) image based on Fedora IoT that runs nginx as a small
static web appliance. The repository follows the layout of
[ublue-os/image-template](https://github.com/ublue-os/image-template).

## What is in the image

- Base: `quay.io/fedora/fedora-iot:44` (Fedora IoT bootc image)
- `nginx`, enabled at boot
- `firewalld`, enabled at boot with HTTP allowed in the `public` zone
- A placeholder site at `/usr/share/nginx/html/index.html`
- A simple health endpoint at `/usr/share/nginx/html/healthz`

The published image is `ghcr.io/nigeldixon/fedora-iot-nginx:latest`.

## Repository layout

| Path | Purpose |
| --- | --- |
| `Containerfile` | Defines the base image and runs the build script |
| `build_files/build.sh` | Installs packages, enables services, copies `system_files/` |
| `system_files/` | Files copied verbatim into the image (nginx content, configs, etc.) |
| `image.env` | Image name, organization, tags, and builder settings used by `just` |
| `Justfile` | Local build, rechunk, VM, and lint helpers |
| `disk_config/` | bootc-image-builder configuration for disk and ISO output |
| `.github/workflows/` | GitHub Actions for OCI image builds and disk images |

## Build locally

Requirements: `podman`, `just`, and `jq`.

```bash
just build
```

The resulting image is tagged `fedora-iot-nginx:latest`. To test it on a running
bootc system, load it into root's container storage and switch to it:

```bash
sudo just build
sudo bootc switch --transport containers-storage localhost/fedora-iot-nginx:latest
sudo reboot
```

After rebooting, `http://<host>/` serves the placeholder page and
`http://<host>/healthz` returns `ok`.

## Customizing the site

Edit `system_files/usr/share/nginx/html/index.html`, then rebuild. Because
`system_files/` is copied **after** packages are installed, project files replace
package defaults. Any additional files under `system_files/` are copied to `/`.

Useful paths:

- `/usr/share/nginx/html/` – static document root
- `/etc/nginx/nginx.conf` – Fedora's default nginx configuration
- `/etc/nginx/conf.d/` – additional server blocks (drop files in `system_files/etc/nginx/conf.d/`)

To install more packages or change services, edit `build_files/build.sh`. Use
`systemctl enable <unit>` rather than starting services during the build.

## Publishing

The `Build container image` workflow runs on every push to `main`, on a daily
schedule, and on pull requests (build-only). On `main` it pushes
`ghcr.io/nigeldixon/fedora-iot-nginx` with the `latest` and date/SHA tags.

Once the first workflow run succeeds:

```bash
sudo bootc switch ghcr.io/nigeldixon/fedora-iot-nginx:latest
sudo reboot
```

### Image signing (required for publishing)

The build workflow signs images with cosign and **fails if the signing secret is
missing**. Generate an unprotected key pair in the repository root:

```bash
COSIGN_PASSWORD="" cosign generate-key-pair
```

- Add the contents of `cosign.key` as the repository secret `SIGNING_SECRET`
  (Settings → Secrets and variables → Actions).
- Commit `cosign.pub` so users can verify the image.
- Never commit `cosign.key`; it is already listed in `.gitignore`.

## Building disk images and ISOs

The `Build disk images` workflow is manual (Actions → Build disk images → Run
workflow) and builds a `qcow2` image and an Anaconda installer ISO for the
chosen platform. Artifacts are uploaded to the workflow run, or to S3 if the
`upload-to-s3` input and S3 secrets are configured.

`disk_config/iso.toml` installs the system and then switches it to
`ghcr.io/nigeldixon/fedora-iot-nginx:latest`, so the ISO always installs the
latest published image. Update that path if the image name or registry changes.

## Updating the base image

Change the `FROM` line in `Containerfile`:

```dockerfile
FROM quay.io/fedora/fedora-iot:44
```

The daily scheduled workflow rebuilds the image so it picks up base image and
package updates. Renovate is configured to keep GitHub Actions up to date.

## Linting and formatting

```bash
just check    # verify Justfile syntax
just lint     # shellcheck all shell scripts
just format   # shfmt all shell scripts
```
