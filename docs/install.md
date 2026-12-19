# Linux 一键安装

适用于运行 systemd 的 x86_64 和 ARM64 Linux，要求 glibc 2.35 或更新版本，并已安装 `curl`。用 root 用户执行其中一条。

**安装或更新 Xbnode**

```bash
curl -fsSLo xbnode-install.sh https://raw.githubusercontent.com/maogepw/xbnode/main/scripts/install.sh && bash xbnode-install.sh
```

**安装并接入 V2Node 面板**

```bash
curl -fsSLo xbnode-install.sh https://raw.githubusercontent.com/maogepw/xbnode/main/scripts/install.sh && bash xbnode-install.sh --interface v2node --api-host 'https://panel.example.com' --node-id '12' --api-key '你的节点通讯密钥'
```

**安装并接入 Xboard 机器模式**

```bash
curl -fsSLo xbnode-install.sh https://raw.githubusercontent.com/maogepw/xbnode/main/scripts/install.sh && bash xbnode-install.sh --interface xbnode --api-host 'https://panel.example.com' --machine-id '7' --api-key '你的机器Token'
```

`--interface` 指定面板 API 接口，支持 `v2node` 与 `xbnode`。把示例中的地址、ID 和密钥换成面板提供的值。一个面板有多个节点时，可以写 `--node-id '12,13'`。脚本会生成 `/etc/xbnode/xbnode.yaml` 并启动开机自启的 `xbnode.service`，节点和用户由面板下发。更新时会保留原有配置。

用 `journalctl -u xbnode -f` 查看同步日志。需要手动添加节点时，参见[本地配置](/configuration)，保存后运行 `systemctl restart xbnode`。

**交互式向导（参考 V2bX 安装方式）**

不带参数在终端运行时，脚本会询问「是否自动生成配置文件」，输入 `y` 进入向导，依次填写面板接口、地址、密钥和节点/机器 ID；也可显式加 `--interactive`：

```bash
bash xbnode-install.sh --interactive
```

**卸载**

```bash
xbnode-admin uninstall
```

会停止并移除 `xbnode.service`、二进制与管理脚本，并询问是否同时删除配置目录 `/etc/xbnode`（选 `n` 保留，下次重装自动复用）。也可手动卸载：

```bash
systemctl disable --now xbnode
rm -f /etc/systemd/system/xbnode.service /usr/local/bin/xbnode /usr/local/bin/xbnode-admin
systemctl daemon-reload
rm -rf /etc/xbnode   # 不需要保留配置时
```