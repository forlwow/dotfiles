#!/usr/bin/env bash
# 输出当前 tmux pane 对应的代理端口与 TCP 监听状态。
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

if ! command -v ss >/dev/null 2>&1; then
    printf '#[bg=#313244]#[fg=#f9e2af] PORT:%s N/A ' "$port"
elif ss -H -ltn "sport = :$port" 2>/dev/null | grep -q .; then
    printf '#[bg=#313244]#[fg=#a6e3a1]#[bold] PORT:%s ON ' "$port"
else
    printf '#[bg=#313244]#[fg=#f38ba8] PORT:%s OFF ' "$port"
fi
