#!/bin/bash

set -euo pipefail

### Install packages
## Fedora IoT is a minimal image, so everything the appliance needs is installed here.
dnf5 -y --refresh install \
    firewalld \
    nginx

### Clean up package manager state
## dnf writes metadata into /var and /run; those paths should only be populated at
## runtime, and leaving them behind makes `bootc container lint` complain.
rm -rf /var/lib/dnf /var/lib/logrotate /run/dnf

### Enable services
systemctl enable firewalld.service
systemctl enable nginx.service

### Enable automatic OS updates
## bootc-fetch-apply-updates.timer runs `bootc upgrade --apply`, which stages a
## new image and reboots into it. The stock timer checks every 8 hours, which
## would reboot the appliance at arbitrary times, so move it to a maintenance
## window and keep the daily cadence.
systemctl enable bootc-fetch-apply-updates.timer

mkdir -p /etc/systemd/system/bootc-fetch-apply-updates.timer.d
cat > /etc/systemd/system/bootc-fetch-apply-updates.timer.d/50-maintenance-window.conf <<'EOF'
[Timer]
OnBootSec=
OnUnitInactiveSec=
OnCalendar=*-*-* 04:00:00
RandomizedDelaySec=30min
EOF

### Open HTTP in the default firewall zone
## firewall-offline-cmd is used because systemd is not running during the image build.
firewall-offline-cmd --zone=public --add-service=http

### Copy the contents of system_files/ of the git repo to /
## This runs after package installation so project files win over package defaults.
cp -avf /ctx/system_files/. /
