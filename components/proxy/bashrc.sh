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
