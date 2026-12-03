#!/bin/sh
# SPDX-License-Identifier: MIT OR GPL-2.0-only
# Copyright (c) 2026 caddaric <https://github.com/caddaric9527>
#
# netwatch 在线一键安装（iStoreOS / OpenWrt）
#
#   wget -qO- https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh
#
# 传参给 install.sh：
#   curl -fsSL ... | sh -s -- --port 9000
#
# 环境变量：
#   NETWATCH_VERSION=1.1.0   指定版本，默认使用本脚本内置版本
#
# 流程：检查 root → 下载 Release 包 → 校验 SHA256 → 解压到临时目录 → 调用 install.sh
set -e

VERSION="${NETWATCH_VERSION:-1.1.0}"
PKG="netwatch-${VERSION}.tar.gz"
BASE="https://github.com/caddaric9527/netwatch/releases/download/v${VERSION}"
WORK="${TMPDIR:-/tmp}/netwatch-install.$$"

say() { printf '%s\n' "$*"; }
die() { printf '!! %s\n' "$*" >&2; exit 1; }

# fetch <url> <输出文件>
fetch() {
	_url="$1"; _out="$2"
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --connect-timeout 15 -o "$_out" "$_url" && return 0
	fi
	if command -v wget >/dev/null 2>&1; then
		wget -q -O "$_out" "$_url" && return 0
	fi
	if command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -O "$_out" "$_url" && return 0
	fi
	return 1
}

[ "$(id -u)" = "0" ] || die "请用 root 运行：su - 后再执行，或 sudo sh"

say "==> netwatch ${VERSION} 在线安装"

mkdir -p "$WORK" || die "无法创建临时目录 $WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM

say "    下载 $PKG"
fetch "${BASE}/${PKG}" "$WORK/$PKG" || die "下载失败，请确认路由器能访问 github.com；离线安装见 README"
[ -s "$WORK/$PKG" ] || die "下载到的文件为空，可能被网络拦截"

if command -v sha256sum >/dev/null 2>&1; then
	if fetch "${BASE}/${PKG}.sha256" "$WORK/$PKG.sha256"; then
		# 部分实现（busybox / MSYS coreutils）会输出前导 \ 或 * 标记，统一去掉
		_want=$(awk '{print $1}' "$WORK/$PKG.sha256" | tr -d '\\*')
		_got=$(sha256sum "$WORK/$PKG" | awk '{print $1}' | tr -d '\\*')
		[ -n "$_want" ] || die "校验文件内容异常"
		[ "$_want" = "$_got" ] || die "SHA256 校验失败（期望 $_want，实际 $_got），已中止"
		say "    SHA256 校验通过"
	else
		say "    ! 校验文件下载失败，跳过校验"
	fi
else
	say "    ! 系统缺少 sha256sum，跳过校验"
fi

say "    解压到 $WORK"
tar -xzf "$WORK/$PKG" -C "$WORK" || die "解压失败，安装包可能不完整"
SRC="$WORK/netwatch-${VERSION}"
[ -f "$SRC/install.sh" ] || die "安装包结构异常，缺少 install.sh"

cd "$SRC"
say "==> 运行 install.sh"
# 不能用 exec：exec 会替换掉当前进程，EXIT trap 失效，临时目录就留在 /tmp 里了
# shellcheck disable=SC2086
sh install.sh $NETWATCH_ARGS "$@"
