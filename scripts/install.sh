#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf 'Xbnode 安装失败：%s\n' "$*" >&2
    exit 1
}

version=
panel_interface=
api_host=
api_key=
node_ids=
machine_id=
node_type=
cert_mode=
cert_file=
key_file=
sni_domain=
interactive=false
support_domain=true
while (($#)); do
    case $1 in
        --interface|--api-host|--api-key|--node-id|--machine-id|--node-type|--domain)
            [[ -n ${2:-} ]] || fail "$1 需要填写值。"
            case $1 in
                --interface) panel_interface=$2 ;;
                --api-host) api_host=$2 ;;
                --api-key) api_key=$2 ;;
                --node-id) node_ids=$2 ;;
                --machine-id) machine_id=$2 ;;
                --node-type) node_type=$2 ;;
                --domain) sni_domain=$2 ;;
            esac
            shift 2
            ;;
        --interactive|-i)
            interactive=true
            shift
            ;;
        -h|--help)
            printf '用法：bash install.sh [版本号] [--interface v2node|xbnode --api-host URL (--node-id ID[,ID] | --machine-id ID) --api-key KEY [--node-type 协议] [--domain 域名]]\n      bash install.sh --interactive   交互式向导（参考 V2bX 安装方式，含核心协议选择）\n'
            exit 0
            ;;
        --*) fail "未知选项：$1" ;;
        *)
            [[ -z $version ]] || fail '只接受一个版本号。'
            version=$1
            shift
            ;;
    esac
done

