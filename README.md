# netwatch

iStoreOS / OpenWrt 上的**设备连接与断开时间记录**工具。

只做一件事：谁在什么时间连上、什么时间断开、在线多久。不采集任何流量数据。

单文件 Python 服务 + 内置 Web 界面，无需 LuCI 插件、无需外部数据库、无 CDN 依赖，断网环境照常使用。

![界面预览](docs/screenshot.png)

```
┌─────────────┐  iw station dump  ┌──────────┐  SQLite   ┌───────────┐
│  wlan0/1    │──────────────────▶│          │──────────▶│  devices  │
├─────────────┤  dhcp.leases      │ Collector│           │  sessions │
│  br-lan     │──────────────────▶│          │           └─────┬─────┘
└─────────────┘  ip neigh         └──────────┘                 │
                                        HTTP API (8765) ◀──────┘
                                              │
                                        Web 界面（单页）
```

## 功能

- **连接 / 断开事件**：记录每台设备每次上线、下线的时间点
- **在线时长**：本次在线已持续多久、历史每次连接持续多久
- **会话历史**：按设备查看全部连接记录，含起止时间与时长
- **实时在线状态**：设备是否在线、接入方式（无线 / 有线）、无线信号强度、当前 IP
- **今日概览**：今日上线次数、下线次数、新增设备数
- **设备别名**：给 MAC 起中文名（如「客厅电视」），重启后保留
- **自动清理**：会话记录默认保留 90 天

## 环境要求

| 项目 | 要求 |
|---|---|
| 系统 | iStoreOS / OpenWrt 21.02+（opkg 与 apk 两种包管理器都支持） |
| 运行时 | `python3-light`、`python3-sqlite3`、`python3-email`、`python3-urllib` |
| 内存占用 | 常驻约 15 MB |
| 磁盘占用 | 30 台设备约 1 MB/月（纯时间记录，体积很小） |

安装脚本会自动识别包管理器补齐依赖，并以实际 `import` 通过作为判断标准（只要解释器能跑起来但缺 `sqlite3`，会自动补装缺失模块）。

> **Python 包不用手动挑**：OpenWrt 把 `sqlite3`、`email`、`urllib` 从 `python3-light` 里拆成了独立包，`http.server` 依赖 `email`，所以四个包缺一不可。装完 `python3-light` 却没装 `python3-email` 时，服务会在启动时报 `ModuleNotFoundError: No module named 'email'`。

## 安装

### 一键安装（路由器能上外网）

```sh
wget -qO- https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh
```

没有 `wget` 用 `curl`：

```sh
curl -fsSL https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh
```

`get.sh` 会依次做：检查 root → 下载最新 Release 包 → 校验 SHA256 → 解压到 `/tmp` → 调用 `install.sh` → 清理临时文件。任何一步失败都会立刻中止，不会留下半装状态。

装到非默认端口，参数透传给 `install.sh`：

```sh
curl -fsSL https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | sh -s -- --port 9000
```

指定版本（默认拉取最新 Release，一般用不到）：

```sh
curl -fsSL https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | NETWATCH_VERSION=1.1.6 sh
```

> 一键安装的实质是执行远端脚本。介意的话可以先看一眼再跑：
> `wget -qO- https://raw.githubusercontent.com/caddaric9527/netwatch/main/get.sh | less`，
> 或者用下面的离线方式，配合 Release 页里的 SHA256 自行校验。

### 离线安装

把 `netwatch` 目录整个上传到路由器（如 `/tmp/netwatch`），然后：

```sh
cd /tmp/netwatch
sh install.sh
```

也可以下载 Release 包再传上去：

```sh
cd /tmp
wget -O netwatch.tar.gz https://github.com/caddaric9527/netwatch/releases/latest/download/netwatch.tar.gz
tar -xzf netwatch.tar.gz && cd netwatch
sh install.sh
```

Release 附件固定命名为 `netwatch.tar.gz`，所以上面这条链接永远指向最新版，不需要知道版本号。想装指定版本就换掉 `latest` 那一段：

```sh
wget -O netwatch.tar.gz https://github.com/caddaric9527/netwatch/releases/download/v1.1.6/netwatch.tar.gz
```

安装完成后浏览器打开 `http://<路由器IP>:8765`。

常用变体：

```sh
sh install.sh --port 9000          # 更换端口
sh install.sh --auth admin:123456  # 开启 HTTP Basic 认证
sh install.sh --mock               # 用模拟数据预览界面效果
```

## 配置

配置走 UCI，改完 `uci commit` 后重启服务生效：

```sh
uci set netwatch.main.port=8765          # 监听端口
uci set netwatch.main.lan='br-lan'       # LAN 网桥名
uci set netwatch.main.interval=10        # 采集周期（秒）
uci set netwatch.main.offline_grace=30   # 离线判定宽限（秒）
uci set netwatch.main.user='admin'       # 可选认证
uci set netwatch.main.password='pass'
uci commit netwatch
/etc/init.d/netwatch restart
```

