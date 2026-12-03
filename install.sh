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

# ---------- Python 运行环境 ----------
LOG=/tmp/netwatch-install.log
# netwatch 真正 import 的模块；sqlite3 / email / urllib 在 OpenWrt 上是拆包
PY_MODULES="sqlite3, http.server, urllib.parse, json, threading, subprocess, base64"
PY_PKGS="python3-light python3-sqlite3 python3-email python3-urllib"

# 找一个可用的 python3 解释器（PATH 里叫什么的都有，兜底再扫 /usr/bin）
find_python() {
	for c in python3 python3.13 python3.12 python3.11 python3.10 python3.9 python; do
		p=$(command -v "$c" 2>/dev/null) || continue
		[ -n "$p" ] || continue
		if "$p" -c 'import sys;raise SystemExit(0 if sys.version_info[0]==3 else 1)' 2>/dev/null; then
			echo "$p"
			return 0
		fi
	done
	for p in /usr/bin/python3.* /usr/local/bin/python3.* /opt/bin/python3.*; do
		[ -x "$p" ] || continue
		case "$p" in *-config) continue ;; esac
		if "$p" -c 'import sys;raise SystemExit(0 if sys.version_info[0]==3 else 1)' 2>/dev/null; then
			echo "$p"
			return 0
		fi
	done
	return 1
}

# 包管理器：OpenWrt 25.12 起为 apk，24.10 及更早为 opkg
pkg_mgr() {
	for m in opkg apk apt-get; do
		command -v "$m" >/dev/null 2>&1 && { echo "$m"; return 0; }
	done
	return 1
}

pkg_refresh() {
	command -v "$1" >/dev/null 2>&1 || return 1
	case "$1" in
	opkg)    opkg update >>"$LOG" 2>&1 || true ;;
	apk)     apk update  >>"$LOG" 2>&1 || true ;;
	apt-get) apt-get update >>"$LOG" 2>&1 || true ;;
	*) return 1 ;;
	esac
	return 0
}

# 逐个安装：某个包名在该版本不存在时不影响其余包
pkg_install() {
	mgr="$1"
	shift
	for pkg in "$@"; do
		case "$mgr" in
		opkg)    opkg install "$pkg" >>"$LOG" 2>&1 || true ;;
		apk)     apk add "$pkg"      >>"$LOG" 2>&1 || true ;;
		apt-get) apt-get install -y "$pkg" >>"$LOG" 2>&1 || true ;;
		esac
	done
	return 0
}

# 真正能不能跑，而不是"文件存不存在"
py_ready() {
	if [ -z "$1" ]; then
		return 1
	fi
	"$1" -c "import $PY_MODULES" 2>/dev/null
}

env_diag() {
	echo
	echo "---- 环境诊断 ----"
	if [ -f /etc/openwrt_release ]; then
		( . /etc/openwrt_release 2>/dev/null
		  echo "  固件      : ${DISTRIB_ID:-?} ${DISTRIB_RELEASE:-?} (${DISTRIB_ARCH:-?})" )
	fi
	if [ -f /etc/os-release ]; then
		( . /etc/os-release 2>/dev/null; echo "  os-release: ${PRETTY_NAME:-?}" )
	fi
	echo "  包管理器  : ${MGR:-$(pkg_mgr 2>/dev/null || echo 未找到)}"
	echo "  python3   : ${PY:-$(find_python 2>/dev/null || echo 未找到)}"
	echo "  PATH      : $PATH"
	echo "------------------"
	case "$(pkg_mgr 2>/dev/null)" in
	apk)     echo "手动安装：apk update && apk add $PY_PKGS" ;;
	opkg)    echo "手动安装：opkg update && opkg install $PY_PKGS" ;;
	apt-get) echo "手动安装：apt-get update && apt-get install -y python3" ;;
	*)       echo "系统内没有 opkg / apk，无法自动装包。可在 LuCI「系统 → 软件包」"
	         echo "或 iStore 商店搜 python3 安装，或在能上网的机器上交叉装 ipk/apk" ;;
	esac
}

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
: >"$LOG"
PY=$(find_python || true)
MGR=$(pkg_mgr || true)

