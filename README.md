# netwatch

**iStoreOS / OpenWrt 上的设备连接与断开时间记录工具。**

谁在什么时间连上、什么时间断开、在线多久 —— 只记这些，**不采集任何流量数据**。

单文件 Python 服务 + 内置 Web 界面：无需 LuCI 插件、无需外部数据库、无 CDN 依赖，断网环境照常使用。

[![release](https://img.shields.io/github/v/release/caddaric9527/netwatch?style=flat-square&color=38bdf8)](https://github.com/caddaric9527/netwatch/releases)
[![license](https://img.shields.io/badge/license-MIT%20OR%20GPL--2.0-blue?style=flat-square)](LICENSING.md)
[![platform](https://img.shields.io/badge/platform-OpenWrt%20%7C%20iStoreOS-00a0e9?style=flat-square)](#环境要求)
[![python](https://img.shields.io/badge/python-3.7%2B-3776ab?style=flat-square&logo=python&logoColor=white)](#环境要求)

<p align="center">
  <img src="docs/screenshot.png" width="900" alt="netwatch 主界面：左侧设备列表，右侧上下线事件流">
</p>

---

## 目录

- [特性](#特性)
- [快速开始](#快速开始)
- [环境要求](#环境要求)
- [配置](#配置)
- [HTTP API](#http-api)
- [工作原理](#工作原理)
- [故障排查](#故障排查)
- [已知限制](#已知限制)
- [目录结构](#目录结构)
- [许可证](#许可证)
- [发版（维护者）](#发版维护者)

## 特性

| | |
|---|---|
| **连接 / 断开事件** | 记录每台设备每次上线、下线的时间点，形成完整事件流 |
| **在线时长** | 本次已在线多久，历史每次连接又持续了多久 |
| **会话历史** | 按设备查看全部连接记录，含起止时间与时长 |
| **实时状态** | 是否在线、接入方式（无线 / 有线）、无线信号强度、当前 IP |
| **今日概览** | 今日上线次数、下线次数、新增设备数 |
| **设备别名** | 给 MAC 起中文名（如「客厅电视」），重启后保留 |
| **自动清理** | 会话记录默认保留 90 天，到期自动删除 |

界面为单页应用：左侧设备列表（搜索 MAC / IP / 名称），右侧按时间倒序的上下线事件流，前端每 5 秒拉一次数据。

<details>
<summary>设备详情页截图</summary>

<p align="center">
  <img src="docs/device-detail.png" width="760" alt="设备详情：连接历史与会话时长">
</p>

</details>

## 快速开始

### 一键安装（路由器能上外网）

```sh
wget -qO- https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh
```

没有 `wget` 就用 `curl`：

```sh
curl -fsSL https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh
```

`get.sh` 依次执行：检查 root → 下载最新 Release 包 → 校验 SHA256 → 解压到 `/tmp` → 调用 `install.sh` → 清理临时目录。任何一步失败都会立刻中止，不会留下半装状态。

装完浏览器打开 `http://<路由器IP>:8765`（默认端口 8765）。

**参数透传**（写在 `sh -s --` 之后，下面用 `$GET` 指代上面的地址）：

```sh
GET=https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh

curl -fsSL $GET | sh -s -- --port 9000               # 换端口
curl -fsSL $GET | sh -s -- --auth admin:123456       # 开启 HTTP Basic 认证
curl -fsSL $GET | sh -s -- --mock                    # 模拟数据预览界面
```

**指定版本**（默认拉最新 Release，一般用不到）：

```sh
curl -fsSL $GET | NETWATCH_VERSION=1.0.1 sh
```

> 一键安装的实质是执行远端脚本。介意的话可以先看一眼再跑：
> `wget -qO- https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | less`，
> 或者走下面的离线方式，配合 Release 页里的 SHA256 自行校验。

### 离线安装

把仓库目录整个传到路由器（如 `/tmp/netwatch`），然后：

```sh
cd /tmp/netwatch
sh install.sh
```

或者先下载 Release 包再传上去：

```sh
cd /tmp
wget -O netwatch.tar.gz https://github.com/caddaric9527/netwatch/releases/latest/download/netwatch.tar.gz
tar -xzf netwatch.tar.gz && cd netwatch
sh install.sh
```

附件名固定为 `netwatch.tar.gz`，所以 `releases/latest/download/...` 这条链接永远指向最新版，不必知道版本号。要装指定版本就替换路径里的 `latest`：

```sh
wget -O netwatch.tar.gz https://github.com/caddaric9527/netwatch/releases/download/v1.0.1/netwatch.tar.gz
```

### 卸载

```sh
sh uninstall.sh        # 移除程序，保留数据库与配置
sh uninstall.sh -p     # 连数据一起删除
```

## 环境要求

| 项目 | 要求 |
|---|---|
| 系统 | iStoreOS / OpenWrt 21.02+（`opkg` 与 `apk` 两种包管理器都支持） |
| 运行时 | `python3-light`、`python3-sqlite3`、`python3-email`、`python3-urllib` |
| 内存占用 | 常驻约 15 MB |
| 磁盘占用 | 30 台设备约 1 MB / 月（纯时间记录，体积很小） |

安装脚本会自动识别包管理器补齐依赖，并以**真实 `import` 通过**作为判断标准 —— 解释器能跑但缺 `sqlite3`，会自动补装对应模块。

> **四个包缺一不可**：OpenWrt 把 `sqlite3`、`email`、`urllib` 从 `python3-light` 里拆成了独立包，而 `http.server` 依赖 `email`。只装了 `python3-light` 会在启动时报 `ModuleNotFoundError: No module named 'email'`。

## 配置

配置走 UCI，改完 `uci commit` 再重启服务生效：

| 选项 | 默认值 | 说明 |
|---|---|---|
| `netwatch.main.enabled` | `1` | 是否启用（`0` 时不启动服务） |
| `netwatch.main.port` | `8765` | Web 与 API 监听端口 |
| `netwatch.main.host` | `0.0.0.0` | 监听地址，只想内网访问可留默认 |
| `netwatch.main.lan` | `br-lan` | LAN 网桥名（iStoreOS 默认 `br-lan`） |
| `netwatch.main.interval` | `10` | 采集周期（秒），最小 3 |
| `netwatch.main.offline_grace` | `60` | 离线判定宽限（秒），避免漫游抖动误判 |
| `netwatch.main.user` | 空 | HTTP Basic 用户名，留空不启用认证 |
| `netwatch.main.password` | 空 | HTTP Basic 密码 |
| `netwatch.main.mock` | `0` | `1` = 使用模拟数据（调试用） |
| `netwatch.main.python` | `/usr/bin/python3` | 解释器路径，由 `install.sh` 写入；失效时回退到 PATH 中的 `python3` |

```sh
uci set netwatch.main.port=9000
uci set netwatch.main.offline_grace=120
uci commit netwatch
/etc/init.d/netwatch restart
```

**运维命令**

```sh
/etc/init.d/netwatch status                 # 运行状态
/etc/init.d/netwatch restart                # 重启
logread -e netwatch                         # 查看上下线日志
wget -qO- http://127.0.0.1:8765/api/health  # 健康检查
sqlite3 /etc/netwatch/netwatch.db '.tables' # 直接看库（需装 sqlite3-cli）
```

## HTTP API

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/health` | 版本、是否 mock、采集周期；用于健康检查 |
| GET | `/api/summary` | 在线数、今日上/下线次数、新增设备数 |
| GET | `/api/devices` | 设备列表（在线状态、接入方式、会话时长） |
| GET | `/api/events?limit=60` | 上下线事件流 |
| GET | `/api/sessions?mac=` | 单设备连接历史 |
| POST | `/api/alias` | `{"mac":"..","alias":"客厅电视"}` 设置别名 |
| POST | `/api/forget` | `{"mac":".."}` 删除该设备全部记录 |

开启认证后所有请求需带 `Authorization: Basic ...`（`/api/health` 同样受保护）。

## 工作原理

```
┌─────────────┐  iw station dump  ┌───────────┐  SQLite   ┌───────────┐
│  wlan0/1    │──────────────────▶│           │──────────▶│  devices  │
├─────────────┤  dhcp.leases      │ Collector │           │  sessions │
│  br-lan     │──────────────────▶│           │           └─────┬─────┘
└─────────────┘  ip neigh         └───────────┘                 │
                                        HTTP API (8765) ◀───────┘
                                              │
                                        Web 界面（单页）
```

- **无线设备**：每 `interval` 秒执行 `iw dev <if> station dump`，客户端出现在列表里即判在线；消失超过 `offline_grace` 秒判离线。同时读取输出里的 `signal` 字段用于展示信号强度，**不读取任何字节计数**。
- **有线设备**：读取 dnsmasq 的 `/tmp/dhcp.leases`，并交叉校验 `ip neigh` 的 ARP 状态判定在线。
- **会话**：一次「上线 → 下线」记一条 session。设备在宽限期内重新出现（如 Wi-Fi 漫游）不会断开重建，避免产生碎片记录。
- **进程重启**：未关闭的会话会被接管，不会把同一段在线拆成两条。

## 故障排查

先看这张速查表，再往下找对应小节：

| 现象 | 原因 | 处理 |
|---|---|---|
| `opkg: not found` | 25.12 起包管理器换成 `apk` | 脚本会自动判断；手动见 [下方](#opkg-not-found) |
| `ModuleNotFoundError: No module named 'email'` | 少装拆分包 | 补 `python3-email` 等四个包 |
| `Command failed: Not found` | `rc.common` 在服务未运行时执行 stop | 良性提示，服务通常在跑 |
| `in a crash loop` + `LookupError: unknown encoding: idna` | 精简 Python 缺 `encodings.idna` | 用最新版（已绕开） |
| `in a crash loop` + `Errno 98` | 端口被别的进程占用 | 杀掉占用者或换端口 |
| 页面打不开、进程却在 | 解释器路径失效 | `uci set netwatch.main.python=...` |

### `opkg: not found`

iStoreOS / OpenWrt **25.12 起包管理器从 `opkg` 换成了 `apk`**（跟随上游迁移），24.10 及更早仍是 `opkg`。先确认系统线：

```sh
grep DISTRIB_RELEASE /etc/openwrt_release
```

| 输出 | 系统线 | 装包命令 |
|---|---|---|
| `24.10.x` / `23.05.x` / `22.03.x` | opkg | `opkg update && opkg install …` |
| `25.12.x` 及以后 | apk | `apk update && apk add …` |

安装脚本会自动判断，不需要手动选。手动装依赖：

```sh
opkg update && opkg install python3-light python3-sqlite3 python3-email python3-urllib  # 24.10 及更早
apk  update && apk  add     python3-light python3-sqlite3 python3-email python3-urllib  # 25.12 及以后
```

### 依赖装不上

`install.sh` 失败时会打印一段「环境诊断」（固件版本、包管理器、python3 路径、PATH）和包管理器最近 12 行输出，可直接贴出来定位。完整日志在 `/tmp/netwatch-install.log`。

系统里既没有 `opkg` 也没有 `apk` 的精简固件，可走 LuCI「系统 → 软件包」或 iStore 商店搜索 `python3` 安装，装完再跑一次 `sh install.sh`。

### 启动时报 `Command failed: Not found`

这是 `rc.common` 在服务**尚未运行时执行 stop** 触发的 procd 报错（ubus 返回 `NOT_FOUND`），属于良性提示，服务本身通常已经起来了 —— OpenClash 等插件在 25.12 上也有同样现象。

安装脚本不依赖 init 脚本的退出码：先收掉旧进程，再 `start`，并以**进程是否真的存在**为判断依据。手动确认：

```sh
/etc/init.d/netwatch status
wget -qO- http://127.0.0.1:8765/api/health
```

### `in a crash loop`，崩在 `ThreadingHTTPServer((HOST, PORT), Handler)`

这一行是 `main()` 里唯一会抛异常的语句，两种原因。

**① `LookupError: unknown encoding: idna`（OpenWrt 精简 Python 特有）**

`http.server.HTTPServer.server_bind()` 末尾要算 `socket.getfqdn(host)`，而 `getfqdn("0.0.0.0")` 会把主机名交给 `socket.gethostbyaddr()`，CPython 用 `idna` codec 解析这个参数。OpenWrt 的 `python3-light` 把 `encodings.idna` 拆了出去，于是直接 `LookupError`。

注意它**不是 `OSError`**，`getfqdn` 内部的 `except error` 抓不到，所以和端口、和 DNS 配置都无关，表现就是 bind 阶段崩溃。`NetwatchHTTPServer` 已自行实现 `server_bind()`，不调用 `getfqdn`，因此不需要额外装包。

确认是不是这个原因：

```sh
python3 /usr/lib/netwatch/netwatch.py                       # 前台跑一次，Ctrl-C 退出，直接看异常
python3 -c "import socket; print(socket.getfqdn('0.0.0.0'))" # 报 LookupError 即是
```

急着用也可以 `apk add python3-codecs` / `opkg install python3-codecs` 补上 codec，升级到最新版更省事。

**② 端口被别的进程占用（`OSError: [Errno 98] Address already in use`）**

崩溃或换版本留下的孤儿进程 procd 不认领，`restart` 杀不掉，新实例抢不到端口。安装脚本会先清理残留进程；端口仍被别的程序占着，就自动改用下一个空闲端口并写回 UCI。

手动排查占用者（路由器上通常没有 `lsof`）：

```sh
netstat -lntp 2>/dev/null | grep 8765
ps w | grep [n]etwatch
grep -n ":223D " /proc/net/tcp     # 8765 = 0x223D，状态 0A = LISTEN
```

确认后二选一：`kill` 掉占用进程，或者换端口：

```sh
uci set netwatch.main.port=8766 && uci commit netwatch && /etc/init.d/netwatch restart
```

> 日志每行都带 `[netwatch]` 前缀。procd 把 stdout 记成 `python3[pid]`，
> 不带前缀的话 `logread -e netwatch` 会把 `OSError:` / `LookupError:` 这些
> 不含 `netwatch` 的行过滤掉，只剩没头没尾的堆栈。

### 服务起不来

```sh
/etc/init.d/netwatch status
logread -e netwatch
```

常见原因是解释器路径变化（重装 Python、换固件）。服务脚本优先用 `uci get netwatch.main.python` 记录的路径，失效时回退到 PATH 中的 `python3`；也可手动指定：

```sh
uci set netwatch.main.python=/usr/bin/python3.11
uci commit netwatch && /etc/init.d/netwatch restart
```

## 已知限制

1. **时间精度**等于采集周期（默认 10 秒），断开时间最多滞后「一个宽限期 + 一个周期」（默认 60 + 10 秒）。
2. **无法补记历史**：设备首次被发现时才写 `first_seen`，此前的连接无从得知。
3. **停机期间的上下线无法补记**：重启或断电时发生的连断不会出现在事件流里；重启后仍在线且在会话表中的设备会延续为同一条会话。
4. **旧库自动迁移**：若数据库来自含流量统计的早期构建，首次启动会丢弃 `samples` 表与流量字段，保留设备、别名与会话历史。

## 目录结构

```
netwatch/
├── netwatch.py          # 服务主程序（采集 + 存储 + API）
├── web/index.html       # 单页前端
├── etc/netwatch.init    # procd 服务脚本 → /etc/init.d/netwatch
├── etc/netwatch.config  # 默认配置 → /etc/config/netwatch
├── docs/                # 界面截图
├── install.sh           # 安装
├── uninstall.sh         # 卸载
├── get.sh               # 在线一键安装引导脚本
├── LICENSING.md         # 双许可说明（MIT 或 GPL-2.0，二选一）
├── LICENSE-MIT          # MIT 全文
├── LICENSE-GPL-2.0      # GPL-2.0 全文
└── .github/workflows/   # release.yml：打标签自动发版
```

运行时目录：`/usr/lib/netwatch`（程序）、`/etc/netwatch/netwatch.db`（数据）。

## 许可证

本项目**双许可**，任选其一：

| 许可 | 适用场景 |
|---|---|
| [MIT](LICENSE-MIT) | 想最省事：自由修改、商用、闭源分发，只需保留版权声明 |
| [GPL-2.0](LICENSE-GPL-2.0) | 要把它并进 GPL 作品（如 OpenWrt / iStoreOS 固件镜像）一起分发 |

SPDX 标识：`MIT OR GPL-2.0-only`。

注意这是**二选一**，不是两个许可同时生效 —— 它们的条款互相冲突，同一份副本只能由一个许可约束。详见 [LICENSING.md](LICENSING.md)。

## 发版（维护者）

发布由 GitHub Actions 自动完成，不要手动传附件。

```sh
# 1. 改版本号（唯一需要手改的地方）
sed -i 's/^VERSION = ".*"/VERSION = "1.1.0"/' netwatch.py
git commit -am "chore(release): v1.1.0"
git push origin main

# 2. 打附注标签并推送，触发发版
git tag -a v1.1.0 -m "netwatch v1.1.0

这里写发布说明，会原样成为 Release 正文。"
git push origin v1.1.0
```

workflow 依次执行：

1. 校验标签与 `netwatch.py` 里的 `VERSION` 一致（不一致直接失败，避免发出错版本）
2. Python / shell 语法检查 + mock 数据源冒烟测试
3. `git archive` 打包为 `netwatch.tar.gz`（顶层目录 `netwatch/`，LF 换行，产物可复现）
4. 校验包内关键文件齐全，生成 `netwatch.tar.gz.sha256`
5. 用标签注释作正文、追加校验和，创建 Release 并上传两个附件

注意事项：

- 附件名**必须**保持 `netwatch.tar.gz` —— `get.sh` 依赖 `releases/latest/download/netwatch.tar.gz` 这个固定路径。
- 只想验证构建不发布，可在 Actions 页面手动触发（`workflow_dispatch`），此时跳过版本比对与发布。
- 标签注释即发布说明，写清楚改了什么。
