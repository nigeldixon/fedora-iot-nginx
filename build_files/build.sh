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
##
## Keep /var/lib/logrotate itself (the base image ships the tmpfiles entry that
## recreates it at boot); only the state file is build residue.
rm -rf /var/lib/dnf /var/lib/letsencrypt /run/dnf
rm -f /var/lib/logrotate/logrotate.status

### Copy the contents of system_files/ of the git repo to /
## This runs after package installation so project files win over package
## defaults, and before the units below are enabled so the SELinux unit shipped
## in system_files/ exists when systemctl looks for it.
cp -avf /ctx/system_files/. /

### Permissions
## certbot only runs renewal hooks that are executable.
chmod 0755 /etc/letsencrypt/renewal-hooks/deploy/10-reload-nginx

### Enable services
## firewalld and the bootc update timer (with its 04:00 maintenance window) are
## enabled by fedora-iot-base.
systemctl enable certbot-renew.timer
systemctl enable nginx.service
systemctl enable nginx-selinux-connect.service

### Open HTTP and HTTPS in the default firewall zone
## firewall-offline-cmd is used because systemd is not running during the image build.
firewall-offline-cmd --zone=public --add-service=http --add-service=https
