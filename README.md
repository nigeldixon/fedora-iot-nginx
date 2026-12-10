# fedora-iot-nginx

A [bootc](https://bootc.dev) image based on Fedora IoT that runs nginx as a small
static web appliance. It targets **Raspberry Pi (arm64)** and follows the layout
of [ublue-os/image-template](https://github.com/ublue-os/image-template).

## What is in the image

- Base: `ghcr.io/nigeldixon/fedora-iot-base:latest` (Fedora IoT 45 plus the
  shared toolset and update policy, arm64)
- `nginx`, enabled at boot
- `nginx-selinux-connect.service`: turns on `httpd_can_network_connect` before
  nginx starts, so the proxy can reach backends on non-HTTP ports. Without it
  every upstream connection fails with `EACCES` even though the host itself can
  reach the backend
- `certbot` with the nginx plugin, plus automatic renewal
- `etc/letsencrypt/renewal-hooks/deploy/10-reload-nginx`: reload nginx after
  any certificate is renewed or deployed, including DNS-01/webroot certs that
  the nginx plugin does not manage itself
- proxy snippets every derived image would otherwise have to copy:
  - `etc/nginx/snippets/hide-headers.conf`: strips common backend banners
  - `etc/nginx/snippets/lan-only.conf`: deny-by-default placeholder for vhosts
    that must not be reachable through a public proxy; replace it on the host
    with your real LAN/tailnet ranges
- HTTP and HTTPS allowed in the `public` firewalld zone
- A placeholder site at `/usr/share/nginx/html/index.html`
- A simple health endpoint at `/usr/share/nginx/html/healthz`

`firewalld` and `bootc-fetch-apply-updates.timer` (with its 04:00 maintenance
window) come from the base image and are not re-enabled here.

The published image is `ghcr.io/nigeldixon/fedora-iot-nginx:latest`, built for
`linux/arm64` by GitHub Actions.

> **Opinionated build.** The package selection and defaults come from the
> owner's own preferred toolset and may change over time. This is not a generic
> Fedora IoT appliance image.

## Deploying to a Raspberry Pi

The easiest path is to start from Fedora IoT's official aarch64 image, which
already contains the Raspberry Pi firmware and U-Boot, then switch to this image.

1. Download the Fedora IoT 45 aarch64 raw image and write it to the SD card or
   USB drive with `arm-image-installer`. The current image is
   `Fedora-IoT-raw-45-20261031.0.aarch64.raw.xz`:

   ```bash
   curl -LO https://dl.fedoraproject.org/pub/alt/iot/45/IoT/aarch64/images/Fedora-IoT-raw-45-20261031.0.aarch64.raw.xz
   sha256sum Fedora-IoT-raw-45-20261031.0.aarch64.raw.xz
   # e34f4a6741e256420a91e31fa9f9fdda04b054cbb2574425eddf5faf20082d67

   sudo dnf install arm-image-installer
   sudo arm-image-installer \
     --image=Fedora-IoT-raw-45-20261031.0.aarch64.raw.xz \
     --media=/dev/sdX \
     --target=rpi4 \
     --resizefs \
     --addkey="$HOME/.ssh/id_ed25519.pub" \
     -y
   ```

   Use `--target=rpi4` for a Pi 4 (the installer also supports `rpi3` and
   `rpi02w`). There is no `rpi5` target; for a Pi 5 use `--target=none` and pass
   the firmware's CMA arguments:

   ```bash
   sudo arm-image-installer \
     --image=Fedora-IoT-raw-45-20261031.0.aarch64.raw.xz \
     --media=/dev/sdX \
     --target=none \
     --args="cma=256M@0M-1024M" \
     --resizefs \
     --addkey="$HOME/.ssh/id_ed25519.pub" \
     -y
   ```

   Run `arm-image-installer --supported` for the full board list.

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

The raw image and this container image are both Fedora IoT 45. The Raspberry Pi
firmware and U-Boot live on the boot partition and are not replaced by a normal
`bootc switch`, so stay on 45 for the life of this install. Moving to Fedora 46
later means reflashing a fresh raw image and switching the new install to this
container.

### Upgrading an existing Fedora IoT 44 install

You can switch an existing 44 install to this 45-based image in place:

```bash
sudo bootc switch ghcr.io/nigeldixon/fedora-iot-nginx:latest
sudo reboot
```

`bootc` replaces `/usr` (kernel, modules, firmware packages, nginx) and deploys
the 45 kernel/initramfs into `/boot`; `/etc` and `/var` are preserved, and the
old deployment remains available for rollback. The Pi's boot firmware and U-Boot
on the FAT partition stay at 44, which normally still boots the 45 kernel on a Pi
4. If the board does not boot, reflash the Fedora IoT 45 raw image above.

## Automatic updates

The image enables `bootc-fetch-apply-updates.timer`. The Pi checks for a new
container image daily and applies it in a maintenance window: 04:00 local time
with up to 30 minutes of jitter. When an update exists, `bootc upgrade --apply`
stages it and reboots the Pi.

Check the state with:

```bash
systemctl list-timers bootc-fetch-apply-updates.timer
sudo bootc status
sudo bootc upgrade --check
```

To apply an update immediately, or to disable automatic updates:

```bash
sudo bootc upgrade --apply
sudo systemctl disable --now bootc-fetch-apply-updates.timer
```

The reboot briefly interrupts nginx. If that is not acceptable, disable the
timer and upgrade manually during a maintenance window.

## TLS with Let's Encrypt

`certbot` and the nginx plugin are installed, and `certbot-renew.timer` is
enabled. Point a DNS name at the Pi, make sure ports 80 and 443 reach it, then
issue a certificate:

```bash
sudo certbot --nginx -d web.example.com \
  --agree-tos -m you@example.com --redirect
```

`--redirect` adds an HTTP-to-HTTPS redirect. Drop it if you need plain HTTP to
keep working, and skip it if an HTTP health check must stay unredirected.
Certbot modifies `/etc/nginx/nginx.conf` and stores certificates under
`/etc/letsencrypt`; both live on persistent filesystems, so they survive image
updates.

Renewal runs twice daily with jitter. Verify it works without waiting for expiry:

```bash
sudo certbot renew --dry-run
systemctl list-timers certbot-renew.timer
```

The renewal service uses the nginx plugin's installer, so nginx is reloaded after
a certificate is renewed. The firewall already allows both HTTP and HTTPS.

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

`just build` uses the arm64 base from `image.env`. On an x86_64 host, either
enable `qemu-user-static`/binfmt emulation or build from a locally built amd64
base:

```bash
BASE_IMAGE=localhost/fedora-iot-base:latest just build
```

To build the arm64 image locally on an x86_64 host (requires binfmt):

```bash
podman build --arch arm64 --build-arg BASE_IMAGE=ghcr.io/nigeldixon/fedora-iot-base:latest \
  --tag fedora-iot-nginx:latest .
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
- `/etc/nginx/nginx.conf` – Fedora's default nginx configuration, edited by Certbot
- `/etc/nginx/conf.d/` – additional server blocks (drop files in `system_files/etc/nginx/conf.d/`)
- `/etc/letsencrypt/` – Certbot certificates, keys, and renewal configuration

To install more packages or change services, edit `build_files/build.sh`. Use
`systemctl enable <unit>` rather than starting services during the build.

## Publishing

The `Build container image` workflow runs on every push to `main`, on a daily
schedule at 12:30 UTC, and on pull requests (build-only). On `main` it pushes
`ghcr.io/nigeldixon/fedora-iot-nginx` with the `latest` and date/SHA tags.

This image and `fedora-iot-base` both build on daily schedules. There is no
cross-repository ordering, so this image may trail a new base by a day or two;
the next daily run picks it up. That drift is accepted.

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

This image builds `FROM ghcr.io/nigeldixon/fedora-iot-base:latest`. The base is
set in `image.env` as `BASE_IMAGE` and passed to the Containerfile as a build
argument, so the shared toolset and update policy are updated in the base
repository rather than here.

The base publishes daily at 12:30 UTC, and this image builds on its own daily
schedule, so it may be a day or two behind the base. That drift is accepted.

To build against a locally built base:

```bash
BASE_IMAGE=localhost/fedora-iot-base:latest just build
```

Dependabot is configured to keep GitHub Actions up to date.

## Linting and formatting

```bash
just check    # verify Justfile syntax
just lint     # shellcheck all shell scripts
just format   # shfmt all shell scripts
```
