# C1-Slim 受限用户隔离方案

## 适用范围

这是**中等强度**的 OS 级隔离，用于"可信原生应用"通道。匿名/普通应用仍应走 wasmi WASM 沙箱。

## 实测能力边界（Linux 5.10.186 裁剪内核）

| 能力 | 状态 | 说明 |
|---|---|---|
| user/pid/net namespace | ❌ | 内核只有 `mnt` namespace |
| seccomp | ❌ | `/proc/sys/kernel/seccomp/` 不存在 |
| Landlock | ❌ | 需 Linux ≥ 5.13 |
| `su <user>` 降权 | ✅ | CapEff 变为 0 |
| 多用户 | ✅ | `/etc/passwd` 可写（remount rw 持久于 p7） |
| 设备节点按组授权 | ✅ | 通过 mdev.conf 规则 |

## 隔离模型

```
root 启动器（唯一持有设备 fd 的管理者）
│
├── c1app 组 (GID 1000)
│   ├── appA (uid 1001, gid 1000) → /storage/c1/apps/appA (0700)
│   ├── appB (uid 1002, gid 1000) → /storage/c1/apps/appB (0700)
│   └── ...
│
└── 每个应用：
    + 可读 /dev/input/*（组 640）、可写 /dev/epaper_lcd（组 660）
    + 可读写自己的 0700 私有目录
    - 读不到 /etc/shadow、SSH key、/etc/app_daemon
    - 读不到其他应用的 0700 目录
    - CapEff = 0（无 ptrace/mount/网络管理）
    - 能看到所有进程（无 PID ns）
    - 能联网（无 net ns）
```

## 部署（设备端）

```sh
# 1. 一次性配置：建组、改 mdev.conf、授权设备节点
adb push isolation/setup-isolation.sh /dev/shm/
adb shell 'sh /dev/shm/setup-isolation.sh'

# 2. 为每个应用建独立 uid + 私有目录
adb shell 'sh /dev/shm/setup-isolation.sh addapp appA 1001'
adb shell 'sh /dev/shm/setup-isolation.sh addapp appB 1002'

# 3. 运行应用
adb shell '/usr/data/c1/bin/run-sandboxed.sh appA "/storage/c1/apps/appA/myapp"'
```

## 启动器集成

启动器应以 root 身份验证应用签名（Ed25519 白名单），对 `trusted` 应用调用 `run-sandboxed.sh <app-user> <cmd>` 启动。签名白名单外的应用一律进 wasmi WASM 沙箱。

## 注意

- mdev.conf 规则在开机时由 mdev 重建设备节点属主，**必须在 rcS 之前生效**（mdev 由 S10mdev 启动）。
- 应用退出后，启动器须重新取得设备 fd 并恢复界面。
- 这是"降低攻击面"而非"安全边界"：无 net/pid namespace 隔离，不能防数据外传或进程窥探。需要强隔离时用 WASM。

## 实测记录（2026-11-28）

| 测试 | 结果 |
|---|---|
| appA 读键盘 / 写屏幕 | ✅ OK |
| appA 读 appB 私有目录 | ❌ DENIED |
| appB 读 appA 私有目录 | ❌ DENIED |
| appA 读 /etc/shadow | ❌ DENIED |
| appA CapEff | `0000000000000000` |
