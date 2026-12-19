# Xbnode (Xboard 增强分支)

Rust 代理核心，补全 Xboard 节点/机器模式、原生 `xbnode-v1` 路由下发、MPTCP、PROXY Protocol 与安全加固。

## 本分支增强

- **Xboard 双模式**：机器模式 + 节点模式（`node_id`/`node_ids`、`node_type`），UniProxy 配置/用户拉取与流量上报。
- **原生 `xbnode-v1` 路由**：与 v2node 共用路由解析，支持 `xbnode_routing` 与 409 策略冲突报错。
- **Xboard 零侵入路由插件**：`contrib/xboard-plugin/XbnodeRouting/`，把原生路由规则实时编译下发。
- **WebSocket 双向同步**：节点/配置/用户/设备实时同步与跨节点全局设备限制。
- **MPTCP、PROXY Protocol v1/v2**、防伪造白名单。
- **安全修复**：SSRF 规范化、远程文件读取防护、托管准入与计费修复、依赖 CVE 升级。

## 功能一览

| 功能 | 文档 |
| --- | --- |
| 代理协议 | SOCKS5、VLESS、VMess、Trojan、Shadowsocks、AnyTLS、Mieru、Hysteria2、TUIC、Snell、MASQUE、NaïveProxy。[入站](docs/inbounds/README.md) / [出站](docs/outbounds/README.md) |
| 传输与安全 | TCP、WebSocket、HTTPUpgrade、HTTP/2、gRPC、QUIC、XHTTP、mKCP，TLS 与 REALITY。[传输](docs/transports/README.md) / [安全](docs/security/README.md) |
| 路由与 DNS | 域名/IP/来源/端口分流、GeoSite、GeoIP、自定义 DNS。[路由](docs/routing.md) / [DNS](docs/dns.md) |
| 面板托管 | [V2Node](docs/panels/v2node.md) / [Xboard](docs/panels/xbnode.md) / [PPanel](docs/panels/ppanel.md) 同步节点与用户。 |

## Linux 一键安装

适用于 systemd 的 x86_64 / ARM64 Linux（glibc 2.35+，需 `curl`），root 执行：

```bash
curl -fsSLo xbnode-install.sh https://raw.githubusercontent.com/maogepw/xbnode/main/scripts/install.sh && bash xbnode-install.sh
```

接入面板加 `--interface v2node|xbnode --api-host … --node-id|--machine-id … --api-key …`；交互向导加 `--interactive`。脚本生成 `/etc/xbnode/xbnode.yaml` 并启动 `xbnode.service`，节点由面板下发。

## 管理命令

`xbnode` / `xbnode-admin`：交互菜单，或子命令 `start|stop|restart|status|log|enable|disable|config|update|update-shell|version|uninstall`。

**卸载**：`xbnode-admin uninstall`（停服务、删二进制与管理脚本，询问是否删 `/etc/xbnode`）。

## 手动运行

从 [Releases](https://github.com/maogepw/xbnode/releases) 下载二进制（Linux 为 musl 静态），或 `cargo build --release --locked -p xbnode`。配置见[配置参考](docs/configuration.md)。

## 文档

[在线文档](https://maogepw.github.io/xbnode/) · [配置参考](docs/configuration.md) · [示例](docs/configuration-example.md)