# 交互式向导：无参数且带 --interactive（或 TTY 下无参数）时询问是否自动生成配置。
run_wizard() {
    local answer interface host key ids= mid= deploy= proto= cmode= cfile= kfile= sni=
    printf '是否自动生成配置文件？[y/N] '
    read -r answer
    [[ $answer == y || $answer == Y ]] || { printf '跳过配置生成，仅安装二进制。\n'; return 0; }
    printf '面板接口：\n  1. xbnode（默认）\n  2. v2node\n选择 [1]：'
    read -r interface
    case ${interface:-1} in
        1 | xbnode) interface=xbnode ;;
        2 | v2node) interface=v2node ;;
        *) fail '无效的面板接口选择，请输入 1 或 2。' ;;
    esac
    printf '面板地址（如 https://panel.example.com）：'
    read -r host
    if [[ $interface == xbnode ]]; then
        printf '部署模式：\n  1. 独立部署（按节点独立安装，v2bx 习惯）\n  2. 机器模式（整台机器一个 Token）\n选择 [1]：'
        read -r deploy
        case ${deploy:-1} in
            1 | '') deploy=node ;;
            2 | machine) deploy=machine ;;
            *) fail '无效的部署模式选择，请输入 1 或 2。' ;;
        esac
        if [[ $deploy == machine ]]; then
            printf '机器 ID：'
            read -r mid
        else
            printf '节点 ID（多个用英文逗号分隔）：'
            read -r ids
            printf '节点传输协议：\n  1. Shadowsocks\n  2. Vless\n  3. Vmess\n  4. Hysteria2\n  5. Trojan\n  6. Tuic\n  7. AnyTLS\n选择 [1]：'
            read -r proto
            case ${proto:-1} in
                1) node_type=Shadowsocks ;;
                2) node_type=Vless ;;
                3) node_type=Vmess ;;
                4) node_type=Hysteria2 ;;
                5) node_type=Trojan ;;
                6) node_type=Tuic ;;
                7) node_type=AnyTLS ;;
                *) fail '无效的协议选择，请输入 1-7。' ;;
            esac
        fi
    else
        printf '节点 ID（多个用英文逗号分隔）：'
        read -r ids
    fi
    printf '通信密钥（面板 系统配置→节点配置→通讯密钥，或节点行「复制」）：'
    read -r key
    if [[ $interface == xbnode && $deploy == node ]]; then
        printf '证书模式：\n  1. none（不启用证书）\n  2. http（ACME HTTP-01 自动申请）\n  3. dns（ACME DNS-01 自动申请）\n  4. self（自签证书）\n  5. file（已有证书文件）\n选择 [1]：'
        read -r cmode
        case ${cmode:-1} in
            1 | none) cmode=none ;;
            2 | http) cmode=http ;;
            3 | dns) cmode=dns ;;
            4 | self) cmode=self ;;
            5 | file) cmode=file ;;
            *) fail '无效的证书模式选择，请输入 1-5。' ;;
        esac
        if [[ $cmode == file ]]; then
            printf '证书文件路径（PEM）：'
            read -r cfile
            printf '私钥文件路径（PEM）：'
            read -r kfile
        elif [[ $cmode == http || $cmode == dns ]]; then
            printf '提示：证书由 xbnode 运行时经 ACME 自动申请（%s 模式），需面板节点已开启 TLS 且 cert_mode 一致。\n' "$cmode"
            printf 'SNI 域名（ACME 签发用，需解析到本机）：'
            read -r sni
        fi
    fi
    if [[ $interface == xbnode ]]; then
        validate_xboard_token "$host" "$key" || printf '警告：通信密钥预校验未通过（面板多实例缓存可能不一致），继续安装；若节点不上线请核对 系统配置→节点配置→通讯密钥。\n'
    fi
    if [[ $interface == xbnode && $deploy == node && -n $node_type && -n $ids ]]; then
        local first_id=${ids%%,*} body actual
        body=$(curl -fsS -m 15 "${host%/}/api/v2/server/config?token=***&node_id=${first_id}" -H 'Accept: application/json' 2>/dev/null) || body=
        if [[ -n $body ]]; then
            actual=$(printf '%s' "$body" | grep -o '"protocol":"[^"]*"' | head -1 | cut -d'"' -f4)
            tls_flag=$(printf '%s' "$body" | grep -o '"tls":[0-9]*' | head -1 | cut -d: -f2)
            local actual_lc nt_lc
            actual_lc=$(printf '%s' "$actual" | tr 'A-Z' 'a-z')
            nt_lc=$(printf '%s' "$node_type" | tr 'A-Z' 'a-z')
            if [[ -n $actual && $actual_lc != $nt_lc ]]; then
                fail "面板节点 ${first_id} 实际协议为 ${actual}，与所选 ${node_type} 不一致。请在面板把该节点协议改成 ${node_type}，或重装时选对协议。"
            fi
            # V2bX 语义：Hysteria2/TUIC/AnyTLS 为 QUIC 原生 TLS，必须有证书。
            # xbnode 的证书由面板节点 TLS 设置下发（cert_mode: http/dns 自动签发的 ACME，self 自签，或 PEM）。
            case $nt_lc in
                hysteria2|tuic|anytls)
                    if [[ ${tls_flag:-0} == 0 ]]; then
                        fail "协议 ${node_type} 必须启用 TLS（v2bx 同规则：QUIC 原生 TLS）。请在面板节点 ${first_id} 开启 TLS 并配置证书（cert_mode http/dns 自动申请，或 self/已有证书）。"
                    fi
                    ;;
                trojan)
                    if [[ ${tls_flag:-0} == 0 ]]; then
                        printf "提示：Trojan 通常启用 TLS。当前面板节点 %s 未开启 TLS，如客户端连不上请检查面板 TLS 设置。\n" "$first_id"
                    fi
                    ;;
            esac
        fi
    fi
    if [[ $interface == xbnode && $deploy == machine ]]; then
        :
    elif [[ $interface == xbnode ]]; then
        printf '独立部署节点安装命令（v2bx 习惯，每节点单独执行）：\n'
        printf '  bash install.sh --interface xbnode --api-host %s --node-id %s --api-key %s --node-type %s\n' "$host" "${ids:-<NODE_ID>}" "$key" "${node_type:-Shadowsocks}"
    fi
    panel_interface=$interface
    api_host=$host
    api_key=$key
    node_ids=$ids
    machine_id=$mid
    cert_mode=$cmode
    cert_file=$cfile
    key_file=$kfile
    sni_domain=$sni
}

