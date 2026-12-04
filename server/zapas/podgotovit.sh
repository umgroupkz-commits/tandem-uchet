#!/bin/bash
# Запасной сервер на Acer: подготовить Linux (один раз после wsl --import и при смене образов).
# Пакеты Docker - из C:\tandem-rezerv\deb (взяты из кэша резерва FBSM, та же Ubuntu 24.04), образы - из C:\tandem-rezerv\obrazy.
#   wsl -d tandem-rezerv -u root -- bash /mnt/c/tandem-rezerv/podgotovit.sh
set -euo pipefail
W=/mnt/c/tandem-rezerv
command -v dockerd >/dev/null || { cd "$W/deb"; DEBIAN_FRONTEND=noninteractive dpkg -i ./*.deb > /var/log/dpkg-docker.log 2>&1; }
update-alternatives --set iptables /usr/sbin/iptables-legacy >/dev/null 2>&1 || true
update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy >/dev/null 2>&1 || true
docker info >/dev/null 2>&1 || { rm -f /var/run/docker.pid; nohup dockerd > /var/log/dockerd.log 2>&1 & }
for _ in $(seq 1 40); do docker info >/dev/null 2>&1 && break; sleep 1; done
for f in "$W"/obrazy/*.tar; do docker load -i "$f"; done
docker image ls --format '{{.Repository}}:{{.Tag}} {{.Size}}'
pkill -x dockerd || true; sleep 2
