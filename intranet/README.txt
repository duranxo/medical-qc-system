病历质控系统 · 内网一键安装包

最短路径：
1. Windows Server 2016 用 create-hyperv-vm.ps1；Windows 11 专业版用 create-hyperv-vm-win11.ps1，建 Ubuntu 24.04 虚机（或手工建）。
2. 装好 Ubuntu 后设置静态内网 IP。
3. 把整个 medical-qc-intranet 目录拷到虚机：scp -r medical-qc-intranet admin@虚机IP:~/
4. 虚机里执行：cd ~/medical-qc-intranet && sudo bash install.sh
5. 屏幕会打印访问地址和 admin 初始密码，浏览器打开即可。

虚机不能上网时：先在能上网的 Ubuntu 24.04 上执行 sudo bash prepare-offline.sh ./offline，
把生成的 offline 目录拷过来，再执行 sudo bash install.sh --offline。

完整说明见《一键安装说明.md》。
