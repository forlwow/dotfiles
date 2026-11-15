# tmux 与 Bash 配置

## 一键安装

在已经克隆的仓库目录运行：

```bash
bash install.sh && source ~/.bashrc
```

安装脚本会自动：

- 备份即将更改的 `~/.tmux.conf`、`~/.bashrc.extra`、`~/.bashrc`。
- 安装完整 tmux 配置和 Bash 配置片段。
- 在原有 `.bashrc` 末尾添加加载入口，保留其余内容。
- 识别旧版说明中的常见加载入口，替换为统一入口。
- 在有 tmux 会话运行时重载配置，不关闭会话。

可以重复执行，不会重复添加加载入口；没有变化时不会重复备份。
配置采用复制安装，安装后可移动或删除下载目录。
不使用 sudo，不自动安装系统软件；需要 Linux、Bash 和常见 GNU 命令。
若未安装 tmux，脚本仍会安装配置，并提示安装 tmux。Debian/Ubuntu 可执行：

```bash
sudo apt-get install tmux
```

`source ~/.bashrc` 用来让当前 Bash 立即获得新函数和别名。
脚本作为子进程无法修改父 Bash 的环境，因此已打开的其他 pane 也各执行一次该命令。
新开的交互 Bash 自动加载；登录 Bash 需由登录初始化文件加载 `.bashrc`。

## 在新服务器上安装

```bash
git clone https://github.com/forlwow/dotfiles.git "$HOME/dotfiles"
bash "$HOME/dotfiles/install.sh" && source ~/.bashrc
```

当前仓库为私有仓库，需要先在服务器配置 GitHub HTTPS 凭据或 SSH 认证。
若使用 SSH，可将克隆地址改为 `git@github.com:forlwow/dotfiles.git`。
无需修改仓库可见性；私有仓库不能直接匿名下载 raw 安装脚本。

## 更新

在仓库目录执行：

```bash
git pull --ff-only
bash install.sh && source ~/.bashrc
```

因为是复制安装，更新后需要重新运行安装脚本。
服务器特有的初始化和代理地址放在 `.bashrc` 中加载入口之前，不要改安装副本。

## 备份与恢复

每次安装产生的备份位于 `~/.local/state/dotfiles/backups/时间戳.随机后缀/`。
恢复时先在该目录选择对应版本，确认文件后复制回家目录。
备份只包含安装前存在且本次需要更改的文件。
保留原 `.bashrc` 的软链接；安装脚本更新其指向文件，并备份原内容。
tmux 配置和额外片段若原为软链接，更新时会安装为普通文件。
原来的 `proxy`/`unproxy` 别名在加载新片段时会被函数替换，不必手工删除。
不再读取 `~/.proxy_state`，脚本也不会删除它。

## 日常命令

| 命令 | 作用 |
| --- | --- |
| `tmm` | 连接 main 会话，不存在则创建 |
| `tmn work` | 创建 work 会话 |
| `tma work` | 连接 work 会话 |
| `tml` | 列出会话 |
| `tmk work` | 关闭 work 会话及其中的程序 |
| `tmr` | 重载 tmux 配置 |
| `proxy` | 启用当前 Bash 的 HTTP/SOCKS 代理 |
| `unproxy` | 清除当前 Bash 的代理变量 |

tmux 前缀是 `Ctrl+a`；先按前缀，松开后按 `d` 离开会话并让程序继续运行。

## 代理

默认假设本机 `127.0.0.1:7890` 是 HTTP/SOCKS 混合端口。
远程服务器上的 `127.0.0.1` 指服务器本身；使用电脑代理时需先建立对应转发。
`proxy` 不影响其他 pane 已运行的 Bash 或程序，也不自动为所有新窗口开启代理。
不修改既有的 `no_proxy` / `NO_PROXY` 绕过规则。

若地址不同，在 `.bashrc` 的 dotfiles 加载块之前设置：

```bash
DOTFILES_HTTP_PROXY="http://127.0.0.1:7890"
DOTFILES_SOCKS_PROXY="socks5h://127.0.0.1:7891"
```

`PORT` 当前只检测 7890 的 TCP 监听，不验证代理协议、目标可达性或 SOCKS 独立端口。
更改检测端口时，需修改仓库 `tmux.conf` 中的端口表达式及文字，再重新安装。

## ENV 与路径

- `ENV:ON`：当前 pane 最近一次 Bash 同步时，六个代理变量中至少一个已导出且非空。
- `ENV:OFF`：没有这样的代理变量；只设置 `no_proxy` 不算开启。
- `ENV:?`：尚未同步。每个 pane 独立保存状态。
- `proxy` / `unproxy` 立即同步；手工 `export` / `unset` 后在下一次提示符同步。
- `ON` 不保证地址正确或程序支持代理；不是对任意前台进程环境的实时扫描。
- SSH 到其他机器、前台程序运行期间或未加载配置的 shell 中可能显示最近同步值。
- 单条命令的临时环境赋值不会改变父 Bash 的环境。

家目录缩写为 `~`；超过 32 个字符时显示 `.../` 加末尾 32 个字符，总计最多 36 个字符。
按字符截断，可能从目录名中间开始。家目录匹配适用于常规 Linux 路径；
包含正则特殊字符的家目录需额外转义。

目标环境为现代 Linux + Bash + tmux（建议 3.2 或更新版本）。
`ss` 来自 iproute2，缺少时显示 `PORT:N/A`；图标取决于本地终端字体。
保留 `history-limit 10000`、`escape-time 100`、`screen-256color` 和原有配色。