if [ -z "$PY" ]; then
	if [ -z "$MGR" ]; then
		echo "!! 未找到 python3，且系统里没有 opkg / apk，无法自动安装"
		env_diag
		exit 1
	fi
	echo "    未找到 python3，使用 $MGR 安装（$PY_PKGS）…"
	pkg_refresh "$MGR"
	pkg_install "$MGR" $PY_PKGS
	PY=$(find_python || true)
	if [ -z "$PY" ]; then
		echo "    精简包未生效，尝试完整 python3 …"
		pkg_install "$MGR" python3
		PY=$(find_python || true)
	fi
	if [ -z "$PY" ]; then
		echo "!! python3 安装失败，包管理器输出（完整日志 $LOG）："
		tail -n 12 "$LOG" 2>/dev/null | sed 's/^/    /'
		env_diag
		exit 1
	fi
fi

# 解释器存在 ≠ 能用：sqlite3 / email / urllib 在 OpenWrt 上是独立包
if ! py_ready "$PY"; then
	echo "    补装 Python 模块 …"
	[ -n "$MGR" ] || MGR=$(pkg_mgr || true)
	if [ -n "$MGR" ]; then
		pkg_refresh "$MGR"
		pkg_install "$MGR" python3-sqlite3 python3-email python3-urllib
	fi
	if ! py_ready "$PY"; then
		if [ -n "$MGR" ]; then
			pkg_install "$MGR" python3
		fi
		PY=$(find_python || true)
	fi
	if ! py_ready "$PY"; then
		echo "!! Python 缺少 netwatch 需要的模块："
		"$PY" -c "import $PY_MODULES" 2>&1 | tail -n 3 | sed 's/^/    /'
		env_diag
		exit 1
	fi
fi
echo "    OK: $PY ($("$PY" -V 2>&1))"

echo "==> 安装文件到 $DEST"
mkdir -p "$DEST"
rm -rf "$DEST/web"
cp -f "$SRC/netwatch.py" "$DEST/netwatch.py"
cp -r "$SRC/web" "$DEST/web"
chmod 755 "$DEST/netwatch.py"
# 许可证随程序一并安装（GPL-2.0 要求分发时附带许可全文）
for f in LICENSING.md LICENSE-MIT LICENSE-GPL-2.0; do
	if [ -f "$SRC/$f" ]; then
		cp -f "$SRC/$f" "$DEST/$f"
	fi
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
# 记下实际解释器路径，避免 python3 不在 /usr/bin 时服务起不来
uci set netwatch.main.python="$PY"
if [ -n "$AUTH_USER" ]; then
	uci set netwatch.main.user="$AUTH_USER"
	uci set netwatch.main.password="$AUTH_PASS"
fi
uci commit netwatch

mkdir -p /etc/netwatch

echo "==> 注册开机自启"
if ! "$INIT" enable >/dev/null 2>&1; then
	echo "    ! enable 失败，可手动执行：$INIT enable"
fi

echo "==> 启动服务"
is_running() {
	if command -v pgrep >/dev/null 2>&1; then
		pgrep -f "$DEST/netwatch.py" >/dev/null 2>&1
	else
		ps 2>/dev/null | grep -v grep | grep -q "netwatch.py"
	fi
}

# 端口是否处于 LISTEN：不依赖 netstat / ss / lsof，直接读 /proc/net/tcp{,6}
port_busy() {
	_hex="$(printf '%04X' "$1" 2>/dev/null)" || return 1
	for _f in /proc/net/tcp /proc/net/tcp6; do
		[ -r "$_f" ] || continue
		if awk -v p=":$_hex" 'NR>1 && $2 ~ p"$" && $4=="0A" {found=1; exit} END{exit !found}' "$_f"; then
			return 0
		fi
	done
	return 1
}

