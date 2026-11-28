# 真机验证记录（脱敏）

- 设备：C1-Slim / MP-D261，`Linux C1-Slim 5.10.186`，`ingenic,halley6_v20`
- 验证时间：2026-11-28（Asia/Shanghai）
- ADB：`MagicPen-a22457`，root shell（`uid=0(root)`）
- 已脱敏：不含 penId、手机号、Wi-Fi 密码、设备 IP、任何令牌

## 验证项与结果

| 验证项 | 命令 / 操作 | 结果 |
|---|---|---|
| HOME+BACK 组合键可捕获 | `input-event-daemon -D` + 配置 `HOME+BACK = ...`，按组合键 | 每次按下均触发，日志出现命中记录 |
| C1ancher → 原厂 | 按 HOME+BACK | `C1ancher` 进程消失，`mpenMain` 启动 |
| 原厂 → C1ancher | 再按 HOME+BACK | `mpenMain` 消失，`C1ancher` 启动 |
| 运行时选择不污染开机默认 | 切换后读 `/usr/data/c1/boot-target` | 仍为 `original` |
| 运行时选择写入 tmpfs | 切换后读 `/dev/shm/c1-runtime-target` | 为 `c1ancher` |
| 冷启动默认原厂 | `adb reboot` 后读进程 | `mpenMain` 运行，`C1ancher` 未启动 |
| 热键服务开机自启 | 冷启动后 `pidof input-event-daemon` | 有 pid（服务已运行） |
| 冷启动后热键可用 | 重启后按 HOME+BACK | 成功切到 C1ancher |
| 重启回到默认 | 切到 C1ancher 后 `adb reboot` | 回到原厂，`runtime-target` 清空 |
| 根分区只读 | `grep ' / ' /proc/mounts` | `/dev/root / ext4 ro,...` |

## 文件哈希与设备一致

部署完成后，本地脚本与设备文件的 SHA-256 逐一比对一致：

| 文件 | SHA-256 |
|---|---|
| `scripts/app_daemon.dispatcher` → `/etc/app_daemon` | `3b1c70783fd13f39ef3fb31d8c83a33811215aa42788f21a7ac1da46b6334766` |
| `scripts/c1-switch` → `/usr/data/c1/bin/c1-switch` | `ab4d4492a3ee4574062491cbf0bb7c056e6dd205a8cda7cce6bd0cb15648d207` |
| `scripts/S98c1-switch` → `/etc/init.d/S98c1-switch` | `82b49e2c6a782950171ff4bf4dec1054313016c4818d764123a7ffc81ad0c1f3` |

## 前置条件

完整流程还包括（本仓库不涉及，仅作为背景）：
1. DNS 劫持 `api.mpen.com.cn` 到 PC，通过 adbAdmit 首次开启 root ADB
2. 整机备份（812 MiB 镜像，设备与 PC SHA-256 一致）
3. 持久化 root ADB（`/etc/init.d/S90usb` 单行去注释）
4. 安装 C1ancher（不删原厂 `/usr/bin/d261`）

上述 1–4 的操作记录见当时的私有报告，未随本仓库公开。
