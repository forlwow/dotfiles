#!/usr/bin/env bash
# Standalone installer for forlwow/dotfiles (generated from src/install.sh.in + components/).
# Do not edit generated payloads directly if developing in the repo; run: bash scripts/build.sh
# Install tmux and/or proxy configuration for the current user; no sudo required.
set -euo pipefail

BUILTIN_DEFAULT_PORT=7890

usage() {
    cat <<'USAGE'
Usage: bash install.sh [OPTIONS]

Install or update tmux and proxy components, keeping a single backup in
~/.config/dotfiles/backup before modifying existing files.

Options:
  --tmux           Install or update the tmux component (config + tma/tmm aliases)
  --proxy          Install or update the proxy component (proxy commands + tmux status)
  --port <PORT>    Set default proxy port (1-65535; requires --proxy)
  -h, --help       Show this help message

Without component options in an interactive terminal, opens a selection menu.
USAGE
}

write_tmux_conf() {
    cat <<'__DOTFILES_EMBED_TMUX_CONF__'
# 鼠标与快捷键
set -g mouse on
set -g prefix C-a
unbind C-b
bind C-a send-prefix

# 基础设置
set -g history-limit 10000
set -sg escape-time 100
set -g set-clipboard on
set -g default-terminal "screen-256color"

# 状态栏
set -g status on
set -g status-interval 1
set -g status-position bottom
set -g status-justify left
set -g status-style "bg=#1e1e2e,fg=#cdd6f4"

# 自动缩写家目录；超长时显示 .../ + 最后 32 个字符（最多 36 字符）。
# 按字符截断，可能从目录名中间开始；不额外启动路径检测进程。
set -g status-left-length 100
set -g status-left "#[bg=#89b4fa]#[fg=#1e1e2e]#[bold] ❐ #S #[bg=#313244]#[fg=#74c7ec]#[bold] 📁 #{=|-32|.../:#{?#{==:#{pane_current_path},#{HOME}},~,#{s|^#{HOME}/|~/|:pane_current_path}}} #[bg=#1e1e2e]#[fg=#313244] "

# 窗口标签
setw -g window-status-format "#[fg=#6c7086]#[bg=#1e1e2e] #I:#W "
setw -g window-status-current-format "#[bg=#45475a]#[fg=#cba6f7]#[bold] #I:#W* "

# 基础右侧状态栏（仅显示时间；安装 proxy 组件后会由 proxy 区块扩展）
set -g status-right-length 120
set -g status-right "#[bg=#fab387]#[fg=#1e1e2e]#[bold] %H:%M "
__DOTFILES_EMBED_TMUX_CONF__
}

write_tmux_bashrc() {
    cat <<'__DOTFILES_EMBED_TMUX_BASHRC__'
# tmux Bash 快捷命令
[[ $- == *i* ]] || return 0

alias tm='tmux'
alias tma='tmux attach -t'
alias tmn='tmux new -s'
alias tml='tmux ls'
alias tmk='tmux kill-session -t'
alias tmr='tmux source-file ~/.tmux.conf && echo "tmux config reloaded!"'
alias tmm='tmux new-session -A -s main'
__DOTFILES_EMBED_TMUX_BASHRC__
}

write_proxy_tmux_conf() {
    cat <<'__DOTFILES_EMBED_PROXY_TMUX_CONF__'
# 端口检查与 ENV 分开：PORT 显示当前 pane 所选端口及其 TCP 监听状态。
# ENV 来自当前 pane 的 Bash 同步；尚未同步时显示 ?。
set -g status-right-length 140
set -g status-right "#(\"#{HOME}/.config/dotfiles/tmux-proxy-status.sh\" \"#{@proxy_port}\")#[bg=#313244]#[fg=#585b70]|#[bg=#313244]#[fg=#{?#{==:#{@proxy_env},on},#a6e3a1,#{?#{==:#{@proxy_env},off},#f38ba8,#f9e2af}}] ENV:#{?#{==:#{@proxy_env},on},ON,#{?#{==:#{@proxy_env},off},OFF,?}} #[bg=#fab387]#[fg=#1e1e2e]#[bold] %H:%M "
__DOTFILES_EMBED_PROXY_TMUX_CONF__
}

