#!/usr/bin/env bash
# 病历质控系统 · 内网 Ubuntu 24.04 一键安装
# 用法：
#   有外网：  sudo bash install.sh
#   无外网：  sudo bash install.sh --offline
#   自定义：  sudo bash install.sh --http-port=8080 --app-dir=/opt/medical-qc
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="/opt/medical-qc"
HTTP_PORT="80"
MODE="auto"
OFFLINE_DIR="$SCRIPT_DIR/offline"

usage() {
  cat <<'USAGE'
用法: sudo bash install.sh [选项]

选项:
  --offline             使用离线 apt 源（需提前准备 offline/debs）
  --online              强制在线安装
  --http-port=PORT      网页访问端口，默认 80
  --app-dir=PATH        安装目录，默认 /opt/medical-qc
  --offline-dir=PATH    离线包目录，默认脚本同级的 offline
  -h, --help            显示帮助
USAGE
}

for arg in "$@"; do
  case "$arg" in
    --offline) MODE="offline" ;;
    --online) MODE="online" ;;
    --http-port=*) HTTP_PORT="${arg#*=}" ;;
    --app-dir=*) APP_DIR="${arg#*=}" ;;
    --offline-dir=*) OFFLINE_DIR="${arg#*=}" ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $arg"; usage; exit 1 ;;
  esac
done

if ! [[ "$HTTP_PORT" =~ ^[0-9]+$ ]] || [ "$HTTP_PORT" -lt 1 ] || [ "$HTTP_PORT" -gt 65535 ]; then
  echo "端口无效: $HTTP_PORT"; exit 1
fi
if [ "$(id -u)" -ne 0 ]; then
  echo "请用 root 执行: sudo bash $0 $*"; exit 1
fi

echo "===== 病历质控系统 · 内网一键安装 ====="
echo "安装目录: $APP_DIR"
echo "网页端口: $HTTP_PORT"

if [ -f /etc/os-release ]; then
  . /etc/os-release
  echo "系统: $PRETTY_NAME"
  if [[ "${ID:-}" != "ubuntu" && "${ID_LIKE:-}" != *debian* ]]; then
    echo "警告: 本脚本针对 Ubuntu 24.04 / Debian 系设计，当前系统可能不兼容。"
  fi
fi

if [ "$MODE" = "auto" ]; then
  if timeout 5 bash -c 'exec 3<>/dev/tcp/archive.ubuntu.com/80' >/dev/null 2>&1; then
    MODE="online"
  else
    MODE="offline"
  fi
fi
echo "安装模式: $MODE"

APT_OPTS=()
if [ "$MODE" = "offline" ]; then
  if [ ! -f "$OFFLINE_DIR/debs/Packages.gz" ]; then
    echo "错误: 未找到离线依赖包索引 $OFFLINE_DIR/debs/Packages.gz"
    echo "请先在有外网的 Ubuntu 24.04 机器上运行 prepare-offline.sh，再把 offline 目录拷过来。"
    exit 1
  fi
  OFFLINE_DIR="$(cd "$OFFLINE_DIR" && pwd)"
  OFFLINE_LIST="/etc/apt/sources.list.d/medical-qc-offline.list"
  printf 'deb [trusted=yes] file://%s/debs ./\n' "$OFFLINE_DIR" > "$OFFLINE_LIST"
  APT_OPTS=(-o "Dir::Etc::sourcelist=$OFFLINE_LIST" -o Dir::Etc::sourceparts=-)
fi

echo "[1/8] 安装系统依赖"
export DEBIAN_FRONTEND=noninteractive
apt-get "${APT_OPTS[@]}" update -qq
apt-get "${APT_OPTS[@]}" install -y -qq nodejs npm postgresql nginx curl openssl ca-certificates >/dev/null

echo "[2/8] 复制程序文件"
mkdir -p "$APP_DIR"
cp -a "$SCRIPT_DIR/app/." "$APP_DIR/"

echo "[3/8] 生成配置"
if [ ! -f "$APP_DIR/.env" ]; then
  DB_PASS="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 20)"
  JWT_SECRET="$(openssl rand -hex 32)"
  ADMIN_PASS="$(openssl rand -base64 16 | tr -dc 'A-Za-z0-9' | head -c 12)"
  cat > "$APP_DIR/.env" <<EOF
DATABASE_URL=postgresql://qc:${DB_PASS}@127.0.0.1:5432/qcdb
JWT_SECRET=${JWT_SECRET}
PORT=3000
DB_SSL=false
DB_PASS=${DB_PASS}
ADMIN_USER=admin
ADMIN_PASSWORD=${ADMIN_PASS}
EOF
  echo "  已生成随机数据库密码、JWT 密钥和管理员密码"
else
  echo "  沿用现有 .env，不会重置已有密码"
fi
chmod 600 "$APP_DIR/.env"
get_env() { grep -E "^$1=" "$APP_DIR/.env" | head -1 | cut -d= -f2-; }
DB_PASS="$(get_env DB_PASS)"
ADMIN_USER="$(get_env ADMIN_USER)"
ADMIN_PASS="$(get_env ADMIN_PASSWORD)"

