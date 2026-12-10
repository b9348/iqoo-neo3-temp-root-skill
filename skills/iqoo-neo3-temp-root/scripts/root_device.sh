#!/bin/bash
# root_device.sh — 通用循环提权到 sud daemon（自动探测环境）
# 用法： bash root_device.sh [最大轮数，默认15]
# 依赖：detect_env.sh（同目录）；设备端需已有 root.sh / glpd106 / sud / shizuku_starter 等工具

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
source "$DIR/detect_env.sh"

MAX=${1:-15}
LOG="${LOG:-/tmp/neo3_root_$(date +%Y%m%d_%H%M%S).log}"
say() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }

say "══════ 开始循环提权（最多 $MAX 轮）══════"
say "日志: $LOG"

# 先确认 adb 与设备
if [ -z "$ADB" ]; then
  say "✗ 找不到 adb。请先下载 platform-tools 并加入 PATH，或放到 /tmp/platform-tools/。"
  say "  下载（走代理）：curl -x $PROXY -L -o /tmp/platform-tools.zip https://dl.google.com/android/repository/platform-tools-latest-linux.zip"
  exit 1
fi
ensure_device || { say "✗ 设备未连接。见 detect_env.sh 提示。"; exit 1; }
say "设备: $DEV  型号: $($ADB -s $DEV shell getprop ro.product.model 2>/dev/null | tr -d '\r')"

wait_ready() {
  for t in $(seq 1 40); do
    up=$($ADB -s $DEV shell 'cut -d. -f1 /proc/uptime' 2>/dev/null | tr -d '\r')
    if [ -n "$up" ] && [ "$up" -ge 40 ] 2>/dev/null; then return 0; fi
    sleep 3
  done
  return 1
}
daemon_ok() {
  $ADB -s $DEV shell '/data/local/tmp/sud --status' 2>/dev/null | grep -q "在线"
}

# 确认设备端工具齐全
TOOLS=$($ADB -s $DEV shell 'for f in glpd106 sud root.sh shizuku_starter; do [ -e /data/local/tmp/$f ] && echo OK || echo MISS:$f; done' 2>/dev/null | tr -d '\r')
say "设备端工具: $(echo $TOOLS | tr '\n' ' ')"
if echo "$TOOLS" | grep -q MISS; then
  say "✗ 设备端工具缺失。需先把仓库 exploit/out/ 下的 glpd106/sud 等及 root.sh、shizuku_starter 推到 /data/local/tmp/ 并 chmod 755。"
  say "  参考仓库 tools/build_pkg.sh 与 build/build_all.sh 构建。"
  exit 1
fi

for i in $(seq 1 $MAX); do
  say "──── 第 $i 轮 ────"
  if ! ensure_device; then say "设备掉线，等待重连"; sleep 10; continue; fi
  if ! wait_ready; then say "设备未就绪(uptime<40)"; sleep 10; continue; fi

  boot=$($ADB -s $DEV shell 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  up=$($ADB -s $DEV shell 'cut -d. -f1 /proc/uptime' 2>/dev/null | tr -d '\r')
  say "boot=$boot uptime=${up}s"

  if daemon_ok; then say "✅ daemon 已就绪，跳过"; break; fi

  say "跑 root.sh ..."
  timeout 150 $ADB -s $DEV shell 'sh /data/local/tmp/root.sh' 2>&1 | tee -a "$LOG" | tail -20
  sleep 3

  if daemon_ok; then
    say "✅ 第 $i 轮拿到 daemon！"
    $ADB -s $DEV shell '/data/local/tmp/sud --status' 2>&1 | tee -a "$LOG"
    break
  fi
  say "本轮未命中，等待重启后重连..."
  sleep 8
done

if ! daemon_ok; then
  say "❌ $MAX 轮均未拿到 daemon。漏洞是抽卡机制，重跑本脚本再试。"
  exit 1
fi

# 以 root 启动 Shizuku
say "=== 以 root 启动 Shizuku ==="
$ADB -s $DEV shell 'chmod 755 /data/local/tmp/shizuku_starter'
$ADB -s $DEV shell 'cd /data/local/tmp && ./sud -c "/data/local/tmp/shizuku_starter"' 2>&1 | tail -15
sleep 3

say "=== 最终验证 ==="
$ADB -s $DEV shell 'ps -A | grep shizuku_server | grep -v grep' 2>&1
$ADB -s $DEV shell '/data/local/tmp/sud -c id' 2>&1
$ADB -s $DEV shell '/data/local/tmp/sud --status' 2>&1
say "完成。临时 root 重启即失效。"
