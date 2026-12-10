---
name: iqoo-neo3-temp-root
description: 为 iQOO Neo3 (vivo PD1981/V1981A, Android 11, 内核 4.19.125-perf+) 取得临时 uid=0 root、拉起 root 权限 Shizuku、给 App 发 root。当任务涉及"给这台 iQOO Neo3 弄 root / 重新 root / 恢复 root / 给某 App 发 root"时自动使用。
allowed-tools: Read, Write, Edit, Bash, Grep, Glob, AskUserQuestion
---

# iQOO Neo3 临时 root 操作手册

> **Skill 版本：v1.0.0（2026-12-11）**
> 适用设备：iQOO Neo3 5G，型号 V1981A / PD1981
> 适用固件：PD1981B_A_6.9.32 / RP1A.200720.012（Android 11）
> 适用内核：`4.19.125-perf+`
> 漏洞：CVE-2026-43499 / GhostLock（rt_mutex 栈 UAF → 任意写）
> 仓库源码：https://github.com/Ywbjxk/iQOO-Neo3-temp-root

你是接手的 agent，**可能完全没有历史上下文**。本文件自包含，照做即可。临时 root 按设计**手机重启即全部失效**，每次重启都要重走一遍。

---

## 0. 核心事实（先看懂，别走弯路）

1. **目标**：拿到临时 `uid=0` + root 权限 Shizuku。不解锁 BL、不刷机。
2. **成功路线（唯一推荐）**：`root.sh`（关 SELinux + capw-root 提权，不碰签名门）拿到 `sud daemon`(uid=0)，再用 root 执行 `shizuku_starter` 拉起 **root 权限 Shizuku server(uid=0)**。App 通过 Shizuku 授权拿 root。
3. **已放弃路线（别碰）**：KernelSU 模块 / 签名门（`insmod` 返回 errno=126 ENOKEY）。官方手机端 App `com.pd1981.onekey`（`/sdcard/PD1981/run.sh --modules`）走的就是这条，点②会卡在 `do_root.sh` 的 daemon 闸门 exit 7（有 daemon 无模块），**对你没用**。
4. **root 是抽卡机制**：capw-root 一次写命中率非 100%，失败会触发手机重启，需循环重试。
5. **Shizuku 两种含义**：拉起方式（root/无线调试/电脑adb）≠ 授权。本方案 Shizuku server 以 **root(uid=0)** 跑，所以授权列表里的 App 拿到的是 **root**（不是 shell）。

---

## 1. 连接：WSL 里怎么连上手机

本机是 WSL2（NAT 网段），手机不在同网段，USB 需 usbipd 透传，或用无线 adb。

### 1.1 adb 准备
```bash
# 找 adb（脚本会自动找，也可手动）
export PATH=/tmp/platform-tools:$PATH   # 若没有，从网络下载：
export https_proxy=http://192.168.2.104:7890 http_proxy=http://192.168.2.104:7890
curl -L -o /tmp/platform-tools.zip https://dl.google.com/android/repository/platform-tools-latest-linux.zip
python3 -c 'import zipfile;zipfile.ZipFile("/tmp/platform-tools.zip").extractall("/tmp/")'
chmod +x /tmp/platform-tools/adb /tmp/platform-tools/fastboot
adb version
```
> 代理 `192.168.2.104:7890` 是宿主机，实测可用（HTTP/SOCKS5 都通）。若失效，问用户要新代理。

### 1.2 USB 透传（优先，用户说线一直插着、USB 先恢复）
Windows 管理员 PowerShell 装 usbipd-win（若未装）：
```powershell
winget install --exact --id dorssel.usbipd-win
```
WSL 里 attach（busid 会自动探测，手机一般是 `2-4` 这种）：
```bash
USBIPD="/mnt/c/Program Files/usbipd-win/usbipd.exe"
"$USBIPD" list                       # 找手机的 ADB Interface 行，记下 BUSID
"$USBIPD" bind --busid 2-4
"$USBIPD" attach --wsl --busid 2-4
adb kill-server && adb start-server
adb devices -l                       # 应显示 xxxx device usb:1-1
```
**关键坑**：每次漏洞触发重启后，usbipd attach 会断（`usbipd list` 里手机变 Not shared / 从 Connected 消失），必须重新 `bind`+`attach`。脚本 `detect_env.sh` 已自动处理。

