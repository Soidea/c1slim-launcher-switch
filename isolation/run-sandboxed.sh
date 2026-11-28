#!/bin/sh
# Run an application under its restricted uid with empty capabilities.
# Usage: run-sandboxed.sh <app-user> <command-string>
#   e.g. run-sandboxed.sh appA "/storage/c1/apps/appA/myapp arg1"
#
# The launcher (root) calls this to start a native app in the sandbox lane.
# BusyBox su takes a single command string via -c; capabilities are dropped
# (verified CapEff=0 on this device).
set -e
APPUSER=$1
CMD=$2
[ -n "$APPUSER" ] && [ -n "$CMD" ] || {
    echo "usage: $0 <app-user> <command-string>" >&2
    exit 64
}
exec su "$APPUSER" -s /bin/sh -c "$CMD"