# 节点模式预校验：用通信密钥打 V2 handshake，失败时给出明确提示。
validate_xboard_token() {
    local host=$1 key=***
    command -v curl >/dev/null 2>&1 || { printf '跳过密钥校验（无 curl）。\n'; return 0; }
    local body
    body=$(curl -fsS -m 15 "${host%/}/api/v2/server/handshake?token=***" -H 'Accept: application/json' 2>/dev/null) || return 1
    [[ $body == *'"websocket"'* || $body == *'enabled'* ]] || return 1
    printf '通信密钥校验通过。\n'
    return 0
}

if [[ $interactive == false && -z $panel_interface && -z $version && -t 0 ]]; then
    interactive=true
fi
if [[ $interactive == true && -z $panel_interface ]]; then
    run_wizard
fi

case $panel_interface in
    '')
        [[ -z $api_host && -z $api_key && -z $node_ids && -z $machine_id ]] || fail '使用面板参数时请填写 --interface v2node 或 xbnode。'
        ;;
    v2node)
        [[ -n $api_host && -n $api_key && -n $node_ids ]] || fail '接入 V2Node 时需要同时填写 --api-host、--node-id 和 --api-key。'
        [[ $node_ids =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || fail '节点 ID 必须是正整数，多个 ID 用英文逗号分隔。'
        [[ $api_host != *[[:cntrl:]]* && $api_key != *[[:cntrl:]]* ]] || fail '面板地址和密钥不能包含控制字符。'
        ;;
    xbnode)
        [[ -n $api_host && -n $api_key ]] || fail '接入 Xboard 时需要填写 --api-host 和 --api-key。'
        [[ $api_host != *[[:cntrl:]]* && $api_key != *[[:cntrl:]]* ]] || fail '面板地址和密钥不能包含控制字符。'
        if [[ -n $machine_id ]]; then
            [[ $machine_id =~ ^[1-9][0-9]*$ ]] || fail '机器 ID 必须是正整数。'
        elif [[ -n $node_ids ]]; then
            [[ $node_ids =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || fail '节点 ID 必须是正整数，多个 ID 用英文逗号分隔。'
        else
            fail '接入 Xboard 时请提供 --machine-id（机器模式）或 --node-id（节点模式）。'
        fi
        if [[ -n $node_type ]]; then
            nt_lc=$(printf '%s' "$node_type" | tr 'A-Z' 'a-z')
            case $nt_lc in
                shadowsocks|vless|vmess|hysteria2|trojan|tuic|anytls) ;;
                *) fail "--node-type 仅支持 Shadowsocks/Vless/Vmess/Hysteria2/Trojan/Tuic/AnyTLS。" ;;
            esac
        fi
        if [[ -n $cert_mode && $cert_mode == file ]]; then
            [[ -n $cert_file && -n $key_file ]] || fail '证书模式为 file 时需要填写证书文件和私钥文件。'
            [[ -f $cert_file ]] || fail "证书文件不存在：$cert_file"
            [[ -f $key_file ]] || fail "私钥文件不存在：$key_file"
        fi
        ;;
    *) fail '不支持指定的面板接口。当前可用接口为 v2node、xbnode。' ;;
esac

