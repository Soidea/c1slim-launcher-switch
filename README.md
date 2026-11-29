# C1-Slim 启动器热键切换（可配置）

> **仓库同步**：本仓库以 Gitea `c1-appstore-org/c1slim-launcher-switch` 为主，
> 通过 Gitea push mirror 自动同步到 GitHub `Soidea/c1slim-launcher-switch`（提交后自动推送）。

给快易典 C1-Slim / MP-D261（X1600、Buildroot Linux、MIPS32r2）增加一组可配置的组合键，在启动器之间轮转切换：

1. **c1store** — 新 Rust 启动器（`c1-launcher`）
2. **c1pkg** — c1pkg 应用商店（通过 PTY 桥直接运行 `c1pkg gui`，无需手动进终端）
3. **original** — 原厂界面（`mpenMain`，可选，不参与默认轮转）

默认热键为 **HOME + BACK**，默认轮转顺序为 `c1store → c1pkg`。两者以及其他选项均可通过用户配置文件修改。v2 配置支持**关闭某些启动器**（`enabled` 列表）以及**原厂托底**：当所有启用启动器的二进制都不可用时，自动回退原厂 `mpenMain`，防止设备变砖。另附受限用户隔离方案（`isolation/` + `docs/ISOLATION.md`），用于可信原生应用的 OS 级加固。商店客户端的 IPC 服务由 `scripts/S95c1-appstore` 开机拉起，保证启动器桌面能发现应用（详见「安装」与下方「开机启动商店客户端」）。

## 为什么需要它

C1ancher 的当前版本 README 里只提到"不再存在 Home+Back 逃生键、`force-original` 状态或启动原厂程序的路径"——这个能力被上游主动移除了，开源仓库里**没有**它的实现或按键说明。本项目是基于「设备确有 HOME / BACK 键 + 系统自带 `input-event-daemon` 支持组合键」自行设计实现的一套方案，**不是照搬官方代码**。

## 行为

| 操作 | 结果 |
|---|---|
| 开机 | 进入配置中的 `boot_default`（默认 `c1store`） |
| 按默认热键 HOME + BACK（同时按住约 1 秒再松开） | 按配置的 `cycle` 顺序切到下一个模式 |
| 到达轮转末尾 | 回到 `cycle` 第一项 |
| 启用启动器二进制不可用 | 自动回退原厂 `mpenMain`（不可关闭） |
| 重启 | 回到 `boot_default`（热键选择只存在 `/dev/shm`，重启即清空） |

> c1pkg 模式依赖 `c1-ptybridge`（Go 编写，静态 MIPS ELF，2.16 MB）：它持有键盘/屏幕 fd，为 `c1pkg gui` 提供 PTY stdin 并转发按键、渲染屏幕。若桥接程序缺失，会自动回退到 `c1store`。`original` 模式循环运行原厂 `mpenMain`。

- 默认带 3 秒防抖，避免一次长按触发多次（可按配置调整）。
- 热键切换只影响**本次开机**的运行状态，**不改开机默认**。
- 不改内核、不刷分区；根分区只在安装/配置时短暂 remount rw，完成后恢复 ro。

## 用户配置

配置文件：`/usr/data/c1/launcher-config.json`（p6 可写持久分区）：

