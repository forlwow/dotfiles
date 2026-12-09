# tmux 与 Bash 代理配置

仓库拆分为可独立安装的两个组件，并通过单文件 `install.sh` 一键安装（无需克隆仓库）：

- **`tmux`**：基础 tmux 配置及 `tma`、`tmm` 等 Bash 快捷命令。
- **`proxy`**：Bash 代理管理与端口切换，可独立使用；同时安装了 `tmux` 组件时，自动在 tmux 状态栏显示每个 pane 对应的代理端口与环境状态。

## 一键安装与更新

### 交互式安装（推荐）

直接运行单文件安装脚本（首次安装与后续更新使用同一条命令）：

```bash
curl -fsSL https://raw.githubusercontent.com/forlwow/dotfiles/main/install.sh | bash && source ~/.bashrc
```

也可以先下载或使用进程替换运行：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/forlwow/dotfiles/main/install.sh) && source ~/.bashrc
```

在交互终端中会打开组件选择菜单（`↑`/`↓` 移动，空格或回车勾选/取消勾选，默认光标在底部“确认并继续”，回车进入下一步，`q` 取消）：

- **首次安装**默认勾选 `tmux` 和 `proxy`；**更新时**根据现有配置区块预选，未勾选的组件本次跳过。
- 选中 `proxy` 后会提示输入默认端口：首次安装直接回车使用 **`7890`**，更新时直接回车保留 `~/.config/dotfiles/proxy.conf` 中已保存的值，也可输入 `17890` 或其他 `1–65535` 有效端口。

### 非交互安装（命令行参数）

适合自动化或无交互终端场景：

```bash
# 同时安装两个组件并设置默认端口
curl -fsSL https://raw.githubusercontent.com/forlwow/dotfiles/main/install.sh | bash -s -- --tmux --proxy --port 7890 && source ~/.bashrc

# 仅安装 tmux 组件
curl -fsSL https://raw.githubusercontent.com/forlwow/dotfiles/main/install.sh | bash -s -- --tmux && source ~/.bashrc

# 仅安装 proxy 组件并指定默认端口
curl -fsSL https://raw.githubusercontent.com/forlwow/dotfiles/main/install.sh | bash -s -- --proxy --port 17890 && source ~/.bashrc
```

安装脚本会自动：

- 校验 `~/.bashrc` 与 `~/.tmux.conf` 中的配置区块标记；若发现重复或未配对标记，立即报错且不修改任何文件。
- 将所有组件脚本、默认端口与备份统一存放在 `~/.config/dotfiles/` 下。
- 在 `~/.bashrc` 中用独立区块标记 `tmux` 与 `proxy` 加载入口，在 `~/.tmux.conf` 中用独立区块标记基础配置与代理状态栏。
- 自动识别并迁移旧版混合配置（`# >>> forlwow/dotfiles >>>`、`bashrc.extra` 与旧版 `tmux.conf`）。
- 重复安装时原位更新对应区块，保留区块外的用户自定义内容；无变化时不重复备份。
- 有 tmux 会话运行时自动重载配置，不关闭会话。

配置采用复制安装，不使用 `sudo`，不自动安装系统软件；需要 Linux、Bash 和常见 GNU 命令。若未安装 tmux，Debian/Ubuntu 可执行：

```bash
sudo apt-get install tmux
```

`source ~/.bashrc` 用于让当前 Bash 立即生效；已打开的其他 pane 也需各执行一次，新开的交互 Bash 会自动加载。

## 目录与备份

所有由本仓库管理的文件统一放在 `~/.config/dotfiles/`：

- `~/.config/dotfiles/tmux.sh`：tmux Bash 快捷命令
- `~/.config/dotfiles/proxy.sh`：proxy Bash 命令与 tmux 同步钩子
- `~/.config/dotfiles/tmux-proxy-status.sh`：tmux 状态栏端口检测脚本（两组件均安装时生成）
- `~/.config/dotfiles/proxy.conf`：全局默认端口配置
- `~/.config/dotfiles/backup/`：**仅保留最近一次变更前的单份备份**（覆盖旧备份，避免堆积）

