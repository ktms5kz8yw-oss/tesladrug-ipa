# TeslaDrug iOS

把 [`ytwddtt/Tesla-drug-private`](https://github.com/ytwddtt/Tesla-drug-private) 那套 Windows 工具搬到 iPhone 上的原生版本。
不是壳、不是网页套壳 —— 引擎、配置编辑、命中记录、看板全部用 Swift 重写，一个工程 `⌘R` 或丢进 TrollStore。

SwiftUI，iOS 17+，零第三方依赖。

---

## 它做的事，和原版一一对应

原版是三层：热点引流 → DNS 劫持 → TLS/HTTP 拦截 → 回一份 `full_self_driving: true` 的配置。iOS 版把中间两层收进 App：

| 原版文件 | iOS 实现 | 说明 |
|---|---|---|
| `app/hotspot.ps1` | 系统个人热点 | 只能你在设置里手动开，App 读状态 |
| `app/dns_sink.py` | `Engine/DNSSink.swift` | UDP 53，把 `*.teslamotors.com` 指到本机，未命中转发上游 |
| `app/fsd_mock.py` | `Engine/MockServer.swift` | TCP 4567，匹配 `/feature_configuration` → 200 + 配置 + `X-Checksum` |
| `app/payload.json` / `payload-16f.json` | `Engine/Payload.swift` | 两套模板，字段和顺序与原版逐条一致 |
| `app/mode.json` | 模式开关 | `reply`（回包）/ `observe`（只记录） |
| `app/web/server.py` | `Remote/` | 反向：App 当控制台去遥控跑在电脑上的原版 8899 |

关键的一条：**原版走的是明文 HTTP 4567，不需要证书、不需要 TLS 终结。**
`fsd_mock.py` 的注释写得很清楚 —— 车机这一段是 `mothership.vn.teslamotors.com:4567` 明文，
所以不用装 mitmproxy CA。这意味着 **iPhone 不需要越狱就能跑 mock 这一半**。

---

## 必须先说清楚的：53 端口

整条链路只有一个地方卡人，就是 DNS。`dns_sink.py` 第 10 行原话："不监听 53 也可以（--port 5353），
车机只能填 IP 不带端口，所以正式用还是 53。"

UDP 53 是特权端口，iOS 内核只允许 root 绑。这决定了三条路：

### 路线 1：路由器 / hosts 劫持（**唯一免 root、TrollStore 直接能用的路**）

不改车机任何东西，让**路由器**把域名指到 iPhone：

1. 车机连家里的 Wi-Fi（不是 iPhone 热点）
2. 路由器上做一条静态解析：`mothership.vn.teslamotors.com` → iPhone 的局域网 IP
   - OpenWrt：`/etc/config/dhcp` 里加 `config domain`，或 dnsmasq 的 `address=/teslamotors.com/<iPhone IP>`
   - 常见家用路由：找「hosts / 域名过滤 / 静态 DNS」入口，没有就刷 OpenWrt
3. iPhone 装本 App，只启动 **HTTP 引擎（4567）**，DNS 那一栏不用管
4. 应答地址填 iPhone 的局域网 IP（App 会自动填 Wi-Fi 地址）

这条路 **完全不需要 root，也不需要越狱**，TrollStore 装上就能用。

### 路线 2：rootful 越狱（iPhone 自己全包）

`palera1n` / `Dopamine` 这类 rootful 越狱拿到 uid 0 之后，App 可以绑 53，全链路在手机上闭环：
iPhone 开热点 → 车机连 → DNS 劫持 + 4567 回包，什么都不用外挂。

> **TrollStore 不在这条路上。** TrollStore 解决的是「签名」问题（CoreTrust 绕过），
> App 依然以 `mobile` 用户运行。绑 53 / 443 的检查是内核里的 `kauth_cred_issuser()`，
> 只看 uid 是不是 0，跟签名方式无关。所以「免签名安装」给不了这个能力 —— 这是内核规则，不是 App 的开关。

App 里 DNS 启动失败时会原样把这句话打在界面上，不会假装在跑。

### 路线 3：只当控制台（引擎在电脑上）

iPhone 不跑引擎，连跑着原版 Tesla-drug 的电脑：`远端` 页填 `电脑IP:8899`，就能开局停代理、切 reply/observe、
推配置、看命中。原版那套 PowerShell + mitmproxy 照旧在电脑上跑。

---

## 还有一个时间问题

这个洞是 2026-11-20 前后公开的，[Not a Tesla App 当天的报道](https://www.notateslaapp.com/news/5052/tesla-fsd-jailbroken-in-china-fix-already-on-the-way)里写着特斯拉**已经在推强制 OTA 修复**。
原仓库 README 自述是「unverified Tesla unlock v14.3.8 in CN region」，只在 **2026.26.200.x** 上被验证过。
你车上的版本如果是 2026.26.200.11 之后的，大概率已经被修掉了 —— 到时候 App 能跑、命中记录也正常，
但车机拿到配置后不一定还认。这不是 App 能决定的。

另外：这套方法**只对已经买过 FSD 的车有效**。它伪造的是"你已付费"的权益位，不是把没买的变成有。

---

## 界面

四个页签：

**引擎** —— 总开关（一键起停 mock + DNS）、两个引擎的端口和状态、链路体检清单（热点在不在、53 绑没绑上、
应答地址对不对、配置体积、有没有命中过）、网络接口与应答 IP、扫网段找车机。

**命中** —— 按命中 / DNS / 擦边筛选，点开看完整字段（客户端 IP、路径、Host、字节数、md5、备注）。

**配置** —— 两套模板一键切换、按语义分组（权益 / 导航 / 区域 / 隐私 / 调试）逐字段开关、
实时显示 compact JSON 的字节数与 md5、复制 / 粘贴导入、应用即生效、一键推到远端。

**远端** —— 连电脑上的 8899，看热点状态、车机识别、代理端口，开局停代理、切模式、推配置、看远端命中与日志。

改任何一个开关都会立刻打给引擎 —— 下一辆车机请求就用新配置。字段顺序跟模板一致，顺序变了 md5 就变。

---

## 用法（路线 1，最省事）

1. 路由器把 `mothership.vn.teslamotors.com`（或整个 `teslamotors.com`）解析到 iPhone 的 IP
2. 打开 App → **引擎** → 确认「应答地址」是 iPhone 的局域网 IP
3. 点「启动引擎」。HTTP 引擎亮绿灯即可，DNS 那一行显示「需要 root」不用管
4. 车机连同一个 Wi-Fi，锁车再解锁，或者把车机 Wi-Fi 断开重连 —— 催它去查配置
5. 回到 App 的**命中**页，看到 `HIT /feature_configuration` 就说明成了

车机大约 **12 小时**才查一次配置，这是原版 README 里写的坑，别指望立刻生效。

---

## 工程结构

```
TeslaDrug/
├── TeslaDrug.xcodeproj/            # 脚本生成，可重建
├── TeslaDrug/
│   ├── TeslaDrugApp.swift
│   ├── Theme.swift
│   ├── Info.plist                  # 本地网络 + 明文 HTTP + audio 后台保活
│   ├── Engine/
│   │   ├── Payload.swift           # 字段模型 + 两套模板 + compact 序列化 + md5
│   │   ├── MockServer.swift        # TCP 4567，手写 HTTP，命中 /feature_configuration 回包
│   │   ├── DNSSink.swift           # UDP 53，A 记录劫持 + 上游转发 + NXDOMAIN
│   │   ├── NetInfo.swift           # 接口 / 热点识别 / 网段扫描找车机
│   │   ├── EngineController.swift  # 总控、记录、体检
│   │   └── BackgroundKeeper.swift  # 静音音频把进程钉在后台
│   ├── Remote/
│   │   ├── RemoteState.swift       # 8899 /api/state 的全字段映射
│   │   └── RemoteModel.swift       # 原版看板客户端
│   └── Views/                      # 四个页签 + 组件
└── tools/
    ├── gen_project.py              # 生成 pbxproj + 共享 scheme
    ├── check_project.py            # pbxproj 自检
    ├── check_swift.py              # 源码结构自检
    └── pack.py                     # 打包
```

改了文件列表就重新生成：

```bash
python3 tools/gen_project.py
python3 tools/check_project.py
python3 tools/check_swift.py
```

---

## 排不通的时候

| 现象 | 先看这里 |
|---|---|
| DNS 启动就报失败 | 53 需要 root。走路线 1 或路线 2，别在 TrollStore 上硬试 |
| 命中页一直是空的 | 路由器劫持生效了吗？在电脑上 `nslookup mothership.vn.teslamotors.com` 看解析到哪 |
| 有 HIT 但车没反应 | 车机版本已经打过修复；或者配置字段和你的固件不匹配，换另一套模板试试 |
| 锁屏后引擎停了 | 后台保活没生效。iOS 设置里确认 App 的后台刷新没被关，重新点一次启动引擎 |
| 连不上远端 8899 | 电脑防火墙放行 8899；`server.py` 默认绑 `127.0.0.1`，要让手机连就得 `--host 0.0.0.0` |
| 车机 IP 扫不到 | 扫描只覆盖当前网段的 /24，且车机休眠时不会响应 |

---

## 最后

原仓库是 MIT，作者在 README 顶部自己标了「unverified」。这套东西的本质是**拦截并伪造厂商服务器下发的功能配置**，
只在自己的车、自己的网络上做才有意义。仓库里那份 mitmproxy CA 私钥是公开的，别在任何真实环境里用它当信任锚。

协议细节全部来自原仓库源码（`fsd_mock.py` / `dns_sink.py` / `web/server.py`），
字段名、路径、checksum 算法都是对着代码逐条抄的，没有一个是猜的。