write_proxy_bashrc() {
    cat <<'__DOTFILES_EMBED_PROXY_BASHRC__'
# Bash 代理管理组件：由 ~/.bashrc 加载，可独立于 tmux 使用。
[[ $- == *i* ]] || return 0

_DOTFILES_PROXY_BUILTIN_PORT=7890
_DOTFILES_PROXY_CONF_DIR="$HOME/.config/dotfiles"
_DOTFILES_PROXY_CONF_FILE="$_DOTFILES_PROXY_CONF_DIR/proxy.conf"

_dotfiles_proxy_valid_port() {
    local port=${1:-}
    [[ $port =~ ^[1-9][0-9]{0,4}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 ))
}

_dotfiles_proxy_read_disk_port() {
    local line
    [[ -f $_DOTFILES_PROXY_CONF_FILE ]] || return 1
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        line=${line#PORT=}
        if _dotfiles_proxy_valid_port "$line"; then
            printf '%s\n' "$line"
            return 0
        fi
    done < "$_DOTFILES_PROXY_CONF_FILE"
    return 1
}

_dotfiles_proxy_write_disk_port() {
    local port=$1
    local pending
    mkdir -p -- "$_DOTFILES_PROXY_CONF_DIR"
    pending=$(mktemp "$_DOTFILES_PROXY_CONF_DIR/.proxy.conf.XXXXXX") || return 1
    printf 'PORT=%s\n' "$port" > "$pending"
    chmod 644 "$pending"
    mv -fT -- "$pending" "$_DOTFILES_PROXY_CONF_FILE"
}

_dotfiles_proxy_init_session_port() {
    local disk_port
    if disk_port=$(_dotfiles_proxy_read_disk_port); then
        _DOTFILES_PROXY_DEFAULT_PORT=$disk_port
    else
        _DOTFILES_PROXY_DEFAULT_PORT=$_DOTFILES_PROXY_BUILTIN_PORT
    fi
    _DOTFILES_PROXY_PORT=$_DOTFILES_PROXY_DEFAULT_PORT
}

# 同步实际导出的非空代理变量及当前选中端口到当前 tmux pane。
# 保留进入函数时的退出码，避免影响提示符中的上一条命令状态。
_dotfiles_sync_proxy_env() {
    local saved_status=$?
    [[ -n ${TMUX:-} && -n ${TMUX_PANE:-} ]] || return "$saved_status"

    local name declaration attributes state=off
    for name in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY; do
        [[ -n ${!name-} ]] || continue
        declaration=$(declare -p "$name" 2>/dev/null) || continue
        attributes=${declaration#declare -}
        attributes=${attributes%% *}
        if [[ $attributes == *x* ]]; then
            state=on
            break
        fi
    done

    # 每次提示符都同步，确保退出嵌套 shell 后可恢复外层 shell 的状态。
    command tmux set-option -p -t "$TMUX_PANE" @proxy_env "$state" 2>/dev/null || :
    if [[ -n ${_DOTFILES_PROXY_PORT:-} ]]; then
        command tmux set-option -p -t "$TMUX_PANE" @proxy_port "$_DOTFILES_PROXY_PORT" 2>/dev/null || :
    fi
    return "$saved_status"
}

_dotfiles_proxy_enable_port() {
    local port=$1
    _DOTFILES_PROXY_PORT=$port
    export http_proxy="http://127.0.0.1:${port}"
    export https_proxy="http://127.0.0.1:${port}"
    export HTTPS_PROXY="http://127.0.0.1:${port}"
    export all_proxy="socks5h://127.0.0.1:${port}"
    export ALL_PROXY="socks5h://127.0.0.1:${port}"
    # 不设置 HTTP_PROXY，清除可能遗留的不同地址。
    unset HTTP_PROXY
    _dotfiles_sync_proxy_env
    if [[ -n ${TMUX:-} ]]; then
        command tmux refresh-client -S 2>/dev/null || :
    fi
    printf 'Proxy ON (port: %s; HTTP: %s; SOCKS: %s)\n' "$port" "$http_proxy" "$all_proxy"
}

_dotfiles_proxy_strip_block() {
    local file=$1
    local output=$2
    awk '
        $0 == "# >>> forlwow/dotfiles:proxy >>>" {
            if (inside != "" || seen_proxy++) exit 1
            inside = "proxy"
            next
        }
        $0 == "# <<< forlwow/dotfiles:proxy <<<" {
            if (inside != "proxy") exit 1
            inside = ""
            next
        }
        $0 == "# >>> forlwow/dotfiles:tmux >>>" {
            if (inside != "" || seen_tmux++) exit 1
            inside = "tmux"
            print
            next
        }
        $0 == "# <<< forlwow/dotfiles:tmux <<<" {
            if (inside != "tmux") exit 1
            inside = ""
            print
            next
        }
        $0 == "# >>> forlwow/dotfiles >>>" {
            if (inside != "" || seen_legacy++) exit 1
            inside = "legacy"
            print
            next
        }
        $0 == "# <<< forlwow/dotfiles <<<" {
            if (inside != "legacy") exit 1
            inside = ""
            print
            next
        }
        inside == "proxy" { next }
        { print }
        END { if (inside != "") exit 1 }
    ' "$file" > "$output"
}

_dotfiles_proxy_remove() {
    local stage_dir tmp_backup backup_dir changed_any=0
    local bashrc="$HOME/.bashrc"
    local tmux_conf="$HOME/.tmux.conf"
    local bashrc_changed=0 tmux_changed=0
    local dest pending

    if [[ -L "$bashrc" && ! -f "$bashrc" ]]; then
        printf 'Cannot update a broken .bashrc symlink.\n' >&2
        return 1
    fi

    stage_dir=$(mktemp -d) || return 1

    if [[ -f "$bashrc" ]]; then
        if ! _dotfiles_proxy_strip_block "$bashrc" "$stage_dir/.bashrc"; then
            rm -rf -- "$stage_dir"
            printf 'Invalid dotfiles marker block in %s; no files changed.\n' "$bashrc" >&2
            return 1
        fi
        if ! bash -n "$stage_dir/.bashrc"; then
            rm -rf -- "$stage_dir"
            printf 'Updated .bashrc failed syntax check; no files changed.\n' >&2
            return 1
        fi
        if ! cmp -s -- "$stage_dir/.bashrc" "$bashrc"; then
            bashrc_changed=1
            changed_any=1
        fi
    fi

    if [[ -f "$tmux_conf" ]]; then
        if ! _dotfiles_proxy_strip_block "$tmux_conf" "$stage_dir/.tmux.conf"; then
            rm -rf -- "$stage_dir"
            printf 'Invalid dotfiles marker block in %s; no files changed.\n' "$tmux_conf" >&2
            return 1
        fi
        if ! cmp -s -- "$stage_dir/.tmux.conf" "$tmux_conf"; then
            tmux_changed=1
            changed_any=1
        fi
    fi

    if [[ -f "$_DOTFILES_PROXY_CONF_FILE" || -f "$_DOTFILES_PROXY_CONF_DIR/proxy.sh" || -f "$_DOTFILES_PROXY_CONF_DIR/tmux-proxy-status.sh" ]]; then
        changed_any=1
    fi

    if (( changed_any )); then
        mkdir -p -- "$_DOTFILES_PROXY_CONF_DIR"
        tmp_backup=$(mktemp -d "$_DOTFILES_PROXY_CONF_DIR/.backup-staging.XXXXXX") || {
            rm -rf -- "$stage_dir"
            return 1
        }
        chmod 700 "$tmp_backup"
        local backed_up=0
        if (( bashrc_changed )); then
            cp -pL -- "$bashrc" "$tmp_backup/.bashrc"
            backed_up=1
        fi
        if (( tmux_changed )); then
            cp -pL -- "$tmux_conf" "$tmp_backup/.tmux.conf"
            backed_up=1
        fi
        local f
        for f in proxy.conf proxy.sh tmux-proxy-status.sh; do
            if [[ -f "$_DOTFILES_PROXY_CONF_DIR/$f" ]]; then
                cp -pL -- "$_DOTFILES_PROXY_CONF_DIR/$f" "$tmp_backup/$f"
                backed_up=1
            fi
        done

        backup_dir="$_DOTFILES_PROXY_CONF_DIR/backup"
        if (( backed_up )); then
            rm -rf -- "$backup_dir"
            mv -- "$tmp_backup" "$backup_dir"
        else
            rm -rf -- "$tmp_backup"
        fi
    fi

    if (( bashrc_changed )); then
        dest="$bashrc"
        if [[ -L "$dest" ]]; then
            dest=$(readlink -f -- "$dest")
        fi
        pending=$(mktemp "$(dirname -- "$dest")/.dotfiles-write.XXXXXX") || {
            rm -rf -- "$stage_dir"
            return 1
        }
        cp -- "$stage_dir/.bashrc" "$pending"
        chmod --reference="$dest" "$pending"
        mv -fT -- "$pending" "$dest"
    fi

    if (( tmux_changed )); then
        dest="$tmux_conf"
        if [[ -L "$dest" ]]; then
            dest=$(readlink -f -- "$dest")
        fi
        pending=$(mktemp "$(dirname -- "$dest")/.dotfiles-write.XXXXXX") || {
            rm -rf -- "$stage_dir"
            return 1
        }
        cp -- "$stage_dir/.tmux.conf" "$pending"
        chmod --reference="$dest" "$pending"
        mv -fT -- "$pending" "$dest"
    fi

    rm -rf -- "$stage_dir"
    rm -f -- \
        "$_DOTFILES_PROXY_CONF_FILE" \
        "$_DOTFILES_PROXY_CONF_DIR/proxy.sh" \
        "$_DOTFILES_PROXY_CONF_DIR/tmux-proxy-status.sh"

    unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY

    if command -v tmux >/dev/null 2>&1 && command tmux has-session 2>/dev/null; then
        local pane
        while IFS= read -r pane; do
            [[ -n $pane ]] || continue
            command tmux set-option -p -u -t "$pane" @proxy_env 2>/dev/null || :
            command tmux set-option -p -u -t "$pane" @proxy_port 2>/dev/null || :
        done < <(command tmux list-panes -a -F '#{pane_id}' 2>/dev/null || :)
        if [[ -f "$tmux_conf" ]]; then
            command tmux source-file "$tmux_conf" 2>/dev/null || :
        fi
        command tmux refresh-client -S 2>/dev/null || :
    fi

    if declare -p PROMPT_COMMAND 2>/dev/null | grep -q 'declare -a'; then
        local _new_pc=() _item
        for _item in "${PROMPT_COMMAND[@]}"; do
            [[ $_item == '_dotfiles_sync_proxy_env' ]] && continue
            _new_pc+=("$_item")
        done
        if (( ${#_new_pc[@]} )); then
            PROMPT_COMMAND=("${_new_pc[@]}")
        else
            unset PROMPT_COMMAND
        fi
    elif [[ -n ${PROMPT_COMMAND:-} ]]; then
        PROMPT_COMMAND=${PROMPT_COMMAND//_dotfiles_sync_proxy_env/}
        PROMPT_COMMAND=${PROMPT_COMMAND//;;/;}
        PROMPT_COMMAND=${PROMPT_COMMAND#;}
        PROMPT_COMMAND=${PROMPT_COMMAND%;}
        [[ -n $PROMPT_COMMAND ]] || unset PROMPT_COMMAND
    fi

    printf 'Proxy component removed.\n'
    if (( changed_any )); then
        printf 'Backup: %s\n' "$_DOTFILES_PROXY_CONF_DIR/backup"
    fi

    unset _DOTFILES_PROXY_BUILTIN_PORT _DOTFILES_PROXY_CONF_DIR _DOTFILES_PROXY_CONF_FILE
    unset _DOTFILES_PROXY_DEFAULT_PORT _DOTFILES_PROXY_PORT
    unset -f proxy unproxy _dotfiles_sync_proxy_env \
        _dotfiles_proxy_valid_port _dotfiles_proxy_read_disk_port \
        _dotfiles_proxy_write_disk_port _dotfiles_proxy_init_session_port \
        _dotfiles_proxy_enable_port _dotfiles_proxy_strip_block \
        _dotfiles_proxy_remove
}

# 清除旧 alias，避免函数定义与原有 proxy/unproxy 别名冲突。
unalias proxy unproxy 2>/dev/null || :

unproxy() {
    unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
    _dotfiles_sync_proxy_env
    if [[ -n ${TMUX:-} ]]; then
        command tmux refresh-client -S 2>/dev/null || :
    fi
    printf 'Proxy OFF\n'
}

proxy() {
    if (( $# == 0 )); then
        _dotfiles_proxy_enable_port "${_DOTFILES_PROXY_DEFAULT_PORT:-$_DOTFILES_PROXY_BUILTIN_PORT}"
        return 0
    fi

    case "$1" in
        off)
            if (( $# != 1 )); then
                printf 'Usage: proxy off\n' >&2
                return 2
            fi
            unproxy
            ;;
        default)
            if (( $# == 1 )); then
                local disk_port
                if disk_port=$(_dotfiles_proxy_read_disk_port); then
                    printf 'Global default port (disk): %s\n' "$disk_port"
                else
                    printf 'Global default port (disk): %s (built-in default)\n' "$_DOTFILES_PROXY_BUILTIN_PORT"
                fi
                printf 'Current shell default port: %s\n' "${_DOTFILES_PROXY_DEFAULT_PORT:-$_DOTFILES_PROXY_BUILTIN_PORT}"
                return 0
            elif (( $# == 2 )) && [[ $2 == --reset ]]; then
                rm -f -- "$_DOTFILES_PROXY_CONF_FILE"
                printf 'Reset global default port to built-in %s (applies to new Bash shells).\n' "$_DOTFILES_PROXY_BUILTIN_PORT"
                return 0
            elif (( $# == 2 )); then
                if ! _dotfiles_proxy_valid_port "$2"; then
                    printf 'Invalid port: %s (expected 1-65535)\n' "$2" >&2
                    return 1
                fi
                _dotfiles_proxy_write_disk_port "$2"
                printf 'Saved global default port: %s (applies to new Bash shells).\n' "$2"
                return 0
            else
                printf 'Usage: proxy default [<port> | --reset]\n' >&2
                return 2
            fi
            ;;
        remove)
            if (( $# != 1 )); then
                printf 'Usage: proxy remove\n' >&2
                return 2
            fi
            _dotfiles_proxy_remove
            ;;
        -h|--help|help)
            cat <<'USAGE'
Usage:
  proxy                   Enable proxy with this shell's startup default port
  proxy <port>            Temporarily switch proxy and tmux pane port check
  proxy default           Show global (disk) and current shell default ports
  proxy default <port>    Save new global default port for future Bash shells
  proxy default --reset   Clear saved default port (new shells use 7890)
  proxy off | unproxy     Disable proxy in current Bash (keeps last port check)
  proxy remove            Uninstall proxy component and remove tmux proxy status
USAGE
            ;;
        *)
            if (( $# == 1 )) && _dotfiles_proxy_valid_port "$1"; then
                _dotfiles_proxy_enable_port "$1"
                return 0
            fi
            printf 'Invalid proxy argument: %s\nRun "proxy --help" for usage.\n' "$*" >&2
            return 2
            ;;
    esac
}

_dotfiles_proxy_init_session_port

# 保留原有 PROMPT_COMMAND（包括数组形式），并避免重复加载时重复添加。
# 放在末尾，使其他提示符钩子对代理环境的修改也能被检测到。
if [[ ${PROMPT_COMMAND[*]-} != *'_dotfiles_sync_proxy_env'* ]]; then
    PROMPT_COMMAND=("${PROMPT_COMMAND[@]}" '_dotfiles_sync_proxy_env')
fi
_dotfiles_sync_proxy_env
__DOTFILES_EMBED_PROXY_BASHRC__
}

write_proxy_status_sh() {
    cat <<'__DOTFILES_EMBED_PROXY_STATUS_SH__'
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
__DOTFILES_EMBED_PROXY_STATUS_SH__
}

valid_port() {
    local port=${1:-}
    [[ $port =~ ^[1-9][0-9]{0,4}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 ))
}

read_saved_port() {
    local conf="$HOME/.config/dotfiles/proxy.conf"
    local line
    [[ -f $conf ]] || return 1
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        line=${line#PORT=}
        if valid_port "$line"; then
            printf '%s\n' "$line"
            return 0
        fi
    done < "$conf"
    return 1
}

# Validate marker structure in a config file before making any changes.
# Outputs space-separated flags: has_tmux has_proxy has_legacy
inspect_markers() {
    local file=$1
    local check_legacy_lines=$2
    if [[ ! -f $file ]]; then
        printf '0 0 0\n'
        return 0
    fi
    awk -v check_legacy_lines="$check_legacy_lines" '
        BEGIN {
            inside = ""
            seen_tmux = 0
            seen_proxy = 0
            seen_legacy = 0
            legacy_line = 0
        }
        $0 == "# >>> forlwow/dotfiles:tmux >>>" {
            if (inside != "" || seen_tmux++) exit 1
            inside = "tmux"
            next
        }
        $0 == "# <<< forlwow/dotfiles:tmux <<<" {
            if (inside != "tmux") exit 1
            inside = ""
            next
        }
        $0 == "# >>> forlwow/dotfiles:proxy >>>" {
            if (inside != "" || seen_proxy++) exit 1
            inside = "proxy"
            next
        }
        $0 == "# <<< forlwow/dotfiles:proxy <<<" {
            if (inside != "proxy") exit 1
            inside = ""
            next
        }
        $0 == "# >>> forlwow/dotfiles >>>" {
            if (inside != "" || seen_legacy++) exit 1
            inside = "legacy"
            next
        }
        $0 == "# <<< forlwow/dotfiles <<<" {
            if (inside != "legacy") exit 1
            inside = ""
            next
        }
        inside == "" && check_legacy_lines == 1 && ( \
            $0 == "source \"$HOME/.bashrc.extra\"" || \
            $0 == "source ~/.bashrc.extra" || \
            $0 == "source \"$HOME/dotfiles/bashrc.extra\"" || \
            $0 == "[[ -f \"$HOME/.bashrc.extra\" ]] && source \"$HOME/.bashrc.extra\"" \
        ) {
            legacy_line = 1
        }
        END {
            if (inside != "") exit 1
            printf "%d %d %d\n", (seen_tmux > 0), (seen_proxy > 0), ((seen_legacy > 0) || legacy_line)
        }
    ' "$file"
}

is_legacy_tmux_conf() {
    local file=$1
    [[ -f $file ]] || return 1
    grep -Fq '❐ #S' "$file" && grep -Fq '@proxy_env' "$file"
}

# In-place block updater for .bashrc and .tmux.conf.
update_managed_file() {
    local input=$1
    local output=$2
    local update_tmux=$3
    local update_proxy=$4
    local already_tmux=$5
    local already_proxy=$6
    local migrate_legacy=$7
    local tmux_block_file=$8
    local proxy_block_file=$9

    if [[ ! -f $input ]]; then
        : > "$output"
        if (( update_tmux )); then
            cat "$tmux_block_file" >> "$output"
        fi
        if (( update_proxy )); then
            cat "$proxy_block_file" >> "$output"
        fi
        return 0
    fi

    awk \
        -v update_tmux="$update_tmux" \
        -v update_proxy="$update_proxy" \
        -v already_tmux="$already_tmux" \
        -v already_proxy="$already_proxy" \
        -v migrate_legacy="$migrate_legacy" \
        -v tmux_block_file="$tmux_block_file" \
        -v proxy_block_file="$proxy_block_file" '
        function emit_file(path,    line) {
            while ((getline line < path) > 0) {
                print line
            }
            close(path)
        }
        function emit_migrated() {
            if (update_tmux && !already_tmux && !emitted_tmux) {
                emit_file(tmux_block_file)
                emitted_tmux = 1
            }
            if (update_proxy && !already_proxy && !emitted_proxy) {
                emit_file(proxy_block_file)
                emitted_proxy = 1
            }
        }
        BEGIN {
            inside = ""
            seen_tmux = 0
            seen_proxy = 0
            seen_legacy = 0
            emitted_tmux = 0
            emitted_proxy = 0
        }
        $0 == "# >>> forlwow/dotfiles:tmux >>>" {
            if (inside != "" || seen_tmux++) exit 1
            if (update_tmux) {
                emit_file(tmux_block_file)
                emitted_tmux = 1
                inside = "tmux_replace"
            } else {
                print
                inside = "tmux_keep"
            }
            next
        }
        $0 == "# <<< forlwow/dotfiles:tmux <<<" {
            if (inside != "tmux_replace" && inside != "tmux_keep") exit 1
            if (inside == "tmux_keep") print
            inside = ""
            next
        }
        $0 == "# >>> forlwow/dotfiles:proxy >>>" {
            if (inside != "" || seen_proxy++) exit 1
            if (update_proxy) {
                emit_file(proxy_block_file)
                emitted_proxy = 1
                inside = "proxy_replace"
            } else {
                print
                inside = "proxy_keep"
            }
            next
        }
        $0 == "# <<< forlwow/dotfiles:proxy <<<" {
            if (inside != "proxy_replace" && inside != "proxy_keep") exit 1
            if (inside == "proxy_keep") print
            inside = ""
            next
        }
        $0 == "# >>> forlwow/dotfiles >>>" {
            if (inside != "" || seen_legacy++) exit 1
            if (migrate_legacy) {
                emit_migrated()
                inside = "legacy_replace"
            } else {
                print
                inside = "legacy_keep"
            }
            next
        }
        $0 == "# <<< forlwow/dotfiles <<<" {
            if (inside != "legacy_replace" && inside != "legacy_keep") exit 1
            if (inside == "legacy_keep") print
            inside = ""
            next
        }
        inside == "tmux_replace" || inside == "proxy_replace" || inside == "legacy_replace" {
            next
        }
        inside == "" && migrate_legacy == 1 && ( \
            $0 == "source \"$HOME/.bashrc.extra\"" || \
            $0 == "source ~/.bashrc.extra" || \
            $0 == "source \"$HOME/dotfiles/bashrc.extra\"" || \
            $0 == "[[ -f \"$HOME/.bashrc.extra\" ]] && source \"$HOME/.bashrc.extra\"" \
        ) {
            emit_migrated()
            next
        }
        { print }
        END {
            if (inside != "") exit 1
            if (update_tmux && !emitted_tmux) {
                emit_file(tmux_block_file)
            }
            if (update_proxy && !emitted_proxy) {
                emit_file(proxy_block_file)
            }
        }
    ' "$input" > "$output"
}

run_interactive_menu() {
    local -a names=("tmux" "proxy")
    local -a descs=(
        "tmux 基础配置及 tma / tmm 等快捷命令"
        "Bash 代理命令与端口切换（装有 tmux 时同步状态栏）"
    )
    local -a checked=("$1" "$2")
    local tty_fd=$3
    local cursor=2
    local key rest i mark prefix

    cleanup_tty() {
        printf '\033[?25h'
    }
    trap cleanup_tty EXIT INT TERM

    printf '\033[?25l'
    printf '选择要安装或更新的组件（↑/↓ 移动，空格/回车勾选，选“确认”后回车继续，q 取消）：\n'

    draw_menu() {
        for i in 0 1; do
            if (( checked[i] )); then
                mark='x'
            else
                mark=' '
            fi
            if (( i == cursor )); then
                prefix='>'
            else
                prefix=' '
            fi
            printf '\r\033[K %s [%s] %-6s - %s\n' "$prefix" "$mark" "${names[i]}" "${descs[i]}"
        done
        if (( cursor == 2 )); then
            printf '\r\033[K > [ 确认并继续 ]\n'
        else
            printf '\r\033[K   [ 确认并继续 ]\n'
        fi
    }

    draw_menu

    while true; do
        IFS= read -rsn1 -u "$tty_fd" key || {
            cleanup_tty
            trap - EXIT INT TERM
            printf '\nCanceled.\n'
            exit 130
        }
        if [[ $key == $'\x1b' ]]; then
            IFS= read -rsn2 -t 0.1 -u "$tty_fd" rest || rest=""
            case "$rest" in
                '[A'|'OA') cursor=$(( (cursor + 2) % 3 )) ;;
                '[B'|'OB') cursor=$(( (cursor + 1) % 3 )) ;;
                *) continue ;;
            esac
        elif [[ $key == 'k' || $key == 'K' ]]; then
            cursor=$(( (cursor + 2) % 3 ))
        elif [[ $key == 'j' || $key == 'J' ]]; then
            cursor=$(( (cursor + 1) % 3 ))
        elif [[ $key == ' ' ]]; then
            if (( cursor < 2 )); then
                checked[cursor]=$(( 1 - checked[cursor] ))
            else
                continue
            fi
        elif [[ -z $key ]]; then
            if (( cursor < 2 )); then
                checked[cursor]=$(( 1 - checked[cursor] ))
            else
                break
            fi
        elif [[ $key == 'q' || $key == 'Q' ]]; then
            cleanup_tty
            trap - EXIT INT TERM
            printf '\nCanceled.\n'
            exit 0
        else
            continue
        fi
        printf '\033[3A'
        draw_menu
    done

    cleanup_tty
    trap - EXIT INT TERM

    sel_tmux=${checked[0]}
    sel_proxy=${checked[1]}
}

prompt_proxy_port() {
    local default_port=$1
    local tty_fd=$2
    local input
    while true; do
        printf '请输入代理默认端口 [%s]: ' "$default_port"
        if ! IFS= read -r -u "$tty_fd" input; then
            printf '\nCanceled.\n'
            exit 130
        fi
        input=${input%$'\r'}
        if [[ -z $input ]]; then
            proxy_port=$default_port
            return 0
        fi
        if valid_port "$input"; then
            proxy_port=$input
            return 0
        fi
        printf '无效端口: %s（请输入 1-65535 之间的整数）\n' "$input" >&2
    done
}

# Parse arguments
cli_mode=0
sel_tmux=0
sel_proxy=0
cli_port=""

while (( $# > 0 )); do
    case "$1" in
        --tmux)
            cli_mode=1
            sel_tmux=1
            shift
            ;;
        --proxy)
            cli_mode=1
            sel_proxy=1
            shift
            ;;
        --port)
            if (( $# < 2 )); then
                printf 'Missing value for --port\n' >&2
                exit 2
            fi
            cli_mode=1
            cli_port=$2
            shift 2
            ;;
        --port=*)
            cli_mode=1
            cli_port=${1#--port=}
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            printf 'Unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ -n $cli_port ]]; then
    if (( ! sel_proxy )); then
        printf '--port requires --proxy\n' >&2
        exit 2
    fi
    if ! valid_port "$cli_port"; then
        printf 'Invalid port: %s (expected 1-65535)\n' "$cli_port" >&2
        exit 2
    fi
fi

[[ -n ${HOME:-} && -d $HOME ]] || { printf 'HOME must be an existing directory.\n' >&2; exit 1; }

conf_dir="$HOME/.config/dotfiles"
for target in \
    "$HOME/.tmux.conf" \
    "$HOME/.bashrc" \
    "$conf_dir/tmux.sh" \
    "$conf_dir/proxy.sh" \
    "$conf_dir/tmux-proxy-status.sh" \
    "$conf_dir/proxy.conf"; do
    [[ ! -d "$target" ]] || { printf 'Target is a directory: %s\n' "$target" >&2; exit 1; }
done
if [[ -L "$HOME/.bashrc" && ! -f "$HOME/.bashrc" ]]; then
    printf 'Cannot update a broken .bashrc symlink.\n' >&2
    exit 1
fi
if [[ -L "$HOME/.tmux.conf" && ! -f "$HOME/.tmux.conf" ]]; then
    printf 'Cannot update a broken .tmux.conf symlink.\n' >&2
    exit 1
fi

# Validate existing markers upfront before any prompt or modification.
if ! read -r bashrc_has_tmux bashrc_has_proxy bashrc_has_legacy < <(inspect_markers "$HOME/.bashrc" 1); then
    printf 'Invalid dotfiles marker block in %s; no files changed.\n' "$HOME/.bashrc" >&2
    exit 1
fi
if ! read -r tmux_has_tmux tmux_has_proxy tmux_has_legacy_marker < <(inspect_markers "$HOME/.tmux.conf" 0); then
    printf 'Invalid dotfiles marker block in %s; no files changed.\n' "$HOME/.tmux.conf" >&2
    exit 1
fi

tmux_has_legacy=0
if (( ! tmux_has_tmux && ! tmux_has_proxy )) && is_legacy_tmux_conf "$HOME/.tmux.conf"; then
    tmux_has_legacy=1
fi

installed_tmux=0
installed_proxy=0
(( bashrc_has_tmux || tmux_has_tmux )) && installed_tmux=1
(( bashrc_has_proxy || tmux_has_proxy )) && installed_proxy=1

saved_port=""
if saved_port=$(read_saved_port); then
    :
else
    saved_port=""
fi

proxy_port=""
if (( ! cli_mode )); then
    tty_fd=""
    if [[ -t 0 && -t 1 ]]; then
        tty_fd=0
    elif [[ -t 1 ]] && { exec 3</dev/tty; } 2>/dev/null; then
        tty_fd=3
    else
        printf 'Non-interactive terminal: specify --tmux and/or --proxy (run with --help for usage).\n' >&2
        exit 2
    fi

    if (( installed_tmux || installed_proxy )); then
        default_tmux=$installed_tmux
        default_proxy=$installed_proxy
    else
        default_tmux=1
        default_proxy=1
    fi
    run_interactive_menu "$default_tmux" "$default_proxy" "$tty_fd"
    if (( ! sel_tmux && ! sel_proxy )); then
        [[ $tty_fd == 3 ]] && exec 3<&-
        printf 'No components selected; nothing to do.\n'
        exit 0
    fi
    if (( sel_proxy )); then
        prompt_proxy_port "${saved_port:-$BUILTIN_DEFAULT_PORT}" "$tty_fd"
    fi
    [[ $tty_fd == 3 ]] && exec 3<&-
else
    if (( ! sel_tmux && ! sel_proxy )); then
        printf 'Specify at least one component (--tmux and/or --proxy).\n' >&2
        exit 2
    fi
    if (( sel_proxy )); then
        if [[ -n $cli_port ]]; then
            proxy_port=$cli_port
        else
            proxy_port=${saved_port:-$BUILTIN_DEFAULT_PORT}
        fi
    fi
fi

# Determine effective installed components after this run.
final_tmux=0
final_proxy=0
(( sel_tmux || installed_tmux )) && final_tmux=1
(( sel_proxy || installed_proxy )) && final_proxy=1

# Stage all target files before changing anything in $HOME.
stage_dir=$(mktemp -d)
trap 'rm -rf -- "$stage_dir"' EXIT

cat > "$stage_dir/bashrc.tmux.block" <<'EOF'
# >>> forlwow/dotfiles:tmux >>>
[[ -f "$HOME/.config/dotfiles/tmux.sh" ]] && source "$HOME/.config/dotfiles/tmux.sh"
# <<< forlwow/dotfiles:tmux <<<
EOF

cat > "$stage_dir/bashrc.proxy.block" <<'EOF'
# >>> forlwow/dotfiles:proxy >>>
[[ -f "$HOME/.config/dotfiles/proxy.sh" ]] && source "$HOME/.config/dotfiles/proxy.sh"
# <<< forlwow/dotfiles:proxy <<<
EOF

{
    printf '# >>> forlwow/dotfiles:tmux >>>\n'
    write_tmux_conf
    printf '# <<< forlwow/dotfiles:tmux <<<\n'
} > "$stage_dir/tmux.tmux.block"

{
    printf '# >>> forlwow/dotfiles:proxy >>>\n'
    write_proxy_tmux_conf
    printf '# <<< forlwow/dotfiles:proxy <<<\n'
} > "$stage_dir/tmux.proxy.block"

# Prepare staged files list: parallel arrays of (stage_path, dest_path, backup_name, mode)
declare -a stage_files=()
declare -a dest_files=()
declare -a backup_names=()
declare -a file_modes=()

add_staged_file() {
    stage_files+=("$1")
    dest_files+=("$2")
    backup_names+=("$3")
    file_modes+=("$4")
}

if (( sel_tmux )); then
    write_tmux_bashrc > "$stage_dir/tmux.sh"
    bash -n "$stage_dir/tmux.sh"
    add_staged_file "$stage_dir/tmux.sh" "$conf_dir/tmux.sh" "tmux.sh" "644"
fi

if (( sel_proxy )); then
    write_proxy_bashrc > "$stage_dir/proxy.sh"
    bash -n "$stage_dir/proxy.sh"
    add_staged_file "$stage_dir/proxy.sh" "$conf_dir/proxy.sh" "proxy.sh" "644"

    printf 'PORT=%s\n' "$proxy_port" > "$stage_dir/proxy.conf"
    add_staged_file "$stage_dir/proxy.conf" "$conf_dir/proxy.conf" "proxy.conf" "644"
fi

# Install tmux-proxy-status.sh whenever both tmux and proxy are active.
if (( final_tmux && final_proxy )); then
    write_proxy_status_sh > "$stage_dir/tmux-proxy-status.sh"
    bash -n "$stage_dir/tmux-proxy-status.sh"
    add_staged_file "$stage_dir/tmux-proxy-status.sh" "$conf_dir/tmux-proxy-status.sh" "tmux-proxy-status.sh" "755"
fi

# Stage ~/.bashrc
update_managed_file \
    "$HOME/.bashrc" \
    "$stage_dir/.bashrc" \
    "$sel_tmux" \
    "$sel_proxy" \
    "$bashrc_has_tmux" \
    "$bashrc_has_proxy" \
    1 \
    "$stage_dir/bashrc.tmux.block" \
    "$stage_dir/bashrc.proxy.block" || {
    printf 'Invalid dotfiles marker block in %s; no files changed.\n' "$HOME/.bashrc" >&2
    exit 1
}
bash -n "$stage_dir/.bashrc"
add_staged_file "$stage_dir/.bashrc" "$HOME/.bashrc" ".bashrc" "644"

# Stage ~/.tmux.conf only when tmux is installed (or selected).
update_tmux_conf_tmux=$sel_tmux
update_tmux_conf_proxy=0
if (( final_tmux && final_proxy )); then
    # Add or update proxy status bar in ~/.tmux.conf whenever both components are present.
    if (( sel_proxy || ! tmux_has_proxy || tmux_has_legacy )); then
        update_tmux_conf_proxy=1
    fi
fi

tmux_conf_touched=0
if (( update_tmux_conf_tmux || update_tmux_conf_proxy )); then
    if (( tmux_has_legacy )); then
        : > "$stage_dir/.tmux.conf"
        if (( update_tmux_conf_tmux )); then
            cat "$stage_dir/tmux.tmux.block" >> "$stage_dir/.tmux.conf"
        fi
        if (( update_tmux_conf_proxy )); then
            cat "$stage_dir/tmux.proxy.block" >> "$stage_dir/.tmux.conf"
        fi
    else
        update_managed_file \
            "$HOME/.tmux.conf" \
            "$stage_dir/.tmux.conf" \
            "$update_tmux_conf_tmux" \
            "$update_tmux_conf_proxy" \
            "$tmux_has_tmux" \
            "$tmux_has_proxy" \
            0 \
            "$stage_dir/tmux.tmux.block" \
            "$stage_dir/tmux.proxy.block" || {
            printf 'Invalid dotfiles marker block in %s; no files changed.\n' "$HOME/.tmux.conf" >&2
            exit 1
        }
    fi
    add_staged_file "$stage_dir/.tmux.conf" "$HOME/.tmux.conf" ".tmux.conf" "644"
fi

# Compute changed files.
declare -a changed_indices=()
for i in "${!stage_files[@]}"; do
    src=${stage_files[i]}
    dst=${dest_files[i]}
    if [[ ! -f $dst ]] || ! cmp -s -- "$src" "$dst"; then
        changed_indices+=("$i")
    elif [[ ${file_modes[i]} == "755" && ! -x $dst ]]; then
        changed_indices+=("$i")
    fi
done

if (( ${#changed_indices[@]} )); then
    mkdir -p -- "$conf_dir"

    # Keep only a single backup snapshot under ~/.config/dotfiles/backup/.
    tmp_backup=$(mktemp -d "$conf_dir/.backup-staging.XXXXXX")
    chmod 700 "$tmp_backup"
    backed_up=0
    for i in "${changed_indices[@]}"; do
        dst=${dest_files[i]}
        bname=${backup_names[i]}
        if [[ -f $dst ]]; then
            cp -pL -- "$dst" "$tmp_backup/$bname"
            backed_up=1
        elif [[ -L $dst ]]; then
            cp -a -- "$dst" "$tmp_backup/$bname"
            backed_up=1
        fi
    done

    backup_dir="$conf_dir/backup"
    if (( backed_up )); then
        rm -rf -- "$backup_dir"
        mv -- "$tmp_backup" "$backup_dir"
    else
        rm -rf -- "$tmp_backup"
    fi

    for i in "${changed_indices[@]}"; do
        src=${stage_files[i]}
        dst=${dest_files[i]}
        mode=${file_modes[i]}
        real_dst=$dst
        if [[ ($dst == "$HOME/.bashrc" || $dst == "$HOME/.tmux.conf") && -L $dst ]]; then
            real_dst=$(readlink -f -- "$dst")
        fi
        mkdir -p -- "$(dirname -- "$real_dst")"
        pending=$(mktemp "$(dirname -- "$real_dst")/.dotfiles-write.XXXXXX")
        cp -- "$src" "$pending"
        if [[ $mode == "755" ]]; then
            chmod 755 "$pending"
        elif [[ -f $real_dst ]]; then
            chmod --reference="$real_dst" "$pending"
        else
            chmod "$mode" "$pending"
        fi
        mv -fT -- "$pending" "$real_dst"
        printf 'Installed: %s\n' "$dst"
        if [[ $dst == "$HOME/.tmux.conf" ]]; then
            tmux_conf_touched=1
        fi
    done

    if (( backed_up )); then
        printf 'Backup: %s\n' "$backup_dir"
    fi
else
    printf 'Configuration is already up to date.\n'
fi

if (( bashrc_has_legacy )); then
    if (( sel_tmux && ! sel_proxy )); then
        printf 'Migrated legacy .bashrc block to tmux only; legacy proxy config is no longer loaded.\n'
    elif (( sel_proxy && ! sel_tmux )); then
        printf 'Migrated legacy .bashrc block to proxy only; legacy tmux aliases are no longer loaded.\n'
    fi
fi

if (( final_tmux )); then
    if command -v tmux >/dev/null 2>&1; then
        if tmux has-session 2>/dev/null && (( tmux_conf_touched || sel_tmux || sel_proxy )); then
            if tmux source-file "$HOME/.tmux.conf"; then
                printf 'Reloaded the running tmux server.\n'
            else
                printf 'Files installed, but tmux reload failed. Check the error above.\n' >&2
                exit 1
            fi
        fi
    elif (( sel_tmux )); then
        printf 'tmux is not installed. On Debian/Ubuntu: sudo apt-get install tmux\n'
    fi
fi

printf '\nDone. Run in each existing Bash pane:\n  source ~/.bashrc\n'
