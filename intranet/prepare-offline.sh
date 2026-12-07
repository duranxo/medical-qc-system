#!/usr/bin/env bash
# 在「有外网」的 Ubuntu 24.04 (amd64) 机器上执行，生成可拷贝到内网 VM 的离线 apt 依赖。
# 用法: bash prepare-offline.sh ./offline
set -euo pipefail

OUT="${1:-./offline}"
echo "生成离线依赖到: $OUT"
echo "要求: 当前机器为 Ubuntu 24.04 amd64，且可访问 Ubuntu 软件源。"

if [ "$(id -u)" -ne 0 ]; then
  echo "请用 root 执行: sudo bash prepare-offline.sh $OUT"; exit 1
fi
. /etc/os-release
if [ "${ID:-}" != "ubuntu" ] || [ "${VERSION_ID:-}" != "24.04" ]; then
  echo "警告: 建议在 Ubuntu 24.04 上生成，否则依赖版本可能与目标 VM 不一致。"
fi

mkdir -p "$OUT/debs/partial"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq dpkg-dev >/dev/null
apt-get clean

echo "正在下载 nodejs / npm / postgresql / nginx / curl / openssl 及其依赖..."
apt-get install -y --download-only -qq \
  -o Dir::Cache::archives="$OUT/debs" \
  nodejs npm postgresql nginx curl openssl ca-certificates >/dev/null

mv "$OUT/debs/partial"/*.deb "$OUT/debs/" 2>/dev/null || true
dpkg-scanpackages "$OUT/debs" /dev/null | gzip -9 > "$OUT/debs/Packages.gz"

COUNT="$(find "$OUT/debs" -maxdepth 1 -name '*.deb' | wc -l)"
echo "完成: 共 $COUNT 个 .deb 包"
echo "请把整个 offline 目录拷贝到内网 VM，与 install.sh 保持同级，然后执行："
echo "  sudo bash install.sh --offline"
