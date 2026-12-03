#!/bin/sh
# SPDX-License-Identifier: MIT OR GPL-2.0-only
# Copyright (c) 2026 caddaric <https://github.com/caddaric9527>
# netwatch 一键安装（iStoreOS / OpenWrt）
# 用法：
#   sh install.sh                 # 默认端口 8765
#   sh install.sh --port 9000     # 指定端口
#   sh install.sh --mock          # 演示数据模式
#   sh install.sh --auth admin:pass   # 开启 HTTP Basic 认证
set -e

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST=/usr/lib/netwatch
INIT=/etc/init.d/netwatch
CONF=/etc/config/netwatch
PORT=8765
MOCK=0
AUTH_USER=""
AUTH_PASS=""

while [ $# -gt 0 ]; do
	case "$1" in
		--port) PORT="$2"; shift 2 ;;
		--mock) MOCK=1; shift ;;
		--auth) AUTH_USER="${2%%:*}"; AUTH_PASS="${2#*:}"; shift 2 ;;
		-h|--help) sed -n '5,9p' "$0"; exit 0 ;;
		*) echo "未知参数：$1"; exit 1 ;;
	esac
done

[ "$(id -u)" = "0" ] || { echo "请用 root 运行"; exit 1; }

echo "==> 检查 Python 运行环境"
if ! command -v python3 >/dev/null 2>&1; then
	echo "    安装 python3 …"
	opkg update >/dev/null 2>&1 || true
	opkg install python3-light python3-sqlite3 >/dev/null 2>&1 || {
		echo "!! 安装 python3 失败，请手动执行：opkg update && opkg install python3-light python3-sqlite3"
		exit 1
	}
fi
python3 -c "import sqlite3" 2>/dev/null || {
	echo "    补装 python3-sqlite3 …"
	opkg install python3-sqlite3 >/dev/null 2>&1 || true
	python3 -c "import sqlite3" 2>/dev/null || { echo "!! 缺少 sqlite3 模块"; exit 1; }
}
echo "    OK: $(python3 -V 2>&1)"

echo "==> 安装文件到 $DEST"
mkdir -p "$DEST"
rm -rf "$DEST/web"
cp -f "$SRC/netwatch.py" "$DEST/netwatch.py"
cp -r "$SRC/web" "$DEST/web"
chmod 755 "$DEST/netwatch.py"
# 许可证随程序一并安装（GPL-2.0 要求分发时附带许可全文）
for f in LICENSING.md LICENSE-MIT LICENSE-GPL-2.0; do
	[ -f "$SRC/$f" ] && cp -f "$SRC/$f" "$DEST/$f"
done

echo "==> 安装服务脚本"
cp -f "$SRC/etc/netwatch.init" "$INIT"
chmod 755 "$INIT"

if [ -f "$CONF" ]; then
	echo "==> 保留已有配置 $CONF"
	uci set netwatch.main.port="$PORT"
else
	echo "==> 写入默认配置 $CONF"
	cp -f "$SRC/etc/netwatch.config" "$CONF"
	uci set netwatch.main.port="$PORT"
fi
uci set netwatch.main.mock="$MOCK"
if [ -n "$AUTH_USER" ]; then
	uci set netwatch.main.user="$AUTH_USER"
	uci set netwatch.main.password="$AUTH_PASS"
fi
uci commit netwatch

mkdir -p /etc/netwatch

echo "==> 启动服务"
"$INIT" enable
"$INIT" restart
sleep 2

LANIP="$(uci -q get network.lan.ipaddr || true)"
[ -n "$LANIP" ] || LANIP="$(ip -4 addr show br-lan 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -n1)"
[ -n "$LANIP" ] || LANIP="<路由器IP>"

if command -v curl >/dev/null 2>&1; then
	if curl -fsS "http://127.0.0.1:${PORT}/api/health" >/dev/null 2>&1; then
		echo "    OK: 服务已响应"
	else
		echo "!! 服务未响应，请检查日志：logread -e netwatch"
	fi
fi

cat <<EOF

============================================
 netwatch 安装完成
 访问地址 : http://${LANIP}:${PORT}
 数据库   : /etc/netwatch/netwatch.db
 配置文件 : ${CONF}

 查看状态 : /etc/init.d/netwatch status
 查看日志 : logread -e netwatch
 修改端口 : uci set netwatch.main.port=${PORT} && uci commit netwatch && /etc/init.d/netwatch restart
============================================
EOF
