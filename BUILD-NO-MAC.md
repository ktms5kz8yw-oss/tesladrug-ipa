# 没有 Mac，怎么拿到 ipa

编译 iOS 应用需要 macOS 的 `xcodebuild`。手上没有 Mac，就借一台云 macOS —— GitHub 免费提供，
而且它跑完之后直接给你一个装得上的 ipa。全程网页操作，不用装任何东西。

**不需要**：Mac、开发者账号、99 美元、证书、命令行。

---

## 五步

### 1. 注册 / 登录 GitHub

没账号就 [github.com/signup](https://github.com/signup)，邮箱验证一下，免费。

### 2. 建一个仓库

右上角 **+** → **New repository**
- Repository name：`tesladrug`（随便）
- 选 **Private**（私有，别人看不到）
- 下面的 README / .gitignore 都**不要**勾
- 点 **Create repository**

### 3. 把文件传上去

新仓库页面会有一行 "**uploading an existing file**"，点它。

把 `TeslaDrug-repo.zip` **解压**，然后：

- 打开解压出来的文件夹（里面应该直接能看到 `.github`、`TeslaDrug`、`TeslaDrug.xcodeproj`、`tools`、`README.md`）
- 全选这些内容，**拖进浏览器上传区**

> Mac 的 Finder 默认隐藏 `.github` 这种点开头的文件夹。用 `⌘ + Shift + .` 让它显示出来，不然拖漏了就不会自动编译。
> Windows 上从资源管理器拖就行。

传完往下拉，点绿色 **Commit changes**。

### 4. 允许工作流跑起来

第一次上传后，仓库顶部 **Actions** 标签会显示一句
「Workflows aren't being run on this repository」。
点右边绿色的 **I understand my workflows, go ahead and enable them**。

然后刷新一下，左边会出现 `build-ipa`，右边有一条正在跑的记录（黄色圆点）。
没自动跑就点 `build-ipa` → **Run workflow** → 绿色按钮。

### 5. 下载 ipa

等 3～5 分钟，圆点变绿。点进那次运行，页面最下面 **Artifacts** → 点 `TeslaDrug-ipa` 下载。
解压出来是 `TeslaDrug-unsigned.ipa`。

**TrollStore 里直接打开这个 ipa 就能装。** 它是未签名的，TrollStore 装的时候自己重签，
所以这一整条路都不需要证书。

---

## 装完之后怎么用

1. 打开 App → **引擎** → 「启动引擎」，HTTP 4567 变绿
2. 路由器上把 `mothership.vn.teslamotors.com`（或整个 `teslamotors.com`）解析到 iPhone 的局域网 IP
   - OpenWrt / dnsmasq：`address=/teslamotors.com/192.168.1.50`
   - 普通路由：找「hosts / 静态 DNS / 域名过滤」
3. 车机连同一个 Wi-Fi，锁车再解锁催它去查配置
4. App 的**命中**页出现 `HIT /feature_configuration` = 通了

DNS 那一栏会显示需要 root，不用管它 —— 路由器已经把 DNS 接管了，iPhone 只负责回包。
车机大约 12 小时才查一次配置，别急。

---

## 卡住的时候

**Actions 一直红的（编译失败）**
点进去看日志，最后几行会有 `error:`。把那段发我，我改代码。

**找不到 Artifacts**
Actions 页面要往下滚，Artifacts 在最底部。必须是登录状态才看得到。

**GitHub 打不开 / 太慢**
换 [Codemagic](https://codemagic.io)：注册后连上同一个仓库，选 iOS App，构建配置用仓库里自带的
`codemagic.yaml`（工程里已经放好了），一样出未签名 ipa 的 artifact。

**TrollStore 装的时候报错**
确认下载的是 `TeslaDrug-unsigned.ipa` 而不是 zip；ipa 里面的结构应该是 `Payload/TeslaDrug.app/`。
