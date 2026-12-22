#!/bin/sh
# Komari Agent updater | POSIX sh | Linux systemd/OpenRC, macOS LaunchDaemon
# sudo sh komari-update.sh [--check|--rollback]
# Requires curl and trusted system service configuration. No tokens needed.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/bin:/opt/homebrew/bin
export PATH
export LC_ALL=C
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
mode=${1:---update}
case "$mode" in
  -h|--help) echo 'Usage: sh komari-update.sh [--check|--rollback]'; exit 0 ;;
  --update|--check|--rollback) ;;
  *) fail 'Unknown option. Use --help.' ;;
esac
[ "$#" -le 1 ] || fail 'Use one option only.'
[ "$(id -u)" = 0 ] || fail '请用 root 或 sudo sh 运行。'
svc=komari-agent
label=com.komari.komari-agent
case "$(uname -s)" in
  Linux)
    os=linux
    bin=/opt/komari/agent
    if command -v rc-service >/dev/null && [ -f "/etc/init.d/$svc" ]; then
      init=openrc
      grep -Fq "$bin" "/etc/init.d/$svc" || fail 'OpenRC 服务路径不匹配，请检查服务文件。'
    elif command -v systemctl >/dev/null; then
      init=systemd
      systemctl show -p ExecStart --value "$svc" | grep -Fq "path=$bin " || fail 'systemd 服务路径不匹配。'
    else fail '未找到受支持的 Linux 服务。'; fi ;;
  Darwin)
    os=darwin
    bin=/usr/local/komari/agent
    init=launchd
    launchctl print "system/$label" | grep -Fq "$bin" || fail '系统 LaunchDaemon 未加载或路径不匹配。' ;;
  *) fail '仅支持 Linux 和 macOS。' ;;
esac
case "$(uname -m)" in
  x86_64|amd64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) fail '仅支持 AMD64 和 ARM64。' ;;
esac
if [ "$os" = darwin ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || :)" = 1 ]; then arch=arm64; fi
running() {
  case "$init" in
    openrc) rc-service "$svc" status >/dev/null 2>&1 ;;
    systemd) systemctl is-active --quiet "$svc" ;;
    launchd) launchctl print "system/$label" | grep -q 'state = running' ;;
  esac
}
restart() {
  case "$init" in
    openrc) rc-service "$svc" restart || return 1 ;;
    systemd) systemctl restart "$svc" || return 1 ;;
    launchd) launchctl kickstart -k "system/$label" || return 1 ;;
  esac
  sleep 3
  running || return 1
  sleep 5
  running
}
echo "$os/$arch · $init · $bin"
[ -f "$bin" ] && [ -x "$bin" ] && [ ! -L "$bin" ] || fail '未发现标准安装的 Agent。'
bak=$bin.previous
dir=${bin%/*}
lock=$dir/.komari-update.lock
if [ "$mode" != --rollback ]; then
  running || fail 'Agent 未运行，已停止更新。'
  command -v curl >/dev/null || fail '需要 curl。Alpine 可运行 apk add curl ca-certificates'
fi
mkdir "$lock" || fail "已有更新任务或目录不可写：$lock"
new=$lock/new
cleanup() {
  rm -f "$new" "$lock/old"
  rmdir "$lock" 2>/dev/null || :
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
[ ! -L "$bak" ] && [ ! -d "$bak" ] || fail '备份路径异常。'
if [ "$mode" = --rollback ]; then
  [ -f "$bak" ] && [ -x "$bak" ] || fail '未找到上一个版本。'
  ln "$bak" "$new"
else
  url=https://github.com/komari-monitor/komari-agent/releases/latest/download/komari-agent-$os-$arch
  echo '正在从官方 GitHub 下载最新稳定版…'
  curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 15 --max-time 180 -o "$new" "$url" || fail '下载失败，原程序未修改。'
  [ -s "$new" ] || fail '下载内容为空。'
  if cmp -s "$new" "$bin"; then echo '与最新稳定版一致，无需更新。'; exit 0; fi
  if [ "$mode" = --check ]; then echo '当前文件与最新稳定版不同。未修改服务。'; exit 0; fi
  chmod 700 "$new"
  "$new" --help >/dev/null 2>&1 || fail '新版程序无法执行，原程序未修改。'
  if [ "$os" = darwin ]; then
    owner=$(stat -f '%u:%g' "$bin")
    perms=$(stat -f '%Lp' "$bin")
  else
    owner=$(stat -c '%u:%g' "$bin")
    perms=$(stat -c '%a' "$bin")
  fi
  chown "$owner" "$new"
  chmod "$perms" "$new"
fi
# Same-filesystem hard links keep one previous version without copying it.
ln "$bin" "$lock/old" || fail '无法建立备份，已停止。'
mv -f "$lock/old" "$bak"
mv -f "$new" "$bin"
if restart; then
  echo "切换完成，服务正在运行。上一版保存在 $bak"
  echo '请在 Komari 面板核对节点版本和数据上报。'
else
  echo '服务启动检查失败，正在恢复原程序…' >&2
  mv -f "$bak" "$bin"
  restart || fail '已恢复原程序，但服务启动失败，请检查日志。'
  fail '已恢复原程序，服务正在运行。'
fi
