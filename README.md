# tmux 与 Bash 配置

文件：
- `tmux.conf`：安装为 `~/.tmux.conf`。
- `bashrc.extra`：安装为 `~/.bashrc.extra`，由原有 `.bashrc` 加载。

## 安装

在解压后的 dotfiles 目录执行，先备份现有文件：

```bash
backup_tag=$(date +%Y%m%d-%H%M%S)
if [ -e "$HOME/.tmux.conf" ]; then
    cp -p "$HOME/.tmux.conf" "$HOME/.tmux.conf.bak.$backup_tag"
fi
if [ -e "$HOME/.bashrc.extra" ]; then
    cp -p "$HOME/.bashrc.extra" "$HOME/.bashrc.extra.bak.$backup_tag"
fi
cp tmux.conf "$HOME/.tmux.conf"
cp bashrc.extra "$HOME/.bashrc.extra"
```

在 `~/.bashrc` 末尾添加一次：

```bash
[[ -f "$HOME/.bashrc.extra" ]] && source "$HOME/.bashrc.extra"
```

删除原有的 `proxy`、`unproxy` alias 及写入 `.proxy_state` 的配置。
新片段放在其他提示符初始化配置之后。加载并重载 tmux：

```bash
source ~/.bashrc
# 已有 tmux 会话时运行：
tmux source-file ~/.tmux.conf
```

已打开的每一个 Bash pane 都需要执行一次 `source ~/.bashrc`。
新开的交互 Bash 自动加载；登录 Bash 则需要登录初始化文件加载 `.bashrc`。
历史遗留的 `~/.proxy_state` 不再读取，可自行删除。

## 代理

默认假设本机 `127.0.0.1:7890` 是 HTTP/SOCKS 混合端口。
远程服务器上的 `127.0.0.1` 指远程服务器本身；如使用电脑上的代理，需先建立对应转发。
执行 `proxy` 启用当前 shell 代理，执行 `unproxy` 清除当前 shell 的六个代理变量。
不会影响其他 pane 已运行的 Bash 或程序，也不自动为所有新窗口开启代理。
不修改既有的 `no_proxy` / `NO_PROXY` 绕过规则。

若地址不同，在 `.bashrc` 加载片段之前设置：

```bash
DOTFILES_HTTP_PROXY="http://127.0.0.1:7890"
DOTFILES_SOCKS_PROXY="socks5h://127.0.0.1:7891"
```

`PORT` 当前只检测 7890 的 TCP 监听，不验证代理协议、目标可达性或 SOCKS 独立端口。
如更改 HTTP 端口，还需修改 `tmux.conf` 的端口检测表达式及显示文字。

## ENV 的含义与边界

- `ON`：当前 pane 最近一次 Bash 同步时，六个代理变量中至少一个已导出且非空。
- `OFF`：没有这样的代理变量。
- `?`：尚未同步。
- `proxy` / `unproxy` 立即同步；手工 `export` / `unset` 后在下一次显示提示符时同步。
- 只设置 `no_proxy` 不算开启代理；`ON` 不保证地址正确或程序支持代理变量。
- 每个 pane 独立保存状态，切换 pane 后显示对应状态。
- 不是对任意前台进程环境的实时扫描。在前台程序、SSH 到另一台机器、未加载配置的 shell 或退出嵌套 shell 后，可能暂时保留最近同步值；回到已加载配置的 Bash 提示符后重新检测。
- 单条命令的临时赋值（例如 `https_proxy=... curl ...`）不会改变父 Bash 的环境。

## 路径与兼容性

家目录缩写为 `~`。超过 32 个字符时显示 `.../` + 最后 32 个字符，最多 36 个字符。
按字符截断，可能从目录名中间开始，不保证目录边界；不截断时不显示 `.../`。
家目录替换使用正则，适用于常规 Linux 家目录，如 `/home/lwow`、`/root`；包含正则特殊字符的家目录需要进一步转义。

目标环境为现代 Linux + Bash + tmux（建议 tmux 3.2 或更新版本）。
`ss` 来自 iproute2；缺少时显示 `PORT:N/A`。图标显示取决于本地终端字体。
保留 `history-limit 10000`、`escape-time 100`、`screen-256color` 和原有配色。

## 验证说明

已通过 Bash 语法检查及使用 tmux 命令替身的行为检查，包括导出属性、大小写变量、
proxy/unproxy、pane 目标、退出码保留和重复加载提示符钩子。
当前生成环境禁止创建 tmux 通信套接字，尚未完成真实 tmux 会话加载与显示验证。
