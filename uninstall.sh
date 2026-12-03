#!/bin/sh
# SPDX-License-Identifier: MIT OR GPL-2.0-only
# Copyright (c) 2026 caddaric <https://github.com/caddaric9527>
# netwatch 卸载脚本
#   sh uninstall.sh        保留数据库
#   sh uninstall.sh -p     连同数据库一起删除
set -e

PURGE=0
[ "$1" = "-p" ] && PURGE=1

[ "$(id -u)" = "0" ] || { echo "请用 root 运行"; exit 1; }

if [ -x /etc/init.d/netwatch ]; then
	/etc/init.d/netwatch stop 2>/dev/null || true
	/etc/init.d/netwatch disable 2>/dev/null || true
	rm -f /etc/init.d/netwatch
fi

rm -rf /usr/lib/netwatch
rm -f /etc/config/netwatch

if [ "$PURGE" = "1" ]; then
	rm -rf /etc/netwatch
	echo "已删除数据库 /etc/netwatch"
else
	echo "数据库保留在 /etc/netwatch/netwatch.db（加 -p 参数可一并删除）"
fi

echo "netwatch 已卸载"
