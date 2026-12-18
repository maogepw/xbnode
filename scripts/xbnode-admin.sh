#!/usr/bin/env bash
# xbnode 管理命令（参考 V2bX 的 V2bX 命令设计）。
# 安装后位于 /usr/local/bin/xbnode-admin，直接运行进入交互菜单；xbnode 二进制无参数时也会呼出此菜单。
set -euo pipefail

red=$'\033[0;31m'
green=$'\033[0;32m'
yellow=$'\033[0;33m'
plain=$'\033[0m'

service=xbnode.service
config=/etc/xbnode/xbnode.yaml
binary=/usr/local/bin/xbnode
admin=/usr/local/bin/xbnode-admin
repository=https://github.com/maogepw/xbnode

require_root() {
    [[ $EUID -eq 0 ]] || { printf '%s错误: %s必须使用 root 用户运行此脚本！\n' "$red" "$plain" >&2; exit 1; }
}

installed() { [[ -e $binary || -L $binary ]]; }

check_install() {
    if ! installed; then
        printf '%s错误: %s未安装 xbnode，请先运行安装脚本。\n' "$red" "$plain"
        return 1
    fi
    return 0
}

do_start()   { systemctl start "$service"; }
do_stop()    { systemctl stop "$service"; }
do_restart() { systemctl restart "$service"; }
do_status()  { systemctl status "$service" --no-pager -l || true; }
do_log()     { journalctl -u "$service" -n 50 --no-pager || true; }
do_log_f()   { journalctl -u "$service" -f; }
do_enable()  { systemctl enable "$service"; }
do_disable() { systemctl disable "$service"; }

do_config() {
    require_root
    [[ -e $config ]] || { printf '配置文件 %s 不存在。\n' "$config" >&2; exit 1; }
    "${EDITOR:-vi}" "$config"
    do_restart
    do_status
}

do_version() { "$binary" --version; }

do_update_shell() {
    require_root
    local tmp
    tmp=$(mktemp)
    curl -fsSL --retry 3 "$repository/raw/main/scripts/xbnode-admin.sh" -o "$tmp"
    bash -n "$tmp" || { printf '%s错误: %s下载的脚本语法异常，已放弃更新。\n' "$red" "$plain" >&2; rm -f "$tmp"; exit 1; }
    install -m 0755 "$tmp" "$admin"
    rm -f "$tmp"
    printf '%s管理脚本已更新到最新版。%s\n' "$green" "$plain"
}

do_update() {
    require_root
    local version=${1:-} asset expected download
    if [[ -z $version ]]; then
        version=$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "$repository/releases/latest")
        version=${version##*/}
    fi
    case $(uname -m) in
        x86_64) asset=xbnode-linux-amd64 ;;
        aarch64) asset=xbnode-linux-arm64 ;;
        *) printf '支持 x86_64 和 aarch64。\n' >&2; exit 1 ;;
    esac
    download=$(mktemp)
    curl -fsSL --retry 3 "$repository/releases/download/$version/SHA256SUMS" -o "$download.sum"
    expected=$(awk -v asset="$asset" '$2 == asset { print $1 }' "$download.sum")
    [[ $expected =~ ^[0-9a-f]{64}$ ]] || { printf '找不到 %s 的 SHA-256。\n' "$asset" >&2; exit 1; }
    curl -fsSL --retry 3 "$repository/releases/download/$version/$asset" -o "$download"
    (printf '%s  %s\n' "$expected" "$asset" | (cd "$(dirname "$download")" && sha256sum --check --status)) \
        || { printf 'SHA-256 校验失败。\n' >&2; exit 1; }
    chmod u+x "$download"
    install -m 0755 "$download" "$binary"
    rm -f "$download" "$download.sum"
    do_restart
    printf '已更新到 %s 并重启。\n' "$version"
}

do_uninstall() {
    require_root
    local ans keep=
    printf '将停止并移除 xbnode.service、二进制（%s）与本管理脚本。\n' "$binary"
    read -rp '确认卸载？[y/N] ' ans
    case "$ans" in
        y|Y|yes|YES) ;;
        *) printf '已取消。\n'; return 0 ;;
    esac
    read -rp '同时删除配置目录 /etc/xbnode？[Y/n] ' ans
    case "$ans" in
        n|N|no|NO) keep=true ;;
    esac
    systemctl disable --now "$service" 2>/dev/null || true
    rm -f /etc/systemd/system/"$service" "$binary" "$admin"
    systemctl daemon-reload
    systemctl reset-failed 2>/dev/null || true
    if [[ $keep == true ]]; then
        printf '配置目录 /etc/xbnode 已保留（下次重装会自动复用；不再需要时可手动删除）。\n'
    else
        rm -rf /etc/xbnode
        printf '配置目录 /etc/xbnode 已一并删除。\n'
    fi
    printf '卸载完成。\n'
}

