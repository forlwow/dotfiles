#!/usr/bin/env bash
# 输出当前 tmux pane 对应的代理端口与 L2（TCP 监听 + SOCKS5 握手）状态。
set -euo pipefail

port=${1:-}
if [[ ! $port =~ ^[1-9][0-9]{0,4}$ ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
    port=""
    conf="$HOME/.config/dotfiles/proxy.conf"
    if [[ -f $conf ]]; then
        while IFS= read -r line || [[ -n $line ]]; do
            line=${line%$'\r'}
            line=${line#PORT=}
            if [[ $line =~ ^[1-9][0-9]{0,4}$ ]] && (( 10#$line >= 1 && 10#$line <= 65535 )); then
                port=$line
                break
            fi
        done < "$conf"
    fi
fi
: "${port:=7890}"

socks5_handshake() {
    local target_port=$1
    local reply
    command -v timeout >/dev/null 2>&1 && command -v od >/dev/null 2>&1 || return 2
    reply=$(timeout 0.3 bash -c '
        exec 3<>"/dev/tcp/127.0.0.1/$1" 2>/dev/null || exit 1
        printf "\x05\x01\x00" >&3 2>/dev/null || exit 1
        od -An -tx1 -N2 <&3 2>/dev/null
    ' _ "$target_port" 2>/dev/null | tr -d '[:space:]') || return 1
    [[ ${#reply} == 4 && ${reply:0:2} == "05" && ${reply:2:2} != "ff" ]]
}

if ! command -v ss >/dev/null 2>&1; then
    if socks5_handshake "$port"; then
        printf '#[bg=#313244]#[fg=#a6e3a1]#[bold] PORT:%s ON ' "$port"
    else
        printf '#[bg=#313244]#[fg=#f9e2af] PORT:%s N/A ' "$port"
    fi
elif ! ss -H -ltn "sport = :$port" 2>/dev/null | grep -q .; then
    printf '#[bg=#313244]#[fg=#f38ba8] PORT:%s OFF ' "$port"
elif socks5_handshake "$port"; then
    printf '#[bg=#313244]#[fg=#a6e3a1]#[bold] PORT:%s ON ' "$port"
else
    printf '#[bg=#313244]#[fg=#f9e2af] PORT:%s ERR ' "$port"
fi