### 1.3 无线 adb（USB 不稳时的备选）
手机「开发者选项→无线调试」开启，读屏幕上的 **IP:连接端口**（注意：配对端口和连接端口不同）：
```bash
adb pair <IP>:<配对端口> <配对码>    # 首次/重启后配对码会变
adb connect <IP>:<连接端口>          # 用屏幕上显示的"IP地址和端口"
```
端口每次重启会变，需重新从手机读。

### 1.4 判断"真重启"还是"只是断线"（重要，别误判）
- `adb shell cat /proc/sys/kernel/random/boot_id` 返回**空** ≠ 重启，多半是 adb 断线。
- 用 `ping <手机IP>` 区分：ping 通=手机没重启（只是 adb/USB 断）；ping 不通+过一会儿又通=真重启。
- 别在并发跑多个 adb 命令时判断，adb server 会冲突返回空值。

---

## 2. 设备前置检查（动手前必做）

```bash
ADB=/tmp/platform-tools/adb; DEV=<serial>
$ADB -s $DEV shell 'echo model=$(getprop ro.product.model) kernel=$(uname -r); echo boot=$(cat /proc/sys/kernel/random/boot_id) uptime=$(cut -d. -f1 /proc/uptime)s enforce=$(getenforce); ps -A | grep -E "glpd|sud" | grep -v grep; /data/local/tmp/sud --status 2>&1 | head -2'
```
判据：型号 V1981A/PD1981、内核 `4.19.125-perf+`；无残留 glpd/sud 进程； daemon 未运行（或已运行）。
若 `uptime<40`，`root.sh` 会拒绝（开机不足 40s），等一会再跑。

**稳定性**：确认内核干净（uptime 稳定、无残留进程）。漏洞失败触发重启是抽卡正常现象，重启后内核一般就干净了。

---

## 3. 提权到 root + 拉起 root Shizuku（主流程）

### 3.1 一键执行（推荐）
```bash
cd <skill目录>/scripts
bash root_device.sh 15
```
脚本自动：探测环境 → 循环跑 `root.sh` → 检测 daemon → 成功后 `chmod 755 shizuku_starter` 并以 root 启动 → 验证。

### 3.2 手动执行（理解原理）
```bash
# 循环提权（失败会重启，重试）
adb -s $DEV shell 'sh /data/local/tmp/root.sh'
adb -s $DEV shell '/data/local/tmp/sud --status'   # 显示 "daemon 在线" 即成功
# root 验证
adb -s $DEV shell '/data/local/tmp/sud -c id'      # uid=0(root)

# 拉 root Shizuku
adb -s $DEV shell 'chmod 755 /data/local/tmp/shizuku_starter'
adb -s $DEV shell 'cd /data/local/tmp && ./sud -c "/data/local/tmp/shizuku_starter"'
# 验证
adb -s $DEV shell 'ps -A | grep shizuku_server'    # 应看到 root 用户的 shizuku_server
```

**关键坑**：`shizuku_starter` 权限 `-rwx------ shell`，直接以 root 执行报 Permission denied，**必须先 `chmod 755`**。这是文档里"未解决的坑"的真相。

### 3.3 root.sh 成功判据（别被误导）
- 真判据：`sud --status` 显示 daemon 在线 + `sud -c id` 出 `uid=0`。
- 日志里的 "waiter wake=ETIMEDOUT ✗ 必 Miss"、"未命中(after=-1)"、"paranoid after=-1" **都不代表失败**（写的是 cred 不是 paranoid）。只看 uid/CapEff/daemon。

---

## 4. 给 App 发 root（Shizuku 授权）

Shizuku 是**白名单机制**，不是给所有 App：
1. App 必须在 Shizuku 授权列表（`/data/local/tmp/shizuku/shizuku.json`）→ App 主动申请 + 用户点"允许"。
2. Shizuku server 必须是 root 身份（本方案就是）→ 列表里的 App 拿到 **root**。

