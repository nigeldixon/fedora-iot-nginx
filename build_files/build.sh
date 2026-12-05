#!/bin/bash

set -euo pipefail

### Install packages
## The shared tools and update policy come from fedora-iot-base. Only the
## appliance-specific packages are installed here.
dnf5 -y --refresh install \
    certbot \
    nginx \
    python3-certbot-nginx

### Clean up package manager state
## dnf and certbot write into /var; those paths should only be populated at
## runtime, and leaving them behind makes `bootc container lint` complain.
## Certbot recreates /var/lib/letsencrypt on demand at runtime.
rm -rf /var/lib/dnf /var/lib/letsencrypt /var/lib/logrotate /run/dnf

### Enable services
## firewalld and the bootc update timer (with its 04:00 maintenance window) are
## enabled by fedora-iot-base.
systemctl enable certbot-renew.timer
systemctl enable nginx.service

### Open HTTP and HTTPS in the default firewall zone
## firewall-offline-cmd is used because systemd is not running during the image build.
firewall-offline-cmd --zone=public --add-service=http --add-service=https

### Copy the contents of system_files/ of the git repo to /
## This runs after package installation so project files win over package defaults.
cp -avf /ctx/system_files/. /
