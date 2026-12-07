# 离线依赖目录

内网 VM 无法访问 Ubuntu 软件源时，需要事先在这里放好系统依赖包。

## 生成方法

在**另一台能上网的 Ubuntu 24.04（amd64）**机器上，把整个安装包解压后执行：

```bash
sudo bash prepare-offline.sh /path/to/medical-qc-intranet/offline
```

脚本会生成：

- `offline/debs/*.deb`：nodejs、npm、postgresql、nginx 及全部依赖
- `offline/debs/Packages.gz`：本地 apt 源索引

然后把整个 `medical-qc-intranet` 目录拷贝到内网 VM，执行：

```bash
sudo bash install.sh --offline
```

## 注意

- 生成依赖的机器与内网 VM 必须同为 **Ubuntu 24.04 + amd64**，否则可能出现版本不匹配。
- 应用自身的 Node 依赖（`node_modules`）已随包提供，**不需要联网 npm install**。
- 如果内网 VM 能上网（例如通过 Hyper-V 外部交换机共享宿主机网络），直接 `sudo bash install.sh` 即可，不必准备此目录。
