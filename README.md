# Komari Agent 更新脚本

用同一个 [komari-update.sh](./komari-update.sh) 更新 Linux、Alpine Linux 和 macOS 上已安装的 [Komari Agent](https://github.com/komari-monitor/komari-agent)。脚本自动识别系统和 CPU 架构，保留原有服务配置、启动参数和 Token，无需在主控面板重新添加节点。

脚本只更新 Agent，不安装新节点，也不会更新 Dashboard。更新时 Agent 会短暂离线，建议通过独立 SSH 会话或本机终端操作。

## 快速开始

已下载脚本的用户可在脚本所在目录执行以下命令。Linux 的 root 用户可省略 `sudo`。

```sh
sudo sh komari-update.sh --check
sudo sh komari-update.sh
```

首次运行前请确认 Agent 正在运行、安装目录有空间容纳一份新程序。Alpine 无需安装 Bash，若缺少 curl 或证书，请先以 root 执行以下命令。

```sh
apk add curl ca-certificates
```

### 从 GitHub 一键更新

命令优先从 GitHub Raw 下载脚本，失败时自动改用 GitHub 官方 API。命令会以管理员权限执行下载的代码，请先确认仓库可信。

**Linux / Alpine Linux（root）**

```sh
(curl -q -fsSL --proto '=https' --connect-timeout 5 --max-time 15 https://raw.githubusercontent.com/f1amelove/komari-update/main/komari-update.sh -o komari-update.sh || curl -q -fsSL --proto '=https' --connect-timeout 8 --max-time 25 -H 'Accept: application/vnd.github.raw+json' 'https://api.github.com/repos/f1amelove/komari-update/contents/komari-update.sh?ref=main' -o komari-update.sh) && sh -n komari-update.sh && sh komari-update.sh
```

**macOS / 使用 sudo 的 Linux 用户**

```sh
(curl -q -fsSL --proto '=https' --connect-timeout 5 --max-time 15 https://raw.githubusercontent.com/f1amelove/komari-update/main/komari-update.sh -o komari-update.sh || curl -q -fsSL --proto '=https' --connect-timeout 8 --max-time 25 -H 'Accept: application/vnd.github.raw+json' 'https://api.github.com/repos/f1amelove/komari-update/contents/komari-update.sh?ref=main' -o komari-update.sh) && sh -n komari-update.sh && sudo sh komari-update.sh
```

以上命令会覆盖当前目录的同名脚本。后续可直接使用本地脚本检查、更新或回退。

### 自动切换下载源

更新和 `--check` 都先直连 GitHub Releases，连接超时为 8 秒，单次下载最多 45 秒。下载失败或文件为空时，脚本会从 GitHub 官方 API 获取对应平台的版本链接与 SHA-256，再依次尝试 `gh-proxy.com` 和 `ghproxy.net`，每个镜像最多等待 120 秒。

镜像文件必须通过官方 SHA-256 校验才会使用。校验失败会尝试下一个镜像。如果官方 API 无法访问、触发限流、缺少摘要或所有镜像均失败，脚本会停止并保留原程序。镜像校验需要 `sha256sum` 或 `shasum`。回退无需联网。

## 适用环境

支持 **AMD64（x86_64）** 和 **ARM64（aarch64）**。请核对服务名和可执行文件路径，脚本会在路径不匹配时停止。

| 系统 | 服务管理方式 | 服务名或标签 | Agent 路径 |
| --- | --- | --- | --- |
| Debian、Ubuntu 等 | systemd | `komari-agent` | `/opt/komari/agent` |
| Alpine Linux 等 | OpenRC | `komari-agent` | `/opt/komari/agent` |
| macOS Intel / Apple Silicon | 系统级 LaunchDaemon | `com.komari.komari-agent` | `/usr/local/komari/agent` |

不适用于 Docker 容器内的 Agent、macOS 用户级 LaunchAgent、自定义服务名或路径、以符号链接安装的程序。安装目录所在文件系统需支持硬链接。

## 命令参考

| 命令 | 行为 |
| --- | --- |
| `sh komari-update.sh --help` | 显示用法，无需管理员权限 |
| `sudo sh komari-update.sh --check` | 下载完整的官方稳定版并比较文件内容，不替换程序或重启服务 |
| `sudo sh komari-update.sh` | 文件相同时跳过，不同时备份、替换并重启。也可显式指定 `--update` |
| `sudo sh komari-update.sh --rollback` | 使用本地备份切换版本并重启，无需下载 |

> **版本判断**  
> 脚本按字节比较当前程序与 [官方最新稳定版](https://github.com/komari-monitor/komari-agent/releases/latest)，不会比较版本号大小。使用预发布版或自编译版本时，执行更新可能切换到较早的稳定版。官方直连使用 HTTPS，只有镜像下载会额外核对 SHA-256。替换前会运行新版的 `--help`。

## 验证更新

服务重启后，脚本会在约第 3 秒和第 8 秒检查运行状态。两次检查通过后，请在 Komari 面板核对 **Agent 版本、节点在线状态和最近上报时间**。本地服务运行正常时，网络或认证问题仍可能导致上报失败。

| 环境 | 查看本地状态 |
| --- | --- |
| systemd | `systemctl is-active komari-agent` |
| OpenRC | `rc-service komari-agent status` |
| macOS | `sudo launchctl print system/com.komari.komari-agent \| grep 'state ='` |

## 回退与排错

脚本在 Agent 同目录保留一份 `agent.previous`。重启失败或运行状态检查未通过时，脚本会尝试恢复原程序并重新启动服务。自动恢复会用掉这份备份。

如果更新后才发现异常，可以手动回退。

```sh
sudo sh komari-update.sh --rollback
```

手动回退会交换当前程序和备份，再次执行会切回刚才的版本。若 Agent 自身开启了自动更新，回退后仍可能再次升级。

| 提示或现象 | 处理方法 |
| --- | --- |
| 下载失败 | 检查 GitHub 连通性、CA 证书和磁盘空间。下载失败时原程序保持不变 |
| 服务路径不匹配 | 核对上表中的服务名与路径。OpenRC 的启动文件需直接包含程序路径 |
| 已有更新任务或目录不可写 | 先确认没有其他更新任务，再检查目录权限及是否残留 `.komari-update.lock` |
| 未找到上一个版本 | 检查同目录是否存在可执行的 `agent.previous`。首次更新前没有备份 |
| 服务运行但面板离线 | 检查主控地址、网络和 Agent 日志。分享日志前请隐藏 Token 等凭据 |

## 测试范围

脚本已通过 Shell 语法检查和 systemd、OpenRC、launchd 模拟测试，覆盖只检查、下载失败、正常更新、重复执行、手动回退和启动失败恢复。尚未在三种环境的真实设备上逐一验证，批量部署前建议先在单台设备试用。