```json
{
  "version": 2,
  "boot_default": "c1store",
  "hotkey": "HOME+BACK",
  "enabled": ["c1store", "c1pkg"],
  "cycle": ["c1store", "c1pkg"],
  "debounce_ms": 3000
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `version` | int | 配置版本，当前为 2（v1 兼容：缺 `enabled` 时视为三者全启用） |
| `boot_default` | string | 开机默认启动器，必须属于 `enabled`；否则纠正为 `enabled` 第一项 |
| `hotkey` | string | input-event-daemon 组合键，如 `HOME+BACK`、`HOME+ENTER`、`VOLUMEUP+BACK` |
| `enabled` | string[] | **启用的启动器列表，至少保留一项**；未列出的启动器不参与轮转，也不会被启动 |
| `cycle` | string[] | 热键轮转顺序，**必须是 `enabled` 的子集**；不在 `enabled` 中的项会被自动移除，若因此变空则设为 `enabled` 的全部 |
| `debounce_ms` | int | 防抖毫秒数（按秒取整，最小 1 秒） |

合法模式：`c1store`、`c1pkg`、`original`（原厂 `mpenMain`）。`original` 可加入 `enabled` + `cycle` 正常轮转，但即使不加入，也**始终是最终托底，不可关闭**（见下）。

### 关闭启动器与防变砖规则

- 从 `enabled` 移除某模式即关闭它（例如只保留 `["c1store"]` 关闭 c1pkg）。**至少要保留一项**：`enabled` 为空会导致整个配置回退默认值；设置页也应拒绝关闭最后一项。
- 关闭某模式时会自动把它从 `cycle` 移除；若 `cycle` 因此变空，则设为 `enabled` 的全部（保持原顺序）。
- `cycle` 只有一项时，热键按下仍写入同一模式，等效于无操作（不会切到已关闭的启动器）。
- **原厂托底**：当目标模式属于 `c1store`/`c1pkg` 但其二进制不可执行（`c1store` 需 `/usr/data/c1/bin/c1-launcher`，`c1pkg` 需 `/usr/data/c1/bin/c1-ptybridge` + `/usr/data/c1/bin/c1pkg`），调度器自动回退到原厂 `mpenMain`，**即使 `original` 不在 `enabled` 中**。若原厂二进制也不存在，则静默等待，不刷屏。这是内核级兜底，用户不可关闭。

解析使用纯 shell（sed/grep/tr），无 jq 依赖。配置不存在、JSON 损坏、`enabled` 空或字段非法时回退默认 v2：`boot_default=c1store`、`enabled=[c1store,c1pkg]`、`cycle=[c1store,c1pkg]`、`hotkey=HOME+BACK`、`debounce_ms=3000`（`original` 始终是最终托底，见下）。`debounce_ms:0` 合法，等效于不防抖，实际生效值由 `c1-switch` 兜底为最小 1 秒。

热键本身由 `input-event-daemon` 处理，`c1-switch` 不判断按键。`apply-config` 会把 `<hotkey> = /usr/data/c1/bin/c1-switch` 写入 `/etc/input-event-daemon.conf` 的 `[Keys]` 段（自动 remount rw/ro，删除旧的托管行，避免重复），并重启 `S98c1-switch` 使热键立即生效。

## 与 launcher 设置页的关系

launcher（c1-appstore-org）的设置页负责编辑并保存上述 JSON；保存成功后调用 `/usr/data/c1/bin/c1-switch apply-config`，使新热键立即生效。即使保存后未调用或调用失败，下次开机时 `S98c1-switch` 也会读取同一配置重建热键行。两侧遵循同一份 `CONFIG-CONTRACT.md`。

## 原理

- `/etc/app_daemon` 被换成一个调度脚本（`scripts/app_daemon.dispatcher`）：
  - 优先读 `/dev/shm/c1-runtime-target`（本次开机的临时选择，tmpfs）
  - 否则读 `launcher-config.json` 的 `boot_default`；新配置不存在时兼容旧的 `/usr/data/c1/boot-target`
  - 据此 `exec` 对应启动器；目标启动器二进制不可用时自动回退原厂 `mpenMain`（即使 `original` 未在 `enabled` 中）
- `scripts/c1-switch`：按过滤后的 `cycle` 轮转，写 `/dev/shm/c1-runtime-target` 并重启启动器；`apply-config` 同步 ied 热键行
- `scripts/c1-config.sh`：共享的纯 shell v2 配置解析（含 v1 兼容、`enabled` 校验、`cycle` 过滤、`boot_default` 纠正）与热键行维护模块
- `scripts/S98c1-switch`：开机自启 `input-event-daemon`，按配置写入热键
- `scripts/S95c1-appstore`：开机拉起 `c1-appstore-client serve`（存在即启动、flock 互斥、精确 stop）

## 安装

前提：设备已安装 c1store（或原厂 `mpenMain`），并且有 root ADB（[开启方法](https://github.com/mason-yb-zhang/C1auncher/blob/main/C1ancher/README.md)）。

```sh
# 在 PC 上，用 adb push 上传五个脚本
adb push scripts/c1-config.sh            /dev/shm/c1-config.sh
adb push scripts/app_daemon.dispatcher   /dev/shm/app_daemon.dispatcher
adb push scripts/c1-switch               /dev/shm/c1-switch
adb push scripts/S98c1-switch            /dev/shm/S98c1-switch
adb push scripts/S95c1-appstore          /dev/shm/S95c1-appstore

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
cp /dev/shm/S95c1-appstore /etc/init.d/S95c1-appstore
chmod 755 /etc/init.d/S95c1-appstore
sync

# 启动热键服务（会按默认配置写入热键）
/etc/init.d/S98c1-switch start

