# iQOO Neo3 临时 root — CodeBuddy Skill

> **版本：v1.0.0（2026-12-11）**

一个自包含的 CodeBuddy Code Skill，让**完全不了解情况的新会话/新 agent**也能照着给指定设备弄临时 root，并拉起 root 权限 Shizuku、给 App 发 root。

## 适用设备

- 机型：iQOO Neo3 5G（vivo **V1981A / PD1981**）
- 固件：PD1981B_A_6.9.32 / RP1A.200720.012（Android 11）
- 内核：`4.19.125-perf+`（硬条件，内核不符不要用）
- 漏洞：CVE-2026-43499 / GhostLock（rt_mutex 栈 UAF → 任意写）

## 这是什么

把多轮实战摸索出的全部经验固化成一个 skill：连接方式（WSL + usbipd 透传 / 无线 adb）、提权流程（root.sh → sud daemon → root Shizuku）、Shizuku 授权机制、避坑清单、重启恢复、以及"已放弃的签名门路线"。

**临时 root 按设计手机重启即失效**，每次重启都要重走一遍——skill 里有一键恢复脚本。

## 安装

把本仓库的 `skills/iqoo-neo3-temp-root/` 目录复制到项目的 `.codebuddy/skills/`（项目级）或 `~/.codebuddy/skills/`（用户级）：

```bash
git clone <本仓库> /tmp/neo3-skill
mkdir -p ~/.codebuddy/skills
cp -r /tmp/neo3-skill/skills/iqoo-neo3-temp-root ~/.codebuddy/skills/
```

之后 CodeBuddy 遇到"给这台 iQOO Neo3 弄 root / 重新 root / 给某 App 发 root"等任务会自动加载该 skill。

## 目录结构

```
skills/iqoo-neo3-temp-root/
├── SKILL.md                 # 主手册（自包含，agent 照做即可）
└── scripts/
    ├── detect_env.sh        # 自动探测 adb / 设备 serial / usbipd / busid / 代理
    └── root_device.sh       # 通用循环提权 + 拉起 root Shizuku
```

## 前置依赖

1. **adb**（platform-tools）：脚本会自动找；没有则从 Google 下载（skill 内有走代理下载命令）。
2. **usbipd-win**（Windows 宿主机，USB 方案需要）：`winget install dorssel.usbipd-win`。
3. **设备端工具**：`/data/local/tmp/` 下需有 `glpd106`、`sud`、`root.sh`、`shizuku_starter`（来自仓库 https://github.com/Ywbjxk/iQOO-Neo3-temp-root 构建）。
4. 手机开 USB 调试 / 无线调试；数据线插着或用无线 adb 连接。

## 快速使用（设备已连、工具已在设备上）

```bash
cd ~/.codebuddy/skills/iqoo-neo3-temp-root/scripts
bash root_device.sh 15       # 循环提权，成功后自动拉起 root Shizuku
```

更多细节、手动步骤、避坑清单见 `SKILL.md`。

## 版本历史

- **v1.0.0 (2026-12-11)**：首版。整合连接/提权/Shizuku授权/避坑/重启恢复/NFC结论。

## 许可与来源

漏洞工具源码来自 https://github.com/Ywbjxk/iQOO-Neo3-temp-root 。本 skill 仅整理操作经验，不含预编译二进制。请仅在你合法持有的设备上使用；临时 root 有概率触发重启，操作前自行评估风险。