show_status() {
    if ! installed; then
        printf 'xbnode状态: %s未安装%s\n' "$red" "$plain"
        return 0
    fi
    if systemctl is-active --quiet "$service"; then
        printf 'xbnode状态: %s已运行%s\n' "$green" "$plain"
    else
        printf 'xbnode状态: %s未运行%s\n' "$yellow" "$plain"
    fi
    if systemctl is-enabled --quiet "$service" 2>/dev/null; then
        printf '开机自启: %s已设置%s\n' "$green" "$plain"
    else
        printf '开机自启: %s未设置%s\n' "$yellow" "$plain"
    fi
}

pause_menu() {
    printf '\n%s按回车返回主菜单: %s' "$yellow" "$plain"
    read -r _
}

show_usage() {
    printf 'Xbnode 管理脚本使用方法：\n'
    printf -- '------------------------------------------\n'
    printf 'xbnode              - 显示管理菜单（功能更多）\n'
    printf 'xbnode-admin        - 显示管理菜单（功能更多）\n'
    printf 'xbnode-admin start  - 启动 xbnode\n'
    printf 'xbnode-admin stop   - 停止 xbnode\n'
    printf 'xbnode-admin restart- 重启 xbnode\n'
    printf 'xbnode-admin status - 查看 xbnode 状态\n'
    printf 'xbnode-admin log    - 查看 xbnode 日志\n'
    printf 'xbnode-admin enable - 设置 xbnode 开机自启\n'
    printf 'xbnode-admin disable- 取消 xbnode 开机自启\n'
    printf 'xbnode-admin config - 修改配置并重启\n'
    printf 'xbnode-admin update - 更新 xbnode 核心\n'
    printf 'xbnode-admin update x.x.x - 安装 xbnode 指定版本\n'
    printf 'xbnode-admin update-shell - 升级 xbnode 管理脚本\n'
    printf 'xbnode-admin uninstall - 卸载 xbnode\n'
    printf 'xbnode-admin version - 查看 xbnode 版本\n'
    printf 'xbnode --version    - 查看 xbnode 版本\n'
    printf -- '------------------------------------------\n'
}

show_menu() {
    printf '\n  %sXbnode 后端管理脚本%s\n' "$green" "$plain"
    printf -- '--- https://github.com/maogepw/xbnode ---\n'
    printf '  %s0.%s 修改配置\n' "$green" "$plain"
    printf -- '————————————————\n'
    printf '  %s1.%s 启动 xbnode\n' "$green" "$plain"
    printf '  %s2.%s 停止 xbnode\n' "$green" "$plain"
    printf '  %s3.%s 重启 xbnode\n' "$green" "$plain"
    printf '  %s4.%s 查看 xbnode 状态\n' "$green" "$plain"
    printf '  %s5.%s 查看 xbnode 日志\n' "$green" "$plain"
    printf -- '————————————————\n'
    printf '  %s6.%s 设置 xbnode 开机自启\n' "$green" "$plain"
    printf '  %s7.%s 取消 xbnode 开机自启\n' "$green" "$plain"
    printf -- '————————————————\n'
    printf '  %s8.%s 更新 xbnode 核心\n' "$green" "$plain"
    printf '  %s9.%s 查看 xbnode 版本\n' "$green" "$plain"
    printf ' %s10.%s 升级 xbnode 管理脚本\n' "$green" "$plain"
    printf ' %s11.%s 卸载 xbnode\n' "$green" "$plain"
    printf ' %s12.%s 退出脚本\n' "$green" "$plain"
    printf -- '————————————————\n'
    show_status
    local num
    printf '\n'
    read -rp "请输入选择 [0-12]: " num || exit 0
    case $num in
        0) check_install && do_config ;;
        1) check_install && do_start ;;
        2) check_install && do_stop ;;
        3) check_install && do_restart ;;
        4) check_install && do_status ;;
        5) check_install && do_log ;;
        6) check_install && do_enable ;;
        7) check_install && do_disable ;;
        8) check_install && do_update ;;
        9) check_install && do_version ;;
        10) do_update_shell ;;
        11) check_install && do_uninstall ;;
        12) exit 0 ;;
        *) printf '%s请输入正确的数字 [0-12]%s\n' "$red" "$plain" ;;
    esac
    pause_menu
}

cmd=${1:-menu}
case $cmd in
    start) do_start ;;
    stop) do_stop ;;
    restart) do_restart ;;
    status) do_status ;;
    log) do_log_f ;;
    enable) do_enable ;;
    disable) do_disable ;;
    config) do_config ;;
    version) do_version ;;
    update) shift; do_update "${1:-}" ;;
    update-shell) do_update_shell ;;
    uninstall) do_uninstall ;;
    menu|"")
        require_root
        while true; do show_menu || true; done
        ;;
    *)
        show_usage
        exit 1
        ;;
esac