# 谁占着这个端口
port_owner() {
	_hex="$(printf '%04X' "$1" 2>/dev/null)" || return 0
	_inode=""
	for _f in /proc/net/tcp /proc/net/tcp6; do
		[ -r "$_f" ] || continue
		_inode="$(awk -v p=":$_hex" 'NR>1 && $2 ~ p"$" && $4=="0A" {print $10; exit}' "$_f")"
		if [ -n "$_inode" ]; then break; fi
	done
	if [ -z "$_inode" ]; then return 0; fi
	for _fd in /proc/[0-9]*/fd/*; do
		if [ "$(readlink "$_fd" 2>/dev/null)" != "socket:[$_inode]" ]; then continue; fi
		_p="${_fd#/proc/}"
		_p="${_p%%/*}"
		echo "pid ${_p}: $(tr '\0' ' ' < "/proc/${_p}/cmdline" 2>/dev/null)"
		return 0
	done
	return 0
}

# 1) 收掉旧进程。procd 认领的用 stop；崩溃或换版本留下的孤儿进程 procd 不管，
#    它会一直占着端口，导致新实例 bind 失败并进入 crash loop
if is_running; then
	"$INIT" stop >/tmp/netwatch-start.log 2>&1 || true
	i=0
	while [ $i -lt 5 ]; do
		sleep 1
		if ! is_running; then break; fi
		i=$((i + 1))
	done
fi
if is_running; then
	echo "    清理未退出的旧进程"
	for _pid in $(pgrep -f "$DEST/netwatch.py" 2>/dev/null || true); do
		kill -9 "$_pid" 2>/dev/null || true
	done
	sleep 1
fi

# 2) 端口被别的程序占着就换一个，否则 procd 只会无限重启然后报 crash loop
if port_busy "$PORT"; then
	echo "!! 端口 $PORT 已被占用："
	port_owner "$PORT" | sed 's/^/    /'
	np=$((PORT + 1))
	while [ $np -lt $((PORT + 30)) ]; do
		if ! port_busy "$np"; then break; fi
		np=$((np + 1))
	done
	if [ $np -lt $((PORT + 30)) ]; then
		echo "    改用空闲端口 $np（想固定回 $PORT 请先腾出该端口）"
		PORT=$np
		if uci set netwatch.main.port="$PORT"; then
			uci commit netwatch
		fi
	else
		echo "!! $PORT-$((PORT + 29)) 全部被占用，请手动指定：sh install.sh --port <端口>"
		exit 1
	fi
fi

"$INIT" start >/tmp/netwatch-start.log 2>&1 || true
if [ -s /tmp/netwatch-start.log ]; then
	sed 's/^/    /' /tmp/netwatch-start.log
fi

# 退出码不可信，以进程是否真的起来为准
i=0
while [ $i -lt 6 ]; do
	sleep 1
	if is_running; then break; fi
	i=$((i + 1))
done

if is_running; then
	echo "    OK: 进程已启动"
else
	echo "!! 服务未能启动，最近日志："
	logread -e netwatch 2>/dev/null | tail -n 15 | sed 's/^/    /'
	# 老版本没有 [netwatch] 前缀，异常原因那行会被上面的过滤漏掉
	logread 2>/dev/null | grep -E "python3\[|netwatch\.py|Error|error:" | tail -n 15 | sed 's/^/    /'
	echo "    完整日志：logread -e netwatch"
fi

LANIP="$(uci -q get network.lan.ipaddr || true)"
[ -n "$LANIP" ] || LANIP="$(ip -4 addr show br-lan 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -n1)"
[ -n "$LANIP" ] || LANIP="<路由器IP>"

# 精简固件可能既没有 curl 也没有 wget，逐个退化
probe() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsS "$1" >/dev/null 2>&1
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O /dev/null "$1" >/dev/null 2>&1
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -O /dev/null "$1" >/dev/null 2>&1
	else
		return 2
	fi
}

HEALTH=2
if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || command -v uclient-fetch >/dev/null 2>&1; then
	i=0
	while [ $i -lt 6 ]; do
		if probe "http://127.0.0.1:${PORT}/api/health"; then
			HEALTH=0
			break
		fi
		HEALTH=1
		sleep 1
		i=$((i + 1))
	done
fi
case "$HEALTH" in
	0) echo "    OK: HTTP 已响应 http://127.0.0.1:${PORT}/api/health" ;;
	1) echo "!! 进程在跑但 HTTP 无响应，请检查日志：logread -e netwatch"
	   echo "   服务是否真的在监听：netstat -lntp 2>/dev/null | grep ${PORT}" ;;
	2) echo "    (跳过健康检查：系统无 curl / wget / uclient-fetch)" ;;
esac

cat <<EOF

============================================
 netwatch 安装完成
 访问地址 : http://${LANIP}:${PORT}
 Python   : ${PY}
 数据库   : /etc/netwatch/netwatch.db
 配置文件 : ${CONF}

 查看状态 : /etc/init.d/netwatch status
 查看日志 : logread -e netwatch
 修改端口 : uci set netwatch.main.port=${PORT} && uci commit netwatch && /etc/init.d/netwatch restart
============================================
EOF
