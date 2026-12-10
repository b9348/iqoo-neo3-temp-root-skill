#!/bin/bash
# detect_env.sh — 自动探测 adb / 设备 serial / usbipd / busid / 代理
# 输出可被 source 的变量：ADB, DEV, USBIPD, BUSID, PROXY
# 用法： source detect_env.sh   （然后 $ADB, $DEV 等可用）

# 1) 找 adb
find_adb() {
  if command -v adb >/dev/null 2>&1; then command -v adb; return; fi
  for p in /tmp/platform-tools/adb "$HOME"/Android/Sdk/platform-tools/adb \
           /opt/android-sdk/platform-tools/adb /usr/lib/android-sdk/platform-tools/adb; do
    [ -x "$p" ] && { echo "$p"; return; }
  done
  echo ""
}
ADB_BIN=$(find_adb)

# 2) 找 usbipd.exe（Windows 侧）
find_usbipd() {
  for p in "/mnt/c/Program Files/usbipd-win/usbipd.exe" \
           "/mnt/c/Program Files (x86)/usbipd-win/usbipd.exe"; do
    [ -f "$p" ] && { echo "$p"; return; }
  done
  echo ""
}
USBIPD=$(find_usbipd)

# 3) 代理（宿主机）——用于下载 adb/NDK 等
PROXY="${PROXY:-http://192.168.2.104:7890}"

# 4) 尝试恢复 USB 连接并找设备 serial
ensure_device() {
  # 先 adb kill/start 清理
  [ -n "$ADB_BIN" ] || return 1
  "$ADB_BIN" kill-server >/dev/null 2>&1
  "$ADB_BIN" start-server >/dev/null 2>&1

  # 若没设备且有 usbipd，尝试 attach 手机（找 ADB Interface 的 busid）
  local list="$($ADB_BIN devices 2>/dev/null | awk 'NR>1 && $2=="device"{print $1}')"
  if [ -z "$list" ] && [ -n "$USBIPD" ]; then
    local bid
    bid=$("$USBIPD" list 2>/dev/null | awk '/^[0-9]+-[0-9]+/ && /ADB Interface|iQOO|PD1981/ {print $1}' | head -1)
    if [ -n "$bid" ]; then
      "$USBIPD" bind --busid "$bid" >/dev/null 2>&1
      "$USBIPD" attach --wsl --busid "$bid" >/dev/null 2>&1
      sleep 3
      "$ADB_BIN" kill-server >/dev/null 2>&1
      "$ADB_BIN" start-server >/dev/null 2>&1
      BUSID="$bid"
    fi
  fi

  # 取第一个在线设备（优先 USB，序列号非 IP:port）
  list="$($ADB_BIN devices 2>/dev/null | awk 'NR>1 && $2=="device"{print $1}')"
  DEV=$(echo "$list" | grep -v ':' | head -1)
  [ -z "$DEV" ] && DEV=$(echo "$list" | head -1)
  [ -n "$DEV" ] && return 0
  return 1
}

# 导出给调用者
ADB="$ADB_BIN"
export ADB DEV USBIPD BUSID PROXY

if [ "${BASH_SOURCE[0]}" != "$0" ]; then
  # 被 source 时只定义函数/变量，不自动执行
  :
else
  echo "ADB=$ADB"
  echo "USBIPD=$USBIPD"
  echo "PROXY=$PROXY"
  echo "--- ensure_device ---"
  if ensure_device; then
    echo "DEV=$DEV"
    echo "BUSID=$BUSID"
    echo "型号=$($ADB -s $DEV shell getprop ro.product.model 2>/dev/null | tr -d '\r')"
    echo "内核=$($ADB -s $DEV shell uname -r 2>/dev/null | tr -d '\r')"
    echo "boot=$($ADB -s $DEV shell cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\r')"
    echo "uptime=$($ADB -s $DEV shell cut -d. -f1 /proc/uptime 2>/dev/null | tr -d '\r')s"
  else
    echo "未找到设备。若用 USB：确认数据线插着、手机开 USB 调试、宿主机已装 usbipd-win 并 attach。"
    echo "若用无线：从手机『开发者选项→无线调试』读 IP:端口，adb connect <IP>:<端口>。"
  fi
fi