# 启动商店客户端 IPC 服务（仅当 /usr/data/c1/bin/c1-appstore 已安装）
/etc/init.d/S95c1-appstore start
'
```

### 开机启动商店客户端

`scripts/S95c1-appstore`（安装为 `/etc/init.d/S95c1-appstore`）在开机时检查
`/usr/data/c1/bin/c1-appstore` 是否可执行，若可执行且尚未运行，则以
`nohup setsid c1-appstore serve` 后台拉起，日志写入
`/dev/shm/c1-appstore-serve.log`。客户端 `serve` 自身用 `/run/c1-appstore.lock`
上的 flock 做互斥，重复启动会立即退出，不会抢删已存在的 socket。

- `start`：二进制存在且服务未运行才拉起；`stop` 只结束可执行文件确为该二进制的进程（用 `pidof` + `/proc/<pid>/exe`/命令行匹配，不误杀其他同名进程）；`restart` 先停后起。
- 未安装 `c1-appstore` 时脚本静默跳过（exit 0），不影响热键服务与启动器切换。
- 部署后启动器桌面页脚应显示 `STORE:OK`；若显示 `STORE:OFFLINE`，检查 `cat /dev/shm/c1-appstore-serve.log` 与 `ls -l /run/c1-appstore.sock`。

> 若 `remount,ro` 报 "Device or resource busy"，直接重启即可（rcS 会自动把根分区挂回只读）。

### 从旧两态版本（c1store ↔ c1pkg）迁移

旧版调度器固定两态（`c1store ↔ c1pkg`），开机默认读 `/usr/data/c1/boot-target`，
没有 `launcher-config.json`。v2 脚本向下兼容：新配置不存在时仍会读取该旧文件作为
开机默认，因此**升级前请先备份它**，并按需要决定迁移方式：

```sh
adb shell '
set -e
# 1) 备份将被覆盖/依赖的旧文件（升级前必做）
cp -a /etc/app_daemon                    /etc/app_daemon.c1-pre-v2
cp -a /usr/data/c1/bin/c1-switch         /usr/data/c1/bin/c1-switch.c1-pre-v2 2>/dev/null || :
cp -a /etc/input-event-daemon.conf       /etc/input-event-daemon.conf.c1-pre-v2
[ -f /usr/data/c1/boot-target ] && cat /usr/data/c1/boot-target   # 记下旧值

# 2) 迁移旧开机默认到 v2 配置（示例：旧值 c1pkg → boot_default=c1pkg）
#    若保留原样，不写本文件也可——调度器会自动回退读取 /usr/data/c1/boot-target
cat > /usr/data/c1/launcher-config.json <<EOF
{"version":2,"boot_default":"c1pkg","hotkey":"HOME+BACK","enabled":["c1store","c1pkg"],"cycle":["c1store","c1pkg"],"debounce_ms":3000}
EOF
sync
'
```

迁移注意：

- 旧两态的 `/dev/shm/c1-runtime-target` 位于 tmpfs，**重启即清空**，无需迁移；
  升级后首次开机按上述 `boot_default` 进入。
- 旧版热键行的注释/位置可能与 v2 不同；`c1_ied_ensure_hotkey` 会删除所有含
  `/usr/data/c1/bin/c1-switch` 的旧行并只保留一条托管行，无需手工清理。
- 旧版 `c1-switch` 无 `apply-config` 子命令；新脚本同时兼容无参数轮转与
  `apply-config`。若 launcher 设置页保存后热键未即时生效，手动执行一次
  `/usr/data/c1/bin/c1-switch apply-config`。
- 建议升级后保留 `/usr/data/c1/boot-target` 原文件作为二次兜底：即使 v2 配置
  损坏回退默认值，旧值仍可被读取。
- 回滚：按下方「卸载 / 回退」恢复 `/etc/app_daemon` 与旧 `c1-switch`，并
  `cp /etc/input-event-daemon.conf.c1-pre-v2 /etc/input-event-daemon.conf`；
  `launcher-config.json` 可保留，旧版调度器不读取它。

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
/etc/init.d/S95c1-appstore stop
mount -o remount,rw /
cp /etc/app_daemon.c1-shim /etc/app_daemon
chmod 755 /etc/app_daemon
sync
mount -o remount,ro /
rm -f /usr/data/c1/bin/c1-config.sh /usr/data/c1/bin/c1-switch /storage/c1/switch/c1-switch /etc/init.d/S98c1-switch /etc/init.d/S95c1-appstore
sed -i "/c1-switch/d" /etc/input-event-daemon.conf
sync
'
```

> 若从旧两态版本升级而来（按上文做过 `c1-pre-v2` 备份），回滚时把
> `/etc/app_daemon.c1-pre-v2`、`/usr/data/c1/bin/c1-switch.c1-pre-v2`、
> `/etc/input-event-daemon.conf.c1-pre-v2` 依次覆盖回原名，再重启即可恢复旧行为；
> 仅按上面的通用卸载步骤会退到最初的原厂 shim，而非旧两态脚本。

## 实测证据

见 [`evidence/verification.md`](evidence/verification.md)：含双向切换、冷启动、热键服务自启、根分区只读等真机验证记录（已脱敏）。

## 许可

MIT（见 [`LICENSE`](LICENSE)）。本项目的脚本为独立编写，不复制上游项目代码。
