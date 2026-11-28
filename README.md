# C1-Slim 启动器热键切换（HOME + BACK）

给快易典 C1-Slim / MP-D261（X1600、Buildroot Linux、MIPS32r2）增加一组 **HOME + BACK** 组合键，在三种模式间循环切换：

1. **原厂界面**（`mpenMain`）
2. **C1ancher 九宫格**（WI-FI / SSH / TERMINAL / DEVICE）
3. **c1pkg 应用商店**（通过 PTY 桥直接运行 `c1pkg gui`，无需手动进终端）

另附受限用户隔离方案（`isolation/` + `docs/ISOLATION.md`），用于可信原生应用的 OS 级加固。

## 为什么需要它

C1ancher 的当前版本 README 里只提到"不再存在 Home+Back 逃生键、`force-original` 状态或启动原厂程序的路径"——这个能力被上游主动移除了，开源仓库里**没有**它的实现或按键说明。本项目是基于「设备确有 HOME / BACK 键 + 系统自带 `input-event-daemon` 支持组合键」自行设计实现的一套方案，**不是照搬官方代码**。

## 行为

| 操作 | 结果 |
|---|---|
| 开机 | 默认进入原厂界面（`boot-target=original`） |
| 按 HOME + BACK（同时按住约 1 秒再松开） | 切到 C1ancher 九宫格 |
| 再按 HOME + BACK | 切到 **c1pkg 应用商店**（PTY 桥直接进商店 GUI） |
| 再按 HOME + BACK | 切回原厂 |
| 重启 | 又回到原厂（热键选择只存在 `/dev/shm`，重启即清空） |

> c1pkg 模式依赖 `c1-ptybridge`（Go 编写，静态 MIPS ELF，2.16 MB）：它持有键盘/屏幕 fd，为 `c1pkg gui` 提供 PTY stdin 并转发按键、渲染屏幕。若桥接程序缺失，会自动回退到 C1ancher 九宫格（"九宫格做中转"）。

- 带 3 秒防抖，避免一次长按触发多次。
- 热键切换只影响**本次开机**的运行状态，**不改开机默认**。
- 不改内核、不刷分区；根分区只在安装脚本时短暂 remount rw，完成后恢复 ro。

## 原理

- `/etc/app_daemon` 被换成一个调度脚本（`scripts/app_daemon.dispatcher`）：
  - 优先读 `/dev/shm/c1-runtime-target`（本次开机的临时选择，tmpfs）
  - 否则读 `/usr/data/c1/boot-target`（开机默认，固定为 `original`）
  - 据此 `exec` C1ancher 的 supervisor 或循环启动原厂 `mpenMain`
- `scripts/c1-switch`：判断当前运行的启动器 → 停进程链 → 写 `/dev/shm/c1-runtime-target` → 启动目标。
- `scripts/S98c1-switch`：开机自启 `input-event-daemon`，把 `HOME+BACK = /usr/data/c1/bin/c1-switch` 写进 `/etc/input-event-daemon.conf`。

## 安装

前提：设备已安装 C1ancher、保留原厂 `/usr/bin/d261/mpenMain`，并且有 root ADB（[开启方法](https://github.com/mason-yb-zhang/C1auncher/blob/main/C1ancher/README.md)）。

```sh
# 在 PC 上，用 adb push 上传三个脚本
adb push scripts/app_daemon.dispatcher /dev/shm/app_daemon.dispatcher
adb push scripts/c1-switch            /dev/shm/c1-switch
adb push scripts/S98c1-switch         /dev/shm/S98c1-switch

adb shell '
set -e
# 备份原始启动入口（可随时还原）
[ -f /etc/app_daemon.c1-shim ] || cp /etc/app_daemon /etc/app_daemon.c1-shim

# 安装调度脚本（需短暂可写根分区）
mount -o remount,rw /
cp /dev/shm/app_daemon.dispatcher /etc/app_daemon
chmod 755 /etc/app_daemon
sync
mount -o remount,ro /

# 安装切换脚本与自启服务
cp /dev/shm/c1-switch /usr/data/c1/bin/c1-switch
chmod 755 /usr/data/c1/bin/c1-switch
cp /dev/shm/c1-switch /storage/c1/switch/c1-switch
chmod 755 /storage/c1/switch/c1-switch
cp /dev/shm/S98c1-switch /etc/init.d/S98c1-switch
chmod 755 /etc/init.d/S98c1-switch
sync

# 设默认启动器（original 或 c1ancher）
echo original > /usr/data/c1/boot-target

# 启动热键服务
/etc/init.d/S98c1-switch start
'
```

> 若 `remount,ro` 报 "Device or resource busy"，直接重启即可（rcS 会自动把根分区挂回只读）。

## 修改默认启动器

```sh
adb shell 'echo c1ancher > /usr/data/c1/boot-target'   # 默认进 C1ancher
adb shell 'echo original > /usr/data/c1/boot-target'   # 默认进原厂
```

## 卸载 / 回退

```sh
adb shell '
/etc/init.d/S98c1-switch stop
mount -o remount,rw /
cp /etc/app_daemon.c1-shim /etc/app_daemon
chmod 755 /etc/app_daemon
sync
mount -o remount,ro /
rm -f /usr/data/c1/bin/c1-switch /storage/c1/switch/c1-switch /etc/init.d/S98c1-switch
sed -i "/HOME+BACK/d" /etc/input-event-daemon.conf
sync
'
```

## 实测证据

见 [`evidence/verification.md`](evidence/verification.md)：含双向切换、冷启动、热键服务自启、根分区只读等真机验证记录（已脱敏）。

## 许可

MIT（见 [`LICENSE`](LICENSE)）。本项目的脚本为独立编写，不复制上游项目代码。