echo "[4/8] 初始化 PostgreSQL"
systemctl enable --now postgresql >/dev/null
if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='qc'" | grep -q 1; then
  sudo -u postgres psql -c "CREATE USER qc WITH PASSWORD '${DB_PASS}';" >/dev/null
else
  sudo -u postgres psql -c "ALTER USER qc WITH PASSWORD '${DB_PASS}';" >/dev/null
fi
if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname='qcdb'" | grep -q 1; then
  sudo -u postgres psql -c "CREATE DATABASE qcdb OWNER qc;" >/dev/null
fi
sudo -u postgres psql -d qcdb -f "$APP_DIR/schema.sql" >/dev/null
sudo -u postgres psql -d qcdb -c "GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO qc;" >/dev/null
sudo -u postgres psql -d qcdb -c "GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO qc;" >/dev/null
sudo -u postgres psql -d qcdb -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO qc;" >/dev/null
sudo -u postgres psql -d qcdb -c "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO qc;" >/dev/null

echo "[5/8] 检查 Node 依赖"
if [ ! -d "$APP_DIR/node_modules/express" ]; then
  (cd "$APP_DIR" && npm install --omit=dev --no-audit --no-fund >/dev/null)
  echo "  已在线安装 Node 依赖"
else
  echo "  依赖已随安装包提供，无需联网"
fi

echo "[6/8] 初始化管理员账号"
ADMIN_COUNT="$(sudo -u postgres psql -d qcdb -tAc "SELECT COUNT(*) FROM users WHERE role='admin'" | tr -d ' ')"
if [ "${ADMIN_COUNT:-0}" = "0" ]; then
  (cd "$APP_DIR" && set -a && . ./.env && set +a && node seed.js)
else
  echo "  已存在管理员账号，跳过初始化（不会覆盖密码）"
fi

echo "[7/8] 配置 systemd 与 Nginx"
sed "s|__APP_DIR__|$APP_DIR|g" "$APP_DIR/medical-qc-api.service.template" \
  > /etc/systemd/system/medical-qc-api.service
sed -e "s|__HTTP_PORT__|$HTTP_PORT|g" -e "s|__APP_DIR__|$APP_DIR|g" \
  "$APP_DIR/nginx.medical-qc.conf.template" \
  > /etc/nginx/sites-available/medical-qc
ln -sf /etc/nginx/sites-available/medical-qc /etc/nginx/sites-enabled/medical-qc
rm -f /etc/nginx/sites-enabled/default
chown -R www-data:www-data "$APP_DIR"
chmod 600 "$APP_DIR/.env"
chmod +x "$APP_DIR/backup.sh" "$APP_DIR/server.js" "$APP_DIR/seed.js" 2>/dev/null || true
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi '^Status: active'; then
  ufw allow "${HTTP_PORT}/tcp" >/dev/null
fi
systemctl daemon-reload
systemctl enable --now medical-qc-api >/dev/null
nginx -t
systemctl enable --now nginx >/dev/null
systemctl reload nginx

echo "[8/8] 冒烟测试"
API_OK=0
for _ in $(seq 1 30); do
  if node -e 'const h=require("http");h.get("http://127.0.0.1:3000/api/health",r=>{let b="";r.on("data",d=>b+=d);r.on("end",()=>process.exit(b.indexOf("\"ok\":true")>=0?0:1))}).on("error",()=>process.exit(1))' >/dev/null 2>&1; then
    API_OK=1
    break
  fi
  sleep 1
done
if [ "$API_OK" -ne 1 ]; then
  echo "错误: API 健康检查未通过，查看日志: journalctl -u medical-qc-api -n 50"
  exit 1
fi
if ! HTTP_PORT="$HTTP_PORT" node -e 'const h=require("http");h.get("http://127.0.0.1:"+process.env.HTTP_PORT+"/",r=>{r.resume();process.exit(r.statusCode===200?0:1)}).on("error",()=>process.exit(1))' >/dev/null 2>&1; then
  echo "错误: 网页首页未返回 200，查看 /var/log/nginx/error.log"
  exit 1
fi

VM_IP="$(hostname -I | awk '{print $1}')"
if [ "$HTTP_PORT" = "80" ]; then
  URL="http://${VM_IP}/"
else
  URL="http://${VM_IP}:${HTTP_PORT}/"
fi

echo ""
echo "===== 安装完成 ====="
echo "访问地址:   $URL"
echo "管理员账号: $ADMIN_USER"
echo "管理员密码: $ADMIN_PASS"
echo "数据库密码: $DB_PASS"
echo ""
echo "请立即保存以上密码。重装脚本不会覆盖已有账号密码。"
echo "日常备份:   sudo bash $APP_DIR/backup.sh"
echo "服务状态:   systemctl status medical-qc-api nginx postgresql"
