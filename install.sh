#!/usr/bin/env bash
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
    local cursor=0
    local key rest i mark prefix

    cleanup_tty() {
        printf '\033[?25h'
    }
    trap cleanup_tty EXIT INT TERM

    printf '\033[?25l'
    printf '选择要安装或更新的组件（↑/↓ 移动，空格勾选，回车确认，q 取消）：\n'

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
    }

    draw_menu

    while true; do
        IFS= read -rsn1 key || {
            cleanup_tty
            trap - EXIT INT TERM
            printf '\nCanceled.\n'
            exit 130
        }
        if [[ $key == $'\x1b' ]]; then
            IFS= read -rsn2 -t 0.1 rest || rest=""
            case "$rest" in
                '[A'|'OA') cursor=$(( (cursor + 1) % 2 )) ;;
                '[B'|'OB') cursor=$(( (cursor + 1) % 2 )) ;;
                *) continue ;;
            esac
        elif [[ $key == 'k' || $key == 'K' || $key == 'j' || $key == 'J' ]]; then
            cursor=$(( (cursor + 1) % 2 ))
        elif [[ $key == ' ' ]]; then
            checked[cursor]=$(( 1 - checked[cursor] ))
        elif [[ -z $key ]]; then
            break
        elif [[ $key == 'q' || $key == 'Q' ]]; then
            cleanup_tty
            trap - EXIT INT TERM
            printf '\nCanceled.\n'
            exit 0
        else
            continue
        fi
        printf '\033[2A'
        draw_menu
    done

    cleanup_tty
    trap - EXIT INT TERM

    sel_tmux=${checked[0]}
    sel_proxy=${checked[1]}
}

prompt_proxy_port() {
    local default_port=$1
    local input
    while true; do
        printf '请输入代理默认端口 [%s]: ' "$default_port"
        if ! IFS= read -r input; then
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

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ -n ${HOME:-} && -d $HOME ]] || { printf 'HOME must be an existing directory.\n' >&2; exit 1; }

for source_file in \
    components/tmux/tmux.conf \
    components/tmux/bashrc.sh \
    components/proxy/tmux.conf \
    components/proxy/bashrc.sh \
    components/proxy/tmux-proxy-status.sh; do
    [[ -f "$repo_dir/$source_file" ]] || { printf 'Missing source file: %s\n' "$source_file" >&2; exit 1; }
done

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
    if [[ ! -t 0 || ! -t 1 ]]; then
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
    run_interactive_menu "$default_tmux" "$default_proxy"
    if (( ! sel_tmux && ! sel_proxy )); then
        printf 'No components selected; nothing to do.\n'
        exit 0
    fi
    if (( sel_proxy )); then
        prompt_proxy_port "${saved_port:-$BUILTIN_DEFAULT_PORT}"
    fi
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
    cat "$repo_dir/components/tmux/tmux.conf"
    printf '# <<< forlwow/dotfiles:tmux <<<\n'
} > "$stage_dir/tmux.tmux.block"

{
    printf '# >>> forlwow/dotfiles:proxy >>>\n'
    cat "$repo_dir/components/proxy/tmux.conf"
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
    cp -- "$repo_dir/components/tmux/bashrc.sh" "$stage_dir/tmux.sh"
    bash -n "$stage_dir/tmux.sh"
    add_staged_file "$stage_dir/tmux.sh" "$conf_dir/tmux.sh" "tmux.sh" "644"
fi

if (( sel_proxy )); then
    cp -- "$repo_dir/components/proxy/bashrc.sh" "$stage_dir/proxy.sh"
    bash -n "$stage_dir/proxy.sh"
    add_staged_file "$stage_dir/proxy.sh" "$conf_dir/proxy.sh" "proxy.sh" "644"

    printf 'PORT=%s\n' "$proxy_port" > "$stage_dir/proxy.conf"
    add_staged_file "$stage_dir/proxy.conf" "$conf_dir/proxy.conf" "proxy.conf" "644"
fi

# Install tmux-proxy-status.sh whenever both tmux and proxy are active.
if (( final_tmux && final_proxy )); then
    cp -- "$repo_dir/components/proxy/tmux-proxy-status.sh" "$stage_dir/tmux-proxy-status.sh"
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
