# OhMyTodo

![macOS 26+](https://img.shields.io/badge/macOS-26.0%2B-0A7AFF?style=flat-square&logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift)
![SwiftUI Liquid Glass](https://img.shields.io/badge/UI-Liquid%20Glass-34C759?style=flat-square)
![License MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

**OhMyTodo** 是一款专为个人日常打造的轻量级原生 macOS 待办应用——**打开即写、设期必达、角标醒目、到点提醒**，采用 **macOS 26 原生 Liquid Glass** 设计，并支持 **iCloud Drive 多机同步**。

> A minimalist, native macOS 26 (Liquid Glass) Todo app built with Swift 6 & SwiftUI — featuring quick capture, due-date Dock/Menu Bar badges, interactive system notifications, full typography & theme customization, and conflict-free iCloud Drive sync.

---

## 核心特性

- **极速增删改查**：输入回车直接创建、单击勾选完成、双击行内改名、悬停操作栏或 `⌘ + Delete` 删除（4 秒内可一键撤销）、一键清理已完成。
- **设期即提醒，拒绝红点焦虑**：
  - 未设日期的普通备忘**不弹窗、不计入角标**。
  - 输入栏下方提供「1 小时后 / 今天晚些 / 明天 09:00 / 自定义...」一键预设与日历精确选时。
  - 列表按「已逾期/今日 → 未来已设日期 → 未设日期 → 已完成」自动排列。
- **Dock 角标 & 顶部菜单栏双栖**：支持在「今日及逾期」与「全部已设日期」两种角标统计口径间自由切换；关闭主窗口后保留在后台运行，可随时从菜单栏或全局快捷键 `⌥ + Space` 呼出。
- **macOS 原生通知交互**：到点自动弹出系统通知横幅并轻跳 Dock 图标，展开通知可直接点击 **「标记完成」** 或 **「推迟 10 分钟」**；设置面板内置 **「3 秒后发送测试通知」** 一键自检。
- **Liquid Glass 外观与外挂字体设置（`⌘ + ,`）**：
  - 跟随系统 / 浅色 / 深色（黑暗模式）即时切换，配 6 套强调色与 3 种玻璃材质（流光玻璃 / 通透素雅 / 柔和磨砂）。
  - 支持圆润 / 系统 / 衬线 / 等宽风格，并可外挂选择本机任意已安装字体及 `13–22 pt` 全局字号缩放。
  - 支持窗口置顶悬浮（Always on Top）与菜单栏图标显示开关。
- **iCloud Drive 多机同步**：可选开启同步至 `iCloud Drive/OhMyTodo/todos.json`，基于 `NSFileCoordinator` / `NSFilePresenter` 与时间戳墓碑自动合并多台 Mac 数据。

---

## 系统要求

- **运行环境**：**macOS 26.0 或更高版本**（Apple Silicon / Intel 通用二进制）
- **源码编译**：Xcode（含 macOS 26 SDK / Swift 6）与 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（如直接打开仓库自带的 `OhMyTodo.xcodeproj` 可无需安装 `xcodegen`）

---

## 安装方式

### 方式一：从 GitHub Releases 下载（推荐）

1. 前往 [Releases](../../releases) 下载最新的 `OhMyTodo-v1.0.0-macOS.zip` 并解压。
2. 将 `OhMyTodo.app` 拖入 `/Applications`（应用程序）文件夹。
3. **关于首次打开的 macOS Gatekeeper 提示**：
   由于本应用使用本地 ad-hoc 签名（未进行付费 Apple 公证），首次打开若系统提示“无法验证开发者”或“已损坏，无法打开”，请在终端执行一次以下命令清除隔离属性后即可正常打开：
   ```bash
   xattr -cr /Applications/OhMyTodo.app
   open /Applications/OhMyTodo.app
   ```

### 方式二：本地源码编译安装

```bash
git clone https://github.com/matriiix67/ohmytodo.git
cd ohmytodo

# 编译 Release 版本并安装到 /Applications/OhMyTodo.app
make install

# 如需打包可分发的 zip 压缩包（输出至 dist/OhMyTodo-v1.0.0-macOS.zip）
make package

# 仅编译并运行 Debug 版本 / 运行全部单元测试
make run
make test
```

> 也可以直接用 Xcode 打开 [OhMyTodo.xcodeproj](OhMyTodo.xcodeproj) 后 `⌘ + R` 运行。

---

## 常用快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `Return` | 快速创建待办 / 保存行内编辑 |
| `Esc` | 清空当前输入或取消编辑 |
| `⌘ + N` | 聚焦顶部输入框 |
| `⌘ + ,` | 打开设置窗口 |
| `⌘ + Delete` | 删除当前选中的待办 |
| `⌥ + Space` | 全局呼出主窗口 |

---

## 数据存储、隐私与权限说明

- **纯本地优先，零遥测**：不联网收集任何统计数据，默认全部保存在本机 `~/Library/Application Support/OhMyTodo/todos.json`（若遇到 JSON 异常会自动备份至 `todos.corrupt.<timestamp>.json`）。
- **通知权限**：首次启动或设置提醒时会自动申请通知权限；若曾拒绝权限，可在主窗口顶部提示条或「设置 → 通知与提醒」点击「前往系统设置」开启。
- **iCloud Drive 权限**：在设置开启 iCloud 同步后，若系统弹窗询问访问 iCloud Drive 文件夹，请点击「允许」。

---

## License

基于 [MIT License](LICENSE) 开源。
