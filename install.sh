#!/usr/bin/env bash
# Install the configuration for the current user; no sudo required.
set -euo pipefail

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    printf 'Usage: bash install.sh\nInstall tmux/Bash configuration, backing up files before changes.\n'
    exit 0
fi
if (( $# )); then
    printf 'Unknown argument: %s\n' "$1" >&2
    exit 2
fi

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ -n ${HOME:-} && -d $HOME ]] || { printf 'HOME must be an existing directory.\n' >&2; exit 1; }
for source_file in tmux.conf bashrc.extra; do
    [[ -f "$repo_dir/$source_file" ]] || { printf 'Missing source file: %s\n' "$source_file" >&2; exit 1; }
done
for target in .tmux.conf .bashrc.extra .bashrc; do
    [[ ! -d "$HOME/$target" ]] || { printf 'Target is a directory: %s\n' "$HOME/$target" >&2; exit 1; }
done
if [[ -L "$HOME/.bashrc" && ! -f "$HOME/.bashrc" ]]; then
    printf 'Cannot update a broken .bashrc symlink.\n' >&2
    exit 1
fi

# Parse and prepare everything before changing user files.
stage_dir=$(mktemp -d)
trap 'rm -rf -- "$stage_dir"' EXIT
cp -- "$repo_dir/tmux.conf" "$stage_dir/.tmux.conf"
cp -- "$repo_dir/bashrc.extra" "$stage_dir/.bashrc.extra"
if [[ -f "$HOME/.bashrc" ]]; then
    awk '
        $0 == "# >>> forlwow/dotfiles >>>" {
            if (inside || seen++) exit 1
            inside = 1
            next
        }
        $0 == "# <<< forlwow/dotfiles <<<" {
            if (!inside) exit 1
            inside = 0
            next
        }
        inside { next }
        $0 == "source \"$HOME/.bashrc.extra\"" { next }
        $0 == "source ~/.bashrc.extra" { next }
        $0 == "source \"$HOME/dotfiles/bashrc.extra\"" { next }
        $0 == "[[ -f \"$HOME/.bashrc.extra\" ]] && source \"$HOME/.bashrc.extra\"" { next }
        { print }
        END { if (inside) exit 1 }
    ' "$HOME/.bashrc" > "$stage_dir/.bashrc" || {
        printf 'Invalid dotfiles marker block in .bashrc; no files changed.\n' >&2
        exit 1
    }
else
    : > "$stage_dir/.bashrc"
fi
cat >> "$stage_dir/.bashrc" <<'BASHRC'
# >>> forlwow/dotfiles >>>
[[ -f "$HOME/.bashrc.extra" ]] && source "$HOME/.bashrc.extra"
# <<< forlwow/dotfiles <<<
BASHRC
bash -n "$stage_dir/.bashrc.extra"
bash -n "$stage_dir/.bashrc"

changed=()
for target in .tmux.conf .bashrc.extra .bashrc; do
    if ! cmp -s -- "$stage_dir/$target" "$HOME/$target"; then
        changed+=("$target")
    fi
done

if (( ${#changed[@]} )); then
    backup_root="$HOME/.local/state/dotfiles/backups"
    mkdir -p -- "$backup_root"
    backup_dir=$(mktemp -d "$backup_root/$(date +%Y%m%d-%H%M%S).XXXXXX")
    chmod 700 "$backup_dir"
    # Save dereferenced contents so backups of old symlinks remain independent.
    for target in "${changed[@]}"; do
        if [[ -f "$HOME/$target" ]]; then
            cp -pL -- "$HOME/$target" "$backup_dir/$target"
        elif [[ -L "$HOME/$target" ]]; then
            cp -a -- "$HOME/$target" "$backup_dir/$target"
        fi
    done

    for target in "${changed[@]}"; do
        destination="$HOME/$target"
        # Keep an existing .bashrc symlink and update its referenced file.
        if [[ $target == .bashrc && -L $destination ]]; then
            destination=$(readlink -f -- "$destination")
        fi
        pending=$(mktemp "$(dirname -- "$destination")/.dotfiles-write.XXXXXX")
        cp -- "$stage_dir/$target" "$pending"
        if [[ -f $destination ]]; then
            chmod --reference="$destination" "$pending"
        else
            chmod 644 "$pending"
        fi
        mv -fT -- "$pending" "$destination"
        printf 'Installed: %s\n' "$HOME/$target"
    done
    printf 'Backups: %s\n' "$backup_dir"
else
    printf 'Configuration is already up to date.\n'
fi

if command -v tmux >/dev/null 2>&1; then
    if tmux has-session 2>/dev/null; then
        if tmux source-file "$HOME/.tmux.conf"; then
            printf 'Reloaded the running tmux server.\n'
        else
            printf 'Files installed, but tmux reload failed. Check the error above.\n' >&2
            exit 1
        fi
    fi
else
    printf 'tmux is not installed. On Debian/Ubuntu: sudo apt-get install tmux\n'
fi
printf '\nDone. Run in each existing Bash pane:\n  source ~/.bashrc\n'
