# tmux Bash 快捷命令
[[ $- == *i* ]] || return 0

alias tm='tmux'
alias tma='tmux attach -t'
alias tmn='tmux new -s'
alias tml='tmux ls'
alias tmk='tmux kill-session -t'
alias tmr='tmux source-file ~/.tmux.conf && echo "tmux config reloaded!"'
alias tmm='tmux new-session -A -s main'