运维命令：

```sh
/etc/init.d/netwatch status     # 运行状态
logread -e netwatch             # 查看上下线日志
sqlite3 /etc/netwatch/netwatch.db '.tables'
```

卸载：`sh uninstall.sh`（保留数据），`sh uninstall.sh -p`（连数据一起删）。

## HTTP API

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/summary` | 在线数、今日上/下线次数、新增设备数 |
| GET | `/api/devices` | 设备列表（在线状态、接入方式、会话时长） |
| GET | `/api/events?limit=60` | 上下线事件流 |
| GET | `/api/sessions?mac=` | 单设备连接历史 |
| POST | `/api/alias` | `{"mac":"..","alias":"客厅电视"}` |
| POST | `/api/forget` | `{"mac":".."}` 删除该设备全部记录 |

## 工作原理

- **无线设备**：每 `interval` 秒执行 `iw dev <if> station dump`，客户端出现在列表里即判在线；消失超过 `offline_grace` 秒判离线。同时读取该输出里的 `signal` 字段用于展示信号强度，**不读取任何字节计数**。
- **有线设备**：读取 dnsmasq 的 `/tmp/dhcp.leases` 并交叉校验 `ip neigh` 的 ARP 状态判定在线。
- **会话**：一次「上线 → 下线」记一条 session。设备在宽限期内重新出现（如 Wi-Fi 漫游）不会断开重建，避免产生碎片记录。
- **进程重启**：未关闭的会话会被接管，不会把同一段在线拆成两条。

## 故障排查

### `opkg: not found`

iStoreOS / OpenWrt **25.12 起包管理器从 opkg 换成了 apk**（跟随上游迁移），24.10 及更早仍是 opkg。判断方法：

```sh
grep DISTRIB_RELEASE /etc/openwrt_release
```

| 输出 | 系统线 | 装包命令 |
|---|---|---|
| `24.10.x` / `23.05.x` / `22.03.x` | opkg | `opkg update && opkg install …` |
| `25.12.x` 及以后 | apk | `apk update && apk add …` |

1.1.3 起的安装脚本会自动判断，不需要手动选。手动装依赖如下：

```sh
opkg update && opkg install python3-light python3-sqlite3 python3-email python3-urllib  # 24.10 及更早
apk  update && apk  add     python3-light python3-sqlite3 python3-email python3-urllib  # 25.12 及以后
```

### 依赖装不上

`install.sh` 失败时会打印一段「环境诊断」（固件版本、包管理器、python3 路径、PATH）和包管理器最近 12 行输出，可直接贴出来定位。完整日志在 `/tmp/netwatch-install.log`。

系统里既没有 opkg 也没有 apk 的精简固件，可走 LuCI「系统 → 软件包」或 iStore 商店搜索 `python3` 安装，装完再跑一次 `sh install.sh`。

### 启动时报 `Command failed: Not found`

这是 `rc.common` 在服务**尚未运行时执行 stop** 触发的 procd 报错（ubus 返回 `NOT_FOUND`），属于良性提示，服务本身通常已经起来了——OpenClash 等插件在 25.12 上也有同样现象。

1.1.4 起的安装脚本不再依赖 init 脚本的退出码：先收掉旧进程，再 `start`，并以**进程是否真的存在**为判断依据。手动确认：

```sh
/etc/init.d/netwatch status
wget -qO- http://127.0.0.1:8765/api/health
```

### procd 报 `in a crash loop`，崩在 `ThreadingHTTPServer((HOST, PORT), Handler)`

这一行是 `main()` 里唯一会抛异常的语句，两种原因：

**1. `LookupError: unknown encoding: idna`（OpenWrt 精简 Python 特有）**

`http.server.HTTPServer.server_bind()` 末尾要算 `socket.getfqdn(host)`，`getfqdn("0.0.0.0")` 会把主机名交给 `socket.gethostbyaddr()`，而 CPython 用 `idna` codec 解析这个参数。OpenWrt 的 `python3-light` 把 `encodings.idna` 拆了出去，于是直接 `LookupError` —— 它**不是** `OSError`，`getfqdn` 内部的 `except error` 也抓不到，所以和端口、和 DNS 配置都无关。

1.1.6 起 `NetwatchHTTPServer` 自己实现了 `server_bind()`，不再调用 `getfqdn`，不需要额外装包。确认是不是这个原因：

```sh
python3 /usr/lib/netwatch/netwatch.py            # 前台跑一次，Ctrl-C 退出，能直接看到异常
python3 -c "import socket; print(socket.getfqdn('0.0.0.0'))"
```

第二行若报 `LookupError: unknown encoding: idna` 即是此问题（升级到 1.1.6 即可；急着用也可以 `apk add python3-codecs` / `opkg install python3-codecs` 补上 codec，但没必要）。

**2. 端口被别的进程占用（`OSError: [Errno 98] Address already in use`）**

崩溃或换版本留下的孤儿进程 procd 不认领，`restart` 杀不掉，新实例抢不到端口。1.1.5 起安装脚本会先清理残留进程；端口仍被别的程序占着就自动改用下一个空闲端口并写回 UCI。

手动排查占用者（路由器上没有 lsof）：

```sh
netstat -lntp 2>/dev/null | grep 8765
ps w | grep [n]etwatch
grep -n ":223D " /proc/net/tcp          # 8765 = 0x223D，状态 0A = LISTEN
```

确认后二选一：`kill` 掉占用进程，或者换端口：

```sh
uci set netwatch.main.port=8766 && uci commit netwatch && /etc/init.d/netwatch restart
```

> 1.1.5 之前遇到这类崩溃，`logread -e netwatch` 会只留下 `File "...netwatch.py"` 而没有异常原因——procd 把 stdout 记成 `python3[pid]`，过滤器把不含 `netwatch` 的行（包括 `OSError:`/`LookupError:` 那行）全丢了。1.1.5 起每行日志都带 `[netwatch]` 前缀。

### 服务起不来

```sh
/etc/init.d/netwatch status
logread -e netwatch
```

常见原因是解释了路径变化（重装 Python、换固件）。服务脚本优先用 `uci get netwatch.main.python` 记录的路径，失效时回退到 PATH 中的 `python3`；也可手动指定：

```sh
uci set netwatch.main.python=/usr/bin/python3.11
uci commit netwatch && /etc/init.d/netwatch restart
```

## 说明

1. 时间精度为采集周期（默认 10 秒），断开时间最多滞后一个宽限期 + 一个周期。
2. 设备首次被发现时记录 `first_seen`，此前的历史无法补记。
3. 停机期间（重启、断电）的上下线事件无法补记；重启后仍在线且在会话表中的设备会延续为同一会话。
4. 从 1.0（含流量统计）升级时，数据库会自动迁移，`samples` 表与流量字段被丢弃，设备、别名、会话历史保留。
5. 从 1.1.2 及更早升级不用改配置：新增的 `netwatch.main.python` 选项由安装脚本写入，旧配置缺这一项时服务会自动回退到 PATH 中的 `python3`。

## 目录结构

```
netwatch/
├── netwatch.py          # 服务主程序（采集 + 存储 + API）
├── web/index.html       # 单页前端
├── etc/netwatch.init    # procd 服务脚本 → /etc/init.d/netwatch
├── etc/netwatch.config  # 默认配置 → /etc/config/netwatch
├── docs/                # 界面截图
├── install.sh
├── uninstall.sh
├── get.sh               # 在线一键安装引导脚本
├── LICENSING.md         # 双许可说明（MIT 或 GPL-2.0，二选一）
├── LICENSE-MIT          # MIT 全文
├── LICENSE-GPL-2.0      # GPL-2.0 全文
└── .github/workflows/   # release.yml：打标签自动发版
```

运行时目录：`/usr/lib/netwatch`（程序）、`/etc/netwatch/netwatch.db`（数据）。

## 许可证

本项目**双许可**，你可任选其一：

| 许可 | 适用场景 |
|---|---|
| [MIT](LICENSE-MIT) | 想最省事：自由修改、商用、闭源分发，只需保留版权声明 |
| [GPL-2.0](LICENSE-GPL-2.0) | 要把它并进 GPL 作品（如 OpenWrt / iStoreOS 固件镜像）一起分发 |

SPDX 标识：`MIT OR GPL-2.0-only`。注意这是**二选一**，不是两个许可同时生效——它们的条款互相冲突，同一份副本只能由一个许可约束。详见 [LICENSING.md](LICENSING.md)。

## 发版（维护者）

发布由 GitHub Actions 自动完成，不要手动传附件：

```sh
# 1. 改版本号（唯一需要手改的地方）
sed -i 's/^VERSION = ".*"/VERSION = "1.2.0"/' netwatch.py
git commit -am "chore(release): v1.2.0"
git push origin main

# 2. 打附注标签并推送，触发发版
git tag -a v1.2.0 -m "netwatch v1.2.0

这里写发布说明，会原样成为 Release 正文。"
git push origin v1.2.0
```

workflow 会依次做：

1. 校验标签与 `netwatch.py` 里的 `VERSION` 一致（不一致直接失败，避免发出错版本）
2. Python / shell 语法检查 + mock 数据源冒烟测试
3. `git archive` 打包为 `netwatch.tar.gz`（顶层目录 `netwatch/`，LF 换行，产物可复现）
4. 校验包内关键文件齐全，生成 `netwatch.tar.gz.sha256`
5. 用标签注释作正文，追加校验和，创建 Release 并上传两个附件

注意事项：

- 附件名**必须**保持 `netwatch.tar.gz`，`get.sh` 依赖 `releases/latest/download/netwatch.tar.gz` 这个固定路径
- 想只验证构建不发布，可在 Actions 页面手动触发一次（`workflow_dispatch`），此时跳过版本比对与发布
- 标签注释即发布说明，写清楚改了什么
