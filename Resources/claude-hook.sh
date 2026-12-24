#!/bin/sh
# 把 Claude Code 的事件交给 Brim 显示。只读不干预；Brim 没在运行时直接退出。
D="$HOME/Library/Application Support/Xiaodao/claude-events"
[ -d "$D" ] && pgrep -xq Xiaodao || exit 0
umask 077
T=$(mktemp "$D/.XXXXXXXXXX") || exit 0
{ printf '%s\n' "${__CFBundleIdentifier:-}"; cat; } > "$T"
mv "$T" "$D/$(basename "$T" | cut -c2-).event"
exit 0
