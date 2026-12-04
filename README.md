# fedora-iot-nginx

A [bootc](https://bootc.dev) image based on Fedora IoT that runs nginx as a small
static web appliance. It targets **Raspberry Pi (arm64)** and follows the layout
of [ublue-os/image-template](https://github.com/ublue-os/image-template).

## What is in the image

- Base: `quay.io/fedora/fedora-iot:44` (Fedora IoT bootc image, arm64)
- `nginx`, enabled at boot
- `firewalld`, enabled at boot with HTTP allowed in the `public` zone
- A placeholder site at `/usr/share/nginx/html/index.html`
- A simple health endpoint at `/usr/share/nginx/html/healthz`

The published image is `ghcr.io/nigeldixon/fedora-iot-nginx:latest`, built for
`linux/arm64` by GitHub Actions.

## Deploying to a Raspberry Pi

The easiest path is to start from Fedora IoT's official aarch64 image, which
already contains the Raspberry Pi firmware and U-Boot, then switch to this image.

1. Download the Fedora IoT aarch64 raw image from
   <https://fedoraproject.org/iot/download/> and write it to the SD card with
   `arm-image-installer`:

   ```bash
   sudo dnf install arm-image-installer
   sudo arm-image-installer \
     --image=Fedora-IoT-44-*.aarch64.raw.xz \
     --media=/dev/sdX \
     --target=rpi4 \
     --resizefs \
     --addkey="$HOME/.ssh/id_ed25519.pub" \
     -y
   ```

   Use the target that matches your board (`rpi4`, `rpi5`, ...); run
   `arm-image-installer --help` or `--supported-boards` for the list.

2. Boot the Pi and verify the installed system:

   ```bash
   sudo bootc status
   ```

3. Switch to this image and reboot:

   ```bash
   sudo bootc switch ghcr.io/nigeldixon/fedora-iot-nginx:latest
   sudo reboot
   ```

   If the installed image does not have the `bootc` command, use rpm-ostree:

   ```bash
   sudo rpm-ostree rebase \
     ostree-unverified-registry:ghcr.io/nigeldixon/fedora-iot-nginx:latest
   sudo systemctl reboot
   ```

4. Verify nginx:

   ```bash
   systemctl status nginx
   curl http://localhost/healthz   # -> ok
   ```

   HTTP is open in the firewall, so `http://<pi-address>/` should also work from
   another machine on the network.

Stay on the same Fedora release as the installed system. The Raspberry Pi
firmware lives on the boot partition and is not replaced by a normal bootc
switch, so avoid jumping releases until you have tested the firmware path.

### Image signatures

Images are signed with cosign. The public key is committed as `cosign.pub`:

```bash
cosign verify \
  --key cosign.pub \
  ghcr.io/nigeldixon/fedora-iot-nginx:latest
```

The GHCR package is public, so the Pi can pull it without registry credentials.

## Repository layout

| Path | Purpose |
| --- | --- |
| `Containerfile` | Defines the base image and runs the build script |
| `build_files/build.sh` | Installs packages, enables services, copies `system_files/` |
| `system_files/` | Files copied verbatim into the image (nginx content, configs, etc.) |
| `image.env` | Image name, organization, tags, and metadata used by `just` |
| `Justfile` | Local build, rechunk, and lint helpers |
| `.github/workflows/build.yml` | arm64 OCI build, GHCR push, and cosign signing |

## Build locally

Requirements: `podman`, `just`, and `jq`.

```bash
just build
```

On an x86_64 machine this produces an amd64 image, which is useful for testing
the Containerfile but cannot boot the Pi. To build the arm64 image locally on an
x86_64 host (requires `qemu-user-static`/binfmt):

```bash
podman build --arch arm64 --tag fedora-iot-nginx:latest .
```

CI builds natively on an arm64 runner, so the published `latest` is arm64.

To test a locally built image on a bootc system, load it into root's container
storage and switch:

```bash
sudo just build
sudo bootc switch --transport containers-storage localhost/fedora-iot-nginx:latest
sudo reboot
```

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

### Image signing

The build workflow signs images with cosign and fails if the `SIGNING_SECRET`
repository secret is missing. To rotate the key:

```bash
COSIGN_PASSWORD="" cosign generate-key-pair
```

Add `cosign.key` as the `SIGNING_SECRET` Actions secret, commit the new
`cosign.pub`, and delete the private key. Never commit `cosign.key`; it is
already listed in `.gitignore`.

## Disk images

This repository does **not** build SD-card images. `bootc-image-builder` has no
Raspberry Pi-specific boot support, so producing a flashable Pi image requires
adding the VideoCore firmware and U-Boot or EDK2 to the EFI partition and testing
on the board. Use the official Fedora IoT aarch64 image plus `bootc switch` as
described above.

If you later need a golden raw image, build one with
`bootc-image-builder --type raw` on arm64 and add the Pi firmware before
flashing. That is a separate, hardware-tested workflow.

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
