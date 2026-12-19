# OhMyTodo

![macOS 26+](https://img.shields.io/badge/macOS-26.0%2B-0A7AFF?style=flat-square&logo=apple)
![iOS 26+](https://img.shields.io/badge/iOS-26.0%2B-0A7AFF?style=flat-square&logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift)
![SwiftUI Liquid Glass](https://img.shields.io/badge/UI-Liquid%20Glass-34C759?style=flat-square)
![License MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

**OhMyTodo** 是一款专为个人日常打造的轻量级原生 **macOS & iOS** 待办应用——**打开即写、自然语言设期、角标醒目、到点提醒**，采用 **macOS 26 / iOS 26 原生 Liquid Glass** 设计，并支持基于 **iCloud 共享容器** 的 Mac 与 iPhone 实时无冲突同步。

> A minimalist, native macOS 26 & iOS 26 (Liquid Glass) Todo app built with Swift 6 & SwiftUI — featuring natural-language quick capture, custom groups, due-date badges, interactive system notifications, full typography & theme customization, and conflict-free iCloud sync.

---

## 核心特性

- **双语界面**：在 Mac、iPhone 或 iPad 的设置顶部选择跟随系统、简体中文或 English。每台设备独立保存语言，待办和分组内容按原文同步。两种语言下都能输入「明天下午 3 点交设计稿」「Send the draft tomorrow at 3 PM」或「Stretch in 20 minutes」。
- **极速增删改查与自然语言识别**：支持「明天 14:30 开会」「今晚 8点 复盘」「1小时后 喝水」等时间识别；输入回车创建、单击勾选完成、macOS 双击行内改名（iOS 轻点编辑）、删除后 4 秒内可一键撤销。
- **自定义分组与双模式视图**：支持创建彩色待办分组、按分组筛选，以及在「按时间」与「按分组」两种组织模式间切换，分组随待办一起同步。
- **设期即提醒，拒绝红点焦虑**：
  - 未设日期的普通备忘**不弹窗、不计入角标**。
  - 输入栏下方提供「1 小时后 / 今天 18:00（或今晚 21:00 / 明天 18:00）/ 明天 09:00 / 自定义...」一键预设与精确选时。
  - 列表按「已逾期 → 今天 → 即将到来 → 待安排 → 已完成」自动排列。
- **Dock / 菜单栏 / iOS 主屏幕角标联动**：支持在「今日及逾期」与「全部已设日期」两种角标统计口径间自由切换；macOS 关闭主窗口后保留在后台运行，可随时从菜单栏或全局快捷键 `⌥ + Space` 呼出。
- **原生通知交互**：到点自动弹出系统通知横幅，展开通知可直接点击 **「标记完成」** 或 **「推迟 10 分钟」**；设置面板内置 **「3 秒后发送测试通知」** 一键自检。
- **Liquid Glass 外观与外挂字体设置**：
  - 跟随系统 / 浅色 / 深色即时切换，配 6 套强调色与 3 种玻璃材质（流光玻璃 / 通透素雅 / 柔和磨砂）。
  - 支持圆润 / 系统 / 衬线 / 等宽风格，并可外挂选择本机已安装字体及 `13–22 pt` 全局字号缩放。
- **iCloud 跨端无冲突同步**：可选开启同步至共享 iCloud 容器 `iCloud.com.ohmytodo.app`（`Documents/todos.json`），基于 `NSFileCoordinator` / `NSFilePresenter` / `NSMetadataQuery`、`NSFileVersion` 冲突合并与毫秒级时间戳墓碑在 Mac 与 iPhone 间自动合并数据。

---

## 系统要求

- **运行环境**：**macOS 26.0+** / **iOS 26.0+**
- **源码编译**：Xcode（含 macOS 26 & iOS 26 SDK / Swift 6）与 [XcodeGen](https://github.com/yonaskolb/XcodeGen)

---

## 下载与安装

> [!IMPORTANT]
> [Releases](https://github.com/matriiix67/ohmytodo/releases) 页面附带的 `OhMyTodo-vX.Y.Z-macOS.zip` 目前使用的是 **Apple Development 开发签名**，只能在作者开发者账号里登记过的 Mac 上运行，其他电脑下载后无法打开。
> 在提供经 Developer ID 签名与 Apple 公证的版本之前，请按下面的步骤**从源码编译安装**，全程只需几分钟，**不需要 Apple 开发者账号**。

### 从源码编译安装 macOS 版（推荐，无需开发者账号）

**1. 准备环境**

- macOS 26.0+
- 从 App Store 安装 **Xcode 26** 或更新版本，首次安装后打开一次 Xcode 完成组件安装
- 安装 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（需要先装好 [Homebrew](https://brew.sh)）：

```bash
brew install xcodegen
```

**2. 下载源码并一键编译安装**

```bash
git clone https://github.com/matriiix67/ohmytodo.git
cd ohmytodo
make install-unsigned
```

完成后 `OhMyTodo.app` 会被安装到 `/Applications`，可从启动台或 Spotlight 打开。如需安装到别的目录，可执行 `make install-unsigned INSTALL_DIR=~/Applications`。

**3. 以后更新到新版本**

```bash
cd ohmytodo
git pull
make install-unsigned
```

**这个版本能用什么、不能用什么**

- ✅ 待办管理、自然语言设期、分组、Dock / 菜单栏角标、系统通知、全局快捷键、外观设置等全部本地功能。
- ✅ 数据保存在本机 `~/Library/Application Support/OhMyTodo/todos.json`，升级重装不会丢失。
- ⚠️ **iCloud 同步不保证可用**：无签名版本不带 iCloud 权限（Entitlements），在大多数电脑上无法连上 iCloud 容器，请当作纯本地应用使用。
- 本机编译的 App 没有下载隔离标记，正常可以直接打开；如果 macOS 仍提示无法验证开发者，请到「系统设置 → 隐私与安全性」底部点击「仍要打开」。

### 想要 iCloud 同步，或安装 iOS 版

iCloud 能力和 iOS 真机安装都需要**付费的 Apple Developer Program 账号**。由于 Bundle ID `com.ohmytodo.app` 和 iCloud 容器 `iCloud.com.ohmytodo.app` 已归属作者的开发团队，你需要换成自己的标识：

1. 在项目中全局替换 `iCloud.com.ohmytodo.app` 与 `com.ohmytodo.app` 为你自己的标识（涉及 `project.yml`、两个 `.entitlements` 文件、`Shared/Services/ICloudSyncService.swift` 及对应测试）。
2. 按下方「本地开发与构建」配置 `Config/Local.xcconfig` 中的 `DEVELOPMENT_TEAM`。
3. 执行 `make install`（macOS）或 `make ios-install`（iPhone 真机）。

---

## 本地开发与构建

仓库已内置 [Config/Base.xcconfig](Config/Base.xcconfig)，未配置签名团队时也可直接运行无签名单元测试；如需编译带 iCloud Entitlements 的本机/真机版本，请先配置本地 Team ID（已 gitignore）：

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
# 编辑 Config/Local.xcconfig 填入你的 DEVELOPMENT_TEAM

# 如需安装到 iPhone 真机，可配置设备 UDID：
cp Config/Local.mk.example Config/Local.mk
```

常用构建与测试命令：

```bash
# 运行 macOS 无签名单元测试（无需苹果开发者证书，适合本地验证与 CI）
make test-unsigned

# 运行 macOS 单元测试（使用 Config/Local.xcconfig 中的 Team 自动签名）
make test

# 编译并运行 iOS Simulator 单元测试（自动探测可用 iPhone 模拟器）
make ios-test

# 编译并运行 macOS Debug / 安装 Release 到 /Applications/OhMyTodo.app
make run
make install

# 无开发者账号：编译无签名 Release 并安装到 /Applications（无 iCloud 权限）
make install-unsigned

# 编译并安装 Release 到真机 iPhone（需在 Config/Local.mk 配置 IOS_DEVICE_ID）
make ios-install

# iOS 归档，并上传到 App Store Connect / TestFlight（每次上传前先递增 project.yml 中的 CFBundleVersion）
make ios-archive
make ios-testflight

# Mac App Store 归档和本地检查（不上传）
make mac-archive
make mac-validate

# 上传 macOS 构建到 App Store Connect / TestFlight（不送审）
make mac-testflight
```

> 也可以直接用 Xcode 打开 [OhMyTodo.xcodeproj](OhMyTodo.xcodeproj) 后 `⌘ + R` 运行。
> 注：如需对外公开发布带 iCloud Entitlements 的 macOS 分发包（`make package`），需先配置 **Developer ID Application** 签名并完成 Apple 公证（Notarization）。

---

## 常用快捷键（macOS）

| 快捷键 | 功能 |
| :--- | :--- |
| `Return` | 快速创建待办 / 保存行内编辑 |
| `Esc` | 清空当前输入或取消编辑 |
| `⌘ + N` | 聚焦顶部输入框 |
| `⌘ + F` | 搜索待办 |
| `⌘ + E` / `⌘ + T` | 编辑选中待办标题 / 修改提醒时间 |
| `⌘ + Return` | 切换选中待办完成状态 |
| `⌘ + Delete` | 删除选中待办（`⌘ + ⇧ + Z` 撤销） |
| `⌘ + 1 / 2 / 3` | 切换 全部 / 今日 / 日程 筛选 |
| `⌘ + ,` | 打开设置窗口 |
| `⌥ + Space` | 全局呼出主窗口 |

---

## 数据存储、隐私与权限说明

- **纯本地优先，零遥测**：不联网收集任何统计数据，默认全部保存在本机 `Application Support/OhMyTodo/todos.json`（若遇到 JSON 异常会自动备份至 `todos.corrupt.<timestamp>.json`）。
- Mac 签名 Release 版使用 App Sandbox。首次创建容器时，macOS 按 `container-migration.plist` 将旧版 `~/Library/Application Support/OhMyTodo` 移至容器内。升级前请退出旧版并另存一份备份，避免与未启用沙盒的本地版交替写入。Debug 和 `make install-unsigned` 继续使用原来的本地目录。
- **通知权限**：在设有提醒或手动授权时申请系统通知权限；若曾拒绝权限，可在界面顶部提示条或「设置 → 通知与提醒」前往系统设置开启。
- **iCloud 权限**：开启 iCloud 同步后使用个人 iCloud 共享容器（`iCloud.com.ohmytodo.app`）仅在用户自己的设备间同步待办数据。
- 完整说明见 [隐私政策](PRIVACY.md)；App Store / TestFlight 发布素材见 [docs/app-store](docs/app-store/README.md)。

---

## License

基于 [MIT License](LICENSE) 开源。
