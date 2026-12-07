# 病历信息管理与统计分析系统

面向医院科室的病历质量统计工具：录入住院号、患者姓名、出院科室与病历缺陷，自动完成月度归集、统计分析、14 项专项质控与 Excel 导出。支持多人共享、角色权限与服务端数据存储。

**版本** 1.0 · **发布日期** 2026-12-03 · **作者** 阳增勰 · 免费软件，自由使用。

## 功能

- 病历录入：出院日期、科室、主管医生、反馈、整改、质控人等字段，表单值自动记忆
- 数据统计：按月份筛选、趋势图、缺陷分布、科室/医生/质控人分组统计
- 14 项专项质控：逐项记录符合情况，按科室与医生汇总
- 数据管理：Excel（.xlsx）、CSV、JSON 备份导出，JSON 导入与示例数据
- 权限管理：`admin` / `qc` / `doctor` 三种角色，管理员可增删用户、重置密码、查看审计日志
- 关于弹窗：显示软件信息与版本

## 目录结构

```
.
├── index.html                  浏览器端应用（单文件前端）
├── server.js                   Express API 服务
├── schema.sql                  PostgreSQL 表结构
├── seed.js                     初始化管理员账号
├── package.json / .env.example 依赖与配置模板
├── nginx.medical-qc.conf       Nginx 反代示例（域名为占位符）
├── medical-qc-api.service      systemd 服务示例
└── intranet/                   内网离线一键安装方案
    ├── install.sh              Ubuntu 24.04 一键安装（支持 --offline）
    ├── prepare-offline.sh      在联网机器上准备离线系统依赖
    ├── create-hyperv-vm*.ps1   Windows Server 2016 / Win11 建虚机脚本
    ├── 一键安装说明.md          完整部署与维护说明
    └── app/                    内网版应用文件与配置模板
```

## 快速开始

### 方式 A：Ubuntu 服务器（有外网）

```bash
# 1. 安装依赖
sudo apt update
sudo apt install -y nodejs npm nginx postgresql

# 2. 建库并初始化表结构
sudo -u postgres psql -c "CREATE USER qc WITH PASSWORD '换成强密码';"
sudo -u postgres psql -c "CREATE DATABASE qcdb OWNER qc;"
sudo -u postgres psql -d qcdb -f schema.sql

# 3. 配置环境变量
cp .env.example .env
# 编辑 .env：设置 DATABASE_URL / JWT_SECRET / ADMIN_PASSWORD
npm install --omit=dev
ADMIN_PASSWORD='管理员初始密码' npm run seed

# 4. 启动 API（建议用 systemd 托管，见 medical-qc-api.service）
npm start
```

前端直接由 Nginx 提供静态文件，`/api/` 反代到 `127.0.0.1:3000`，配置见 `nginx.medical-qc.conf`。生产环境务必配置 HTTPS。

### 方式 B：内网离线一键安装

适合 Windows Server 2016 或 Windows 11 + Hyper-V + Ubuntu 24.04 的局域网环境，无需域名与公网。

1. 在宿主机用 `intranet/create-hyperv-vm.ps1`（Server 2016）或 `create-hyperv-vm-win11.ps1`（Win11）创建 Ubuntu 24.04 虚机，使用**外部虚拟交换机**让虚机获得局域网 IP。
2. 将整个 `intranet/` 目录拷入虚机。
3. 执行 `sudo bash install.sh`；无外网的机器先在同为 Ubuntu 24.04 的联网机器上执行 `prepare-offline.sh ./offline`，拷入后再用 `sudo bash install.sh --offline`。
4. 屏幕会打印访问地址与 admin 初始密码，局域网浏览器打开 `http://虚机IP/` 即可。

详见 `intranet/一键安装说明.md`。仓库中不含 `node_modules`，离线安装前需在有网环境执行 `npm install --omit=dev` 将其放入 `intranet/app/`。

## 配置说明

| 变量 | 说明 |
| --- | --- |
| `DATABASE_URL` | PostgreSQL 连接串，格式 `postgresql://用户:密码@127.0.0.1:5432/qcdb` |
| `JWT_SECRET` | 登录令牌签名密钥，用 `openssl rand -hex 32` 生成 |
| `PORT` | API 监听端口，默认 3000，只绑定 127.0.0.1 |
| `ADMIN_USER` | 初始管理员账号，默认 `admin` |
| `ADMIN_PASSWORD` | 初始管理员密码，至少 6 位，仅 seed 时使用 |
| `DB_SSL` | 数据库是否启用 SSL，内网默认 `false` |

## 安全提示

- **不要提交 `.env` 或任何密钥文件**；本仓库的 `.gitignore` 已排除它们。
- `JWT_SECRET` 必须随机生成并保密；更换后所有用户需重新登录。
- 内网版本为纯 HTTP，**不要将 80 端口映射到公网**；确需远程访问请使用 VPN。
- 定期执行备份（公网可用数据库定时 dump，内网见 `intranet/app/backup.sh`）。

## 许可

MIT License，详见 [LICENSE](LICENSE)。免费软件，允许自由使用与修改。
