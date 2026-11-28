# C1-Slim 启动器热键切换（可配置）

给快易典 C1-Slim / MP-D261（X1600、Buildroot Linux、MIPS32r2）增加一组可配置的组合键，在启动器之间轮转切换：

1. **c1store** — 新 Rust 启动器（`c1-launcher`）
2. **c1pkg** — c1pkg 应用商店（通过 PTY 桥直接运行 `c1pkg gui`，无需手动进终端）
3. **original** — 原厂界面（`mpenMain`，可选，不参与默认轮转）

默认热键为 **HOME + BACK**，默认轮转顺序为 `c1store → c1pkg`。两者以及其他选项均可通过用户配置文件修改。另附受限用户隔离方案（`isolation/` + `docs/ISOLATION.md`），用于可信原生应用的 OS 级加固。

## 为什么需要它

C1ancher 的当前版本 README 里只提到"不再存在 Home+Back 逃生键、`force-original` 状态或启动原厂程序的路径"——这个能力被上游主动移除了，开源仓库里**没有**它的实现或按键说明。本项目是基于「设备确有 HOME / BACK 键 + 系统自带 `input-event-daemon` 支持组合键」自行设计实现的一套方案，**不是照搬官方代码**。

## 行为

| 操作 | 结果 |
|---|---|
| 开机 | 进入配置中的 `boot_default`（默认 `c1store`） |
| 按默认热键 HOME + BACK（同时按住约 1 秒再松开） | 按配置的 `cycle` 顺序切到下一个模式 |
| 到达轮转末尾 | 回到 `cycle` 第一项 |
| 重启 | 回到 `boot_default`（热键选择只存在 `/dev/shm`，重启即清空） |

> c1pkg 模式依赖 `c1-ptybridge`（Go 编写，静态 MIPS ELF，2.16 MB）：它持有键盘/屏幕 fd，为 `c1pkg gui` 提供 PTY stdin 并转发按键、渲染屏幕。若桥接程序缺失，会自动回退到 `c1store`。`original` 模式循环运行原厂 `mpenMain`。

- 默认带 3 秒防抖，避免一次长按触发多次（可按配置调整）。
- 热键切换只影响**本次开机**的运行状态，**不改开机默认**。
- 不改内核、不刷分区；根分区只在安装/配置时短暂 remount rw，完成后恢复 ro。

## 用户配置

配置文件：`/usr/data/c1/launcher-config.json`（p6 可写持久分区）：