保留原有 `~/.bashrc` / `~/.tmux.conf` 的软链接，更新其指向的实际文件并备份原内容。

## 日常命令

### tmux 快捷命令

| 命令 | 作用 |
| --- | --- |
| `tmm` | 连接 `main` 会话，不存在则创建 |
| `tmn work` | 创建 `work` 会话 |
| `tma work` | 连接 `work` 会话 |
| `tml` | 列出会话 |
| `tmk work` | 关闭 `work` 会话及其中的程序 |
| `tmr` | 重载 tmux 配置 |

tmux 前缀是 `Ctrl+a`；先按前缀，松开后按 `d` 离开会话并让程序继续运行。

### 代理命令

| 命令 | 行为 |
| --- | --- |
| `proxy` | 使用当前 Bash 启动时读到的默认端口开启代理 |
| `proxy 7890` | 临时切换当前 Bash 的 HTTP/SOCKS 代理及当前 pane 的 TCP 检测端口 |
| `proxy default` | 查看磁盘上的全局默认端口和当前 Bash 的默认端口 |
| `proxy default 17890` | 保存新的全局默认端口到 `~/.config/dotfiles/proxy.conf`，之后新开的 Bash 生效，已打开的终端保留各自配置 |
| `proxy default --reset` | 清除保存的默认值，新终端恢复内置端口 `7890` |
| `proxy off` / `unproxy` | 关闭当前 Bash 的代理；`ENV` 显示 `OFF`，`PORT` 继续检测最后选中的端口 |
| `proxy remove` | 卸载代理组件和保存的端口，清除当前 Bash 代理，移除 tmux 代理状态显示（保留 `tma`/`tmm` 等 tmux 命令） |

说明：

- 默认假设本机 `127.0.0.1:<端口>` 为 HTTP/SOCKS 混合端口（`http_proxy`/`https_proxy`/`HTTPS_PROXY` 设为 `http://127.0.0.1:<端口>`，`all_proxy`/`ALL_PROXY` 设为 `socks5h://127.0.0.1:<端口>`，清除 `HTTP_PROXY`）。
- 远程服务器上的 `127.0.0.1` 指服务器本身；使用本机代理时需先建立端口转发。
- 不修改既有的 `no_proxy` / `NO_PROXY` 绕过规则。

## tmux 状态栏说明

- **`PORT:<端口> ON` / `ERR` / `OFF` / `N/A`**（L2 混合端口检测，无需访问外部网站）：
  - **`ON`**（绿）：本机端口在监听，且 0.3s 内通过 SOCKS5 握手（隧道与本地代理服务存活）。
  - **`ERR`**（黄）：端口在监听，但 SOCKS5 握手超时/断开/响应异常（常见于 SSH 隧道假死、僵尸端口占用或非 SOCKS5 服务占用）。
  - **`OFF`**（红）：端口未监听（仍显示端口号，方便排查）。
  - **`N/A`**（黄）：缺少 `ss` 且握手未通过。
  - 注意：L2 握手不访问外网，无法检测代理软件之后的上游节点是否超时。
- **`ENV:ON` / `ENV:OFF` / `ENV:?`**：反映当前 pane 的 Bash 最近一次同步时，六个代理变量中是否有已导出且非空的变量；`?` 表示尚未同步。
- `PORT` 与 `ENV` 均按 pane 独立保存并随 pane 切换更新。
- 家目录缩写为 `~`；超长路径显示 `.../` 加末尾 32 个字符。

目标环境为现代 Linux + Bash + tmux（建议 3.2 或更新版本）。

## 仓库开发与构建

源码按模块维护，根目录 `install.sh` 由构建脚本自动打包生成：

- `components/tmux/`、`components/proxy/`：各组件源码
- `src/install.sh.in`：安装脚本模板
- `scripts/build.sh`：将源码内嵌打包为单文件 `install.sh`

修改源码后执行以下命令重新生成并校验 `install.sh`：

```bash
bash scripts/build.sh
bash scripts/build.sh --check
```
