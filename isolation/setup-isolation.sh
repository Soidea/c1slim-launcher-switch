#!/bin/sh
# C1-Slim sandbox isolation setup (run ON DEVICE as root).
# Model:
#   - group `c1app` (GID 1000): members may access /dev/input/* and /dev/epaper_lcd
#   - each app gets its own uid, primary group c1app, and a 0700 private dir
#     (mode 0700 means same-group apps still cannot read each other's data)
#   - capability set is empty when running via `su` (verified CapEff=0)
#
# This is a MEDIUM-strength OS-level isolation:
#   + blocks reading /etc/shadow, SSH keys, /etc/app_daemon
#   + blocks cross-app data access
#   + no capabilities (no ptrace/mount/network admin)
#   - does NOT hide processes (no PID namespace)
#   - does NOT block network (no net namespace)
#   - device-node ownership must be re-applied by mdev at boot (see mdev rules below)
set -e

GROUP=c1app
GID=1000

echo "==> 1. ensure group $GROUP (GID $GID)"
if ! grep -q "^$GROUP:" /etc/group; then
    mount -o remount,rw /
    echo "$GROUP:x:$GID:" >> /etc/group
    sync
fi
grep "^$GROUP:" /etc/group

echo "==> 2. mdev.conf: grant $GROUP access to input + epaper"
# Replace the stock rules (root:root) with root:$GROUP. Use first-match semantics:
# edit the existing lines in place rather than appending.
mount -o remount,rw /
if grep -q '^input/event\[0-9\]+' /etc/mdev.conf; then
    sed -i "s|^input/event\[0-9\]+.*|input/event[0-9]+\troot:$GROUP\t640|" /etc/mdev.conf
else
    printf 'input/event[0-9]+\troot:%s\t640\n' "$GROUP" >> /etc/mdev.conf
fi
if grep -q '^epaper_lcd' /etc/mdev.conf; then
    sed -i "s|^epaper_lcd.*|epaper_lcd\troot:$GROUP\t660|" /etc/mdev.conf
else
    printf 'epaper_lcd\troot:%s\t660\n' "$GROUP" >> /etc/mdev.conf
fi
sync
grep -E 'input/event|epaper_lcd' /etc/mdev.conf

echo "==> 3. apply device ownership NOW (mdev will do this on boot)"
chown root:$GROUP /dev/input/event0 /dev/input/event1 /dev/epaper_lcd 2>/dev/null || true
chmod 640 /dev/input/event0 /dev/input/event1
chmod 660 /dev/epaper_lcd
ls -l /dev/input/event0 /dev/input/event1 /dev/epaper_lcd

echo "==> 4. create an app user (example: appA) with primary group $GROUP"
# Usage: setup-isolation.sh addapp <name> <uid>
if [ "$1" = "addapp" ] && [ -n "$2" ]; then
    NAME=$2
    UID=${3:-1001}
    mount -o remount,rw /
    if ! grep -q "^$NAME:" /etc/passwd; then
        adduser -D -H -G "$GROUP" -u "$UID" -s /bin/sh "$NAME" 2>/dev/null || \
        echo "$NAME:x:$UID:$GID::/home/$NAME:/bin/sh" >> /etc/passwd
    fi
    mkdir -p "/storage/c1/apps/$NAME"
    chown "$NAME:$GROUP" "/storage/c1/apps/$NAME"
    chmod 700 "/storage/c1/apps/$NAME"
    sync
    echo "created app user $NAME (uid $UID, group $GROUP) with private dir"
fi
mount -o remount,ro /
echo "==> DONE"