yaml_string() {
    local value=${1//\\/\\\\}
    value=${value//\"/\\\"}
    printf '"%s"' "$value"
}

write_config() {
    printf 'schema_version: 2\n'
    case $panel_interface in
        v2node)
            printf '\nremote_configs:\n  panel:\n    interface: %s\n' "$panel_interface"
            printf '    url: %s\n' "$(yaml_string "$api_host")"
            printf '    token: %s\n' "$(yaml_string "$api_key")"
            printf '    node_ids: [%s]\n' "${node_ids//,/, }"
            ;;
        xbnode)
            printf '\nremote_configs:\n  xboard:\n    interface: xbnode\n'
            if [[ -n $machine_id ]]; then
                printf '    mode: machine\n'
                printf '    url: %s\n' "$(yaml_string "$api_host")"
                printf '    machine_id: %s\n' "$machine_id"
                printf '    token: %s\n' "$(yaml_string "$api_key")"
                [[ -n $sni_domain && $support_domain == true ]] && printf '    domain: %s\n' "$(yaml_string "$sni_domain")"
            else
                printf '    mode: node\n'
                printf '    url: %s\n' "$(yaml_string "$api_host")"
                printf '    node_ids: [%s]\n' "${node_ids//,/, }"
                [[ -n $node_type ]] && printf '    node_type: %s\n' "$(yaml_string "$node_type")"
                [[ -n $sni_domain && $support_domain == true ]] && printf '    domain: %s\n' "$(yaml_string "$sni_domain")"
                if [[ -n $cert_mode && $cert_mode == file ]]; then
                    printf '    tls_certificates:\n'
                    printf '      certificate_file: %s\n' "$(yaml_string "$cert_file")"
                    printf '      private_key_file: %s\n' "$(yaml_string "$key_file")"
                fi
                printf '    token: %s\n' "$(yaml_string "$api_key")"
            fi
            ;;
    esac
}

[[ $EUID -eq 0 ]] || fail '请用 root 用户运行。'
[[ $(uname -s) == Linux && -d /run/systemd/system ]] || fail '需要运行 systemd 的 Linux 系统。'

case $(uname -m) in
    x86_64) asset=xbnode-linux-amd64 ;;
    aarch64) asset=xbnode-linux-arm64 ;;
    *) fail '支持 x86_64 和 aarch64。' ;;
esac

for command in curl sha256sum systemctl useradd runuser flock; do
    command -v "$command" >/dev/null || fail "缺少命令 $command。"
done

repository=https://github.com/maogepw/xbnode
if [[ -z $version ]]; then
    latest=$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "$repository/releases/latest")
    version=${latest##*/}
fi
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]] || fail '版本格式应为 v0.0.4 或 v0.0.4-xboard.1。'
release_url="$repository/releases/download/$version"

work_dir=$(mktemp -d)
staged_binary=
staged_config=
cleanup() {
    rm -rf -- "$work_dir"
    if [[ -n $staged_binary ]]; then
        rm -f -- "$staged_binary"
    fi
    if [[ -n $staged_config ]]; then
        rm -f -- "$staged_config"
    fi
}
trap cleanup EXIT

curl -fsSL --retry 3 "$release_url/SHA256SUMS" -o "$work_dir/SHA256SUMS"
expected=$(awk -v asset="$asset" '$2 == asset { print $1 }' "$work_dir/SHA256SUMS")
if [[ -z $expected && $version == v0.0.1 ]]; then
    command -v tar >/dev/null || fail '安装旧版压缩包需要 tar。'
    asset+=.tar.gz
    expected=$(awk -v asset="$asset" '$2 == asset { print $1 }' "$work_dir/SHA256SUMS")
fi
[[ $expected =~ ^[0-9a-f]{64}$ ]] || fail "找不到 $asset 的 SHA-256。"
download="$work_dir/$asset"
curl -fsSL --retry 3 "$release_url/$asset" -o "$download"
(cd "$work_dir" && printf '%s  %s\n' "$expected" "$asset" | sha256sum --check --status) \
    || fail '下载文件的 SHA-256 校验失败。'
if [[ $asset == *.tar.gz ]]; then
    tar --no-same-owner -xzf "$download" -C "$work_dir" xbnode
    download="$work_dir/xbnode"
else
    chmod u+x "$download"
fi
[[ $("$download" --version) == "xbnode ${version#v}" ]] || fail '无法运行当前版本的二进制文件。'

