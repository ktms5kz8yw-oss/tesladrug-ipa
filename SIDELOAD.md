# 装到 iPhone 上

三种装法。**免签名（TrollStore）能装，但装完之后 DNS 那一半跑不了** —— 原因在下面第 3 节，先看清楚再动手。

---

## 0. 最快拿到 ipa：不用 Mac，也不用证书

工程里已经放好了 GitHub Actions 工作流（`.github/workflows/build-ipa.yml`）：

1. 把这个文件夹推到你的 GitHub 仓库（私有库也行）
2. 仓库页 → **Actions** → 左边选 `build-ipa` → **Run workflow**
3. 等 3-5 分钟，跑完在页面底部 **Artifacts** 下载 `TeslaDrug-ipa`
4. 解压出 `TeslaDrug-unsigned.ipa`，TrollStore 里直接打开

GitHub 的 macOS runner 对公开库免费、对私有库也算在免费额度里。编译时 `CODE_SIGNING_ALLOWED=NO`，
出来的是**未签名 ipa** —— TrollStore 装的时候会自己重签，所以完全不需要证书。

手上有 Mac 的话，一条命令也一样：

```bash
chmod +x tools/build_unsigned_ipa.sh
./tools/build_unsigned_ipa.sh        # → build/out/TeslaDrug-unsigned.ipa
```

---

## 1. TrollStore（免签名，你说的那种）

1. 把工程编译出 `.ipa`（见下），或者用 Mac 上 `⌘R` 直接装
2. TrollStore 里打开 ipa 安装
3. 装完就能用「HTTP 引擎 4567」+ 「配置编辑」+ 「远端看板」

出 ipa：

```bash
export TEAM_ID=ABCDE12345     # 随便一个 Apple ID 的 Team ID，TrollStore 装机不看签名有效性
./tools/build_ipa.sh
```

`build_ipa.sh` 里 `METHOD` 可以留 `development`，TrollStore 会自己重签。

---

## 2. Xcode 直接跑

```bash
open TeslaDrug.xcodeproj
```

Signing 选个 Team，插线 `⌘R`。免费账号 7 天过期，重按一次即可。

调试引擎的时候用这个最方便 —— Xcode 的 console 能看到 `NWListener` 的报错原文。

---

## 3. 为什么 TrollStore 跑不了 DNS

这不是 App 写得不对，是内核的规则：

```
绑端口时内核检查：  if (port < 1024 && !kauth_cred_issuser(cred)) return EACCES;
```

`kauth_cred_issuser()` 只看 **uid 是不是 0**。

- TrollStore 解决的是**签名**问题（CoreTrust 绕过，让未签名 App 能装能跑）
- 它给的 `platform-application` 之类身份改变的是沙箱与 entitlement，**不改变 uid**
- App 仍然是 `mobile` 用户 → 绑 53 一定 EACCES

所以：

| 安装方式 | 4567 HTTP 引擎 | 53 DNS 劫持 | 结论 |
|---|---|---|---|
| TrollStore | ✅ | ❌ | 配合路由器 hosts 劫持可用 |
| 免费签名 / 付费签名 | ✅ | ❌ | 同上 |
| rootful 越狱（palera1n / Dopamine） | ✅ | ✅ | 手机上全链路闭环 |

**TrollStore 用户的最佳路径**：路由器把 `*.teslamotors.com` 指到 iPhone，App 只跑 4567。
这样车机的 DNS 由路由器接管，根本不需要 iPhone 绑 53。README 的「路线 1」有具体配置。

---

## 4. 装完第一次用

1. 路由器把 `mothership.vn.teslamotors.com` 解析到 iPhone 的局域网 IP
2. App → 引擎 → 确认「应答地址」= iPhone 的 IP（自动填）
3. 点「启动引擎」，HTTP 绿灯
4. 车机连同一 Wi-Fi，锁车再解锁催它查配置
5. 命中页出现 `HIT /feature_configuration` = 成了

车机大约 12 小时才查一次，别急。

---

## 5. 常见报错

**`监听 53 失败：... Operation not permitted`**
正常。非 root 绑不了 53。走路线 1。

**`监听 4567 失败：... Address already in use`**
换个端口（App 里有 8080 / 8899 可选），或者别同时开着电脑上的原版。

**切后台几秒就停了**
`UIBackgroundModes: audio` 已经配好，靠一段静音循环音频保活。如果还是被挂起，
去 iOS 设置里看这个 App 的后台刷新有没有被系统关掉，然后重新点一次启动。

**能装但一开就闪退**
`Info.plist` 里的 `NSLocalNetworkUsageDescription` 被系统弹窗拒过一次后不会再问 ——
去 设置 → 隐私与安全性 → 本地网络，把这个 App 打开。