当前已授权（uid=0 root 服务已确认在跑）：GKD(`li.songe.gkd`)、清浊(`com.farplace.qingzhuo`)、Anywhere、StopAPP、Freeform、helproot、pdroot、onekey 等。

**给新 App 发 root**：只要它在 Shizuku 授权列表里（且支持 Shizuku），root Shizuku 一跑它的 root service 就自动 uid=0，无需额外操作。若不在列表，让用户在 App 内找"Shizuku 授权"入口申请、弹窗点允许。

**注意**：不支持 Shizuku、只认传统 `su` 的 App（如 `com.yuanwofei.cardemulator` NFC卡模拟）在本方案下**用不了**——设备没有标准 su 文件，系统分区只读，sud 的 CapBnd 只有 `c0`（无 CAP_SYS_ADMIN）无法 mount 出 su。加进 Shizuku 列表也没用。

---

## 5. 重启后恢复（用户高频需求）

临时 root 重启即失效。用户重启后，一条命令恢复：
```bash
bash <skill目录>/scripts/root_device.sh 15
```
手动等价：① 重新 usbipd attach（或无线 connect）→ ② 跑 `root.sh` 循环到 daemon → ③ chmod 755 + root 启动 shizuku_starter。

---

## 6. 关键文件与路径

| 位置 | 用途 |
|---|---|
| `/data/local/tmp/root.sh` | 提权主脚本（关SELinux+capw-root） |
| `/data/local/tmp/glpd106` | 漏洞利用二进制 |
| `/data/local/tmp/sud` | root daemon（uid=0 后提供 `sud -c` / `sud --status`） |
| `/data/local/tmp/shizuku_starter` | 拉起 Shizuku server（需先 chmod 755） |
| `/data/local/tmp/shizuku/shizuku.json` | Shizuku 授权列表 |
| `exploit/src/gl_pd1981.c` | 漏洞源码 |
| `exploit/build/build_all.sh` | 编译全套工具（需 Android NDK r26d） |
| `D:\adb\最小临时root指导文档.txt` | 原始详尽指导文档（Windows 侧，自包含） |

---

## 7. 避坑清单（血泪经验）

- **USB 断 ≠ 重启**：用 ping 区分；别并发跑 adb。
- **usbipd attach 每次重启都断**：脚本已自动 re-bind/attach。
- **shizuku_starter 必须 chmod 755** 才能以 root 执行。
- **签名门/KernelSU 模块路线已放弃**：别点官方 App②，别研究 insmod。
- **floff 概率**：capw-root 试 `0x1000/0x1800/0x2000`，实测 `0x1800` 命中过；root.sh 自带换 floff 重试。
- **NDK r26d 的 clang 产物 TLS 对齐是 8，Android bionic 要 64**：需 patch ELF 的 PT_TLS p_align 从 8 改 64（否则 Aborted）。每个 ELF 产物都要 patch。
- **push 会覆盖执行位**：adb push 后重新 chmod 755。
- **脚本 CRLF**：Windows 编辑的脚本带 `\r` 会导致 `exit: bad number: 1`，推送前转 `\n`。
- **代理下载**：WSL 走 `http://192.168.2.104:7890` 可联网（NDK/adb/APK）。

---

## 8. 附：NFC 电梯卡（用户另一目标，结论）

用户想刷加密电梯卡（同事小米能刷）。研究结论：
- 这类 App（com.yuanwofei.cardemulator 等）要传统 su，本方案 root 用不了。
- root 只能改 UID（卡号），改不了 Mifare Classic 加密扇区（Crypto1，手机硬件不支持）。
- 同事小米能直接录 = 卡大概率只认卡号。可行路线：① 物业把手机 UID 录白名单 / vivo 钱包空白卡；② 让同事用小米帮录；③ Proxmark3/变色龙 + CUID 实体卡。
- 已装 `com.yuanwofei.cardemulator`（v9.2.0），但在当前 root 下报"无法获取root权限"，属预期。