# 探测待装二进制是否支持 domain 字段：旧版（如 v0.0.1）schema 无 domain，写入会导致校验失败。
if [[ -n $sni_domain ]]; then
    probe=$(mktemp)
    printf 'schema_version: 2\nremote_configs:\n  xboard:\n    interface: xbnode\n    mode: node\n    url: "https://probe.example"\n    node_ids: [1]\n    domain: "%s"\n    token: "t"\n' "$sni_domain" > "$probe"
    if ! "$download" check --config "$probe" >/dev/null 2>&1; then
        support_domain=false
        printf '提示：当前二进制不支持 domain 字段，本次配置将省略 domain（升级二进制后重跑即可写入）。\n'
    fi
    rm -f -- "$probe"
fi

config_dir=/etc/xbnode
config="$config_dir/xbnode.yaml"
unit=/etc/systemd/system/xbnode.service
binary=/usr/local/bin/xbnode

exec 9>/run/lock/xbnode-install.lock
flock -n 9 || fail '另一个安装进程正在运行。'

# 旧二进制不支持 domain：先剥掉已有配置里的 domain，再走下面的比对，避免误判为"已有配置"而失败。
if [[ $support_domain == false && -e $config ]]; then
    sed -i '/^    domain: /d' "$config"
fi

create_config=false
if [[ ! -e $config && ! -L $config ]]; then
    create_config=true
elif [[ -n $panel_interface ]] && ! cmp -s "$config" <(write_config); then
    if [[ ! -L $config ]] && cmp -s "$config" <(printf 'schema_version: 2\n'); then
        create_config=true
    else
        fail "已有配置 $config，请在文件的 remote_configs 下修改或添加面板。"
    fi
fi

if ! id xbnode >/dev/null 2>&1; then
    useradd --system --user-group --no-create-home --shell /usr/sbin/nologin xbnode
fi
if [[ ! -d $config_dir ]]; then
    install -d -m 0750 -o root -g xbnode "$config_dir"
fi
if [[ ! -d $config_dir/.xbnode-cache ]]; then
    install -d -m 0750 -o xbnode -g xbnode "$config_dir/.xbnode-cache"
fi
config_to_check=$config
if [[ $create_config == true ]]; then
    staged_config=$(mktemp "$config_dir/.xbnode.yaml.XXXXXXXX")
    write_config > "$staged_config"
    chgrp xbnode "$staged_config"
    chmod 0640 "$staged_config"
    config_to_check=$staged_config
fi

install -d "${binary%/*}"
staged_binary=$(mktemp "${binary}.XXXXXXXX")
install -m 0755 "$download" "$staged_binary"
runuser -u xbnode -- "$staged_binary" check --config "$config_to_check"
if [[ -n $staged_config ]]; then
    mv -fT -- "$staged_config" "$config"
fi
mv -fT -- "$staged_binary" "$binary"

if [[ ! -e $unit && ! -L $unit ]]; then
    cat > "$work_dir/xbnode.service" <<'UNIT'
[Unit]
Description=Xbnode proxy core
Wants=network-online.target
After=network-online.target

[Service]
Type=exec
User=xbnode
Group=xbnode
WorkingDirectory=/etc/xbnode
ExecStart=/usr/local/bin/xbnode run --config /etc/xbnode/xbnode.yaml
Restart=on-failure
RestartSec=3s
LimitNOFILE=262144
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT
    install -m 0644 "$work_dir/xbnode.service" "$unit"
fi

systemctl daemon-reload
systemctl enable xbnode.service
systemctl restart xbnode.service
systemctl is-active --quiet xbnode.service
# 安装管理命令（参考 V2bX 的 V2bX 命令）。
admin_script="$work_dir/xbnode-admin.sh"
curl -fsSL --retry 3 "$repository/raw/main/scripts/xbnode-admin.sh" -o "$admin_script"
install -m 0755 "$admin_script" /usr/local/bin/xbnode-admin
printf 'Xbnode %s 已安装并启动。配置文件：%s\n' "$version" "$config"
printf '管理命令：xbnode（直接运行进入交互菜单）。\n'