```json
{
  "version": 1,
  "boot_default": "c1store",
  "hotkey": "HOME+BACK",
  "cycle": ["c1store", "c1pkg"],
  "debounce_ms": 3000
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `version` | int | 配置版本，当前为 1 |
| `boot_default` | string | 开机默认启动器：`c1store` / `c1pkg` / `original` |
| `hotkey` | string | input-event-daemon 组合键，如 `HOME+BACK`、`HOME+ENTER`、`VOLUMEUP+BACK` |
| `cycle` | string[] | 热键轮转顺序（至少一项），如 `["c1store","c1pkg","original"]` |
| `debounce_ms` | int | 防抖毫秒数（按秒取整，最小 1 秒） |

解析使用纯 shell（sed/grep/tr），无 jq 依赖。配置不存在、JSON 损坏或字段非法时回退默认值：`c1store` / `HOME+BACK` / `[c1store,c1pkg]` / `3000`。若 `boot_default` 不在 `cycle` 中，则自动纠正为 `cycle` 的第一项。

热键本身由 `input-event-daemon` 处理，`c1-switch` 不判断按键。`apply-config` 会把 `<hotkey> = /usr/data/c1/bin/c1-switch` 写入 `/etc/input-event-daemon.conf` 的 `[Keys]` 段（自动 remount rw/ro，删除旧的托管行，避免重复），并重启 `S98c1-switch` 使热键立即生效。

## 与 launcher 设置页的关系

launcher（c1-appstore-org）的设置页负责编辑并保存上述 JSON；保存成功后调用 `/usr/data/c1/bin/c1-switch apply-config`，使新热键立即生效。即使保存后未调用或调用失败，下次开机时 `S98c1-switch` 也会读取同一配置重建热键行。两侧遵循同一份 `CONFIG-CONTRACT.md`。

## 原理

- `/etc/app_daemon` 被换成一个调度脚本（`scripts/app_daemon.dispatcher`）：
  - 优先读 `/dev/shm/c1-runtime-target`（本次开机的临时选择，tmpfs）
  - 否则读 `launcher-config.json` 的 `boot_default`；新配置不存在时兼容旧的 `/usr/data/c1/boot-target`
  - 据此 `exec` 对应启动器；c1pkg 桥缺失时回退 c1store
- `scripts/c1-switch`：按配置的 `cycle` 轮转，写 `/dev/shm/c1-runtime-target` 并重启启动器；`apply-config` 同步 ied 热键行
- `scripts/c1-config.sh`：共享的纯 shell 配置解析与热键行维护模块
- `scripts/S98c1-switch`：开机自启 `input-event-daemon`，按配置写入热键

## 安装

前提：设备已安装 c1store（或原厂 `mpenMain`），并且有 root ADB（[开启方法](https://github.com/mason-yb-zhang/C1auncher/blob/main/C1ancher/README.md)）。

```sh
# 在 PC 上，用 adb push 上传四个脚本
adb push scripts/c1-config.sh            /dev/shm/c1-config.sh
adb push scripts/app_daemon.dispatcher   /dev/shm/app_daemon.dispatcher
adb push scripts/c1-switch               /dev/shm/c1-switch
adb push scripts/S98c1-switch            /dev/shm/S98c1-switch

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

# 安装共享解析器、切换脚本与自启服务
cp /dev/shm/c1-config.sh /usr/data/c1/bin/c1-config.sh
chmod 755 /usr/data/c1/bin/c1-config.sh
cp /dev/shm/c1-switch /usr/data/c1/bin/c1-switch
chmod 755 /usr/data/c1/bin/c1-switch
cp /dev/shm/c1-switch /storage/c1/switch/c1-switch
chmod 755 /storage/c1/switch/c1-switch
cp /dev/shm/S98c1-switch /etc/init.d/S98c1-switch
chmod 755 /etc/init.d/S98c1-switch
sync

# 启动热键服务（会按默认配置写入热键）
/etc/init.d/S98c1-switch start
'
```

> 若 `remount,ro` 报 "Device or resource busy"，直接重启即可（rcS 会自动把根分区挂回只读）。

## 修改配置与热键

直接用 launcher 设置页保存配置（推荐），或手动编辑 JSON 后执行：

```sh
adb shell '/usr/data/c1/bin/c1-switch apply-config'
```

```sh
# 仅查看当前生效热键对应的 ied 行
adb shell 'grep c1-switch /etc/input-event-daemon.conf'
```

旧版兼容：若没有 `launcher-config.json`，调度脚本仍读取 `/usr/data/c1/boot-target`（值为 `c1store` / `c1pkg` / `original`）。

## 卸载 / 回退

```sh
adb shell '
/etc/init.d/S98c1-switch stop
mount -o remount,rw /
cp /etc/app_daemon.c1-shim /etc/app_daemon
chmod 755 /etc/app_daemon
sync
mount -o remount,ro /
rm -f /usr/data/c1/bin/c1-config.sh /usr/data/c1/bin/c1-switch /storage/c1/switch/c1-switch /etc/init.d/S98c1-switch
sed -i "/c1-switch/d" /etc/input-event-daemon.conf
sync
'
```

## 实测证据

见 [`evidence/verification.md`](evidence/verification.md)：含双向切换、冷启动、热键服务自启、根分区只读等真机验证记录（已脱敏）。

## 许可

MIT（见 [`LICENSE`](LICENSE)）。本项目的脚本为独立编写，不复制上游项目代码。
