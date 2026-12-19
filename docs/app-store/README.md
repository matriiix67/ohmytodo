# OhMyTodo iOS：TestFlight 与 App Store 发布素材

[iOS 1.1.1 双语版](ios-1.1.1/README.md) 和 [Mac 1.1.0 双语版](mac/README.md) 已于 2026 年 12 月 13 日送审。下方保留 iOS 首发版本的历史资料。

本目录汇总在 App Store Connect 中发布 iOS 版本需要填写的全部内容，按填写位置分组，可直接复制粘贴。

- 主语言：简体中文（zh-Hans），附英文（en-US）本地化
- Bundle ID：`com.ohmytodo.app`（iOS 与 macOS 共用，App Store Connect 中为同一个 App 记录，可同时添加 iOS 与 macOS 平台）
- 当前版本：1.1.0（build 3 于 2026-12-12 提交审核；build 4 已上传，在 App 内增加隐私政策链接，开发语言改为简体中文）
- 括号里的数字是 App Store Connect 的字数上限

---

## 1. 新建 App 记录（App Store Connect → App → ＋ 新建 App）

| 字段 | 填写内容 |
| :--- | :--- |
| 平台 | iOS（之后可在同一记录中添加 macOS） |
| 名称（30） | `OhMyTodo` |
| 主要语言 | 简体中文 |
| 套装 ID | `com.ohmytodo.app` |
| SKU | `ohmytodo-ios` |
| 用户访问权限 | 完全访问权限 |

> 名称在整个 App Store 中必须唯一。如果提示 `OhMyTodo` 已被占用，可依次尝试：`OhMyTodo 极简待办`、`OhMyTodo - 待办与提醒`、`OhMyTodo Tasks`。桌面上显示的名称仍由 `CFBundleDisplayName` 决定，不受影响。

---

## 2. TestFlight → 测试信息（外部测试必填）

### Beta 版 App 描述（4000）

```
OhMyTodo 是一款为个人日常打造的极简待办应用：打开即写，用一句自然语言就能设好提醒时间，到点用系统通知提醒你，并可通过你自己的 iCloud 在 iPhone、iPad 与 Mac 之间同步。

主要功能：
• 自然语言速记：输入「明天 14:30 开会」「今晚 8 点复盘」「1 小时后喝水」，自动识别提醒时间
• 自定义彩色分组，可在「按时间」与「按分组」两种视图间切换，长按拖动排序
• 到点系统通知，可在通知上直接「标记完成」或「推迟 10 分钟」
• 主屏幕角标：只统计今日及逾期待办，没设日期的备忘不会打扰你
• 左右滑动快速完成或删除，删除后可一键撤销
• Liquid Glass 设计，支持浅色 / 深色、6 种主题色、3 种玻璃材质与字号调节
• 可选 iCloud 同步，与 Mac 版无冲突合并

本应用不收集任何数据，无账号、无广告、无统计。
```

### 反馈电子邮件

填写你希望接收测试反馈的邮箱（会对测试者可见）。

### 营销 URL（可选）

```
https://github.com/matriiix67/ohmytodo
```

### 隐私政策 URL

```
https://github.com/matriiix67/ohmytodo/blob/main/PRIVACY.md
```

### Beta 版 App 审核信息

| 字段 | 填写内容 |
| :--- | :--- |
| 联系人姓名 / 电话 / 邮箱 | 填写你本人的信息（仅 Apple 审核可见） |
| 需要登录 | 否（本应用无账号系统） |
| 备注 | 见下方 |

```
OhMyTodo is a single-user, offline-first to-do app. No account or sign-in is required.
Type a task such as "明天 14:30 开会" (tomorrow 2:30 pm meeting) in the bottom input bar to see natural-language reminder detection.
iCloud sync is optional (Settings → iCloud 同步) and stores data only in the user's own iCloud Drive container.
Reminders are delivered as local notifications; there is no server component.
```

### 本次构建的「测试内容」What to Test（4000）

```
1.1.0 是 OhMyTodo 的首个 iOS 版本，欢迎重点体验：

1. 在底部输入框尝试「明天下午 3 点交报告」「今晚 9 点」「1 小时后」等说法，看提醒时间是否识别正确
2. 设一个 1～2 分钟后的提醒，锁屏等待通知，试试通知上的「标记完成」和「推迟 10 分钟」
3. 创建几个分组，在「按时间 / 按分组」视图间切换，长按拖动调整分组顺序
4. 左右滑动待办完成或删除，删除后点「撤销」恢复
5. 如果你也在用 Mac 版：在「设置 → iCloud 同步」开启后，检查两端数据是否一致
6. 在设置中切换深色模式、主题色、玻璃材质和字号

遇到问题请截图后在 TestFlight 中直接发送反馈，谢谢！
```

---

## 3. App 隐私（App Store Connect → App 隐私）

| 问题 | 回答 |
| :--- | :--- |
| 隐私政策 URL | `https://github.com/matriiix67/ohmytodo/blob/main/PRIVACY.md` |
| 你或你的第三方合作伙伴是否从此 App 中收集数据？ | **否，我们不从此 App 中收集数据** |

结果标签为「未收集数据」。说明：iCloud 同步的数据存放在用户自己的 iCloud 账户中，开发者无法访问，按 Apple 定义不算「收集」。工程中的 `PrivacyInfo.xcprivacy` 已声明与此一致的内容（不追踪、不收集，仅声明 UserDefaults 与文件时间戳 API 的使用理由）。

---

## 4. 出口合规

`Info.plist` 已设置 `ITSAppUsesNonExemptEncryption = NO`，上传后不会再询问加密问题。

---

## 5. 正式上架 App Store 时还需要（TestFlight 阶段可以先不填）

### 副标题（30）

- 中文：`打开即写，到点提醒的极简待办`
- English: `Minimal to-dos with reminders`

### 推广文本（170）

- 中文：`一句话写下待办，自动识别时间并准时提醒。彩色分组、Liquid Glass 设计，通过你自己的 iCloud 在 iPhone、iPad 与 Mac 间同步。`
- English: `Jot it down, and OhMyTodo picks up the time and reminds you. Colorful groups, Liquid Glass design, and sync across iPhone, iPad and Mac through your own iCloud.`

### 描述（4000）

中文：

```
OhMyTodo 是一款为个人日常打造的极简待办应用。打开即写，一句话就能设好提醒，到点准时通知，不设日期的随手备忘也绝不打扰你。

【一句话设好提醒】
输入「明天 14:30 开会」「今晚 8 点复盘」「1 小时后喝水」，OhMyTodo 会自动识别时间并设好提醒。也可以用「1 小时后」「明天 09:00」等快捷预设，或精确选择日期时间。

【到点提醒，一步处理】
到达设定时间弹出系统通知，在通知上直接「标记完成」或「推迟 10 分钟」，不用打开应用。

【不制造红点焦虑】
主屏幕角标只统计今日及逾期的待办；没有设日期的普通备忘不弹窗、不计入角标。

【分组与视图】
创建彩色分组，在「按时间」与「按分组」两种视图间自由切换，长按拖动调整顺序。待办按「已逾期 → 今天 → 即将到来 → 待安排 → 已完成」自动排列。

【顺手的操作】
左右滑动完成或删除，删除后可一键撤销；支持搜索与今日进度一览。

【Liquid Glass 设计】
为 iOS 26 打造的原生液态玻璃界面，支持浅色 / 深色模式、6 种主题色、3 种玻璃材质、多种字体风格与字号调节。

【iCloud 同步，可选】
开启后通过你自己的 iCloud 在 iPhone、iPad 与 Mac 版之间同步，冲突自动合并。

【隐私优先】
无账号、无广告、无统计、无第三方 SDK。你的数据只在你的设备和你自己的 iCloud 里。
```

English:

```
OhMyTodo is a minimal to-do app for everyday life. Open it and start typing: one sentence sets a reminder, notifications arrive on time, and quick notes without a date never nag you.

• Natural-language reminders: type "tomorrow 2:30 pm meeting" and the time is picked up automatically (optimized for Chinese phrasing).
• Act from the notification: mark a task done or snooze it for 10 minutes right from the banner.
• No badge anxiety: the Home Screen badge counts only today's and overdue tasks.
• Colorful groups with time and group views, plus drag to reorder.
• Swipe to complete or delete, with one-tap undo.
• Native Liquid Glass design with light/dark mode, 6 accent colors, 3 glass materials and adjustable fonts.
• Optional iCloud sync with the Mac app through your own iCloud account.
• Privacy first: no account, no ads, no analytics, no third-party SDKs.
```

### 关键词（100）

- 中文：`待办,清单,提醒,任务,备忘,日程,效率,GTD,todo,极简,自然语言,分组,iCloud,同步,Mac`
- English: `todo,to-do,tasks,reminder,checklist,planner,productivity,gtd,minimal,natural language,icloud,sync`

### 其他字段

| 字段 | 填写内容 |
| :--- | :--- |
| 类别 | 主要：效率；次要：工具 |
| 技术支持 URL | `https://github.com/matriiix67/ohmytodo/issues` |
| 营销 URL | `https://github.com/matriiix67/ohmytodo` |
| 版权 | `© 2026 OhMyTodo` |
| 年龄分级 | 所有问题都选「无」，结果为 4+ |
| 内容版权 | 不包含第三方内容 |
| 价格 | 免费 |

### 截图

已制作并上传到 App Store Connect，原图在 [`screenshots/`](screenshots/)。截图来自模拟器上的 Release 构建，状态栏统一设为 20:30、满电。

| 目录 | 尺寸 | 填到 App Store Connect 的位置 |
| :--- | :--- | :--- |
| `screenshots/iphone-6.3/` | 1206 × 2622 | iPhone with Dynamic Island（medium display，**必填**） |
| `screenshots/iphone-6.9/` | 1320 × 2868 | iPhone with Dynamic Island（large display，可选，Pro Max 上更清晰） |
| `screenshots/ipad-13/` | 2064 × 2752 | iPad 13" display（**必填**，因为 `TARGETED_DEVICE_FAMILY = 1,2`） |

iPhone 5 张依次是：主列表、自然语言识别「明天下午 3 点交设计稿」、按分组视图、深色模式、设置页。iPad 4 张依次是：主列表、按分组、深色模式、设置。

`iphone-6.3` 由 `iphone-6.9` 缩放得到，两者宽高比相差不到 0.1%，看不出变形。重拍步骤：

1. `xcrun simctl create` 一台 iPhone 17 Pro Max 和一台 iPad Pro 13-inch (M5)，安装 Release 模拟器构建。
2. 把示例数据写进 App 容器的 `Library/Application Support/OhMyTodo/todos.json`。
3. 用 `xcrun simctl status_bar … override` 固定状态栏，再用 `xcrun simctl io … screenshot` 截图。
4. 转成无透明通道的 JPEG（`sips -s format jpeg`）。App Store 不接受带 alpha 的截图。

### 地区与合规

- 价格：免费，基准国家 / 地区为美国。
- 销售范围：与小画本一致的 8 个国家 / 地区，即美国、加拿大、英国、澳大利亚、新西兰、新加坡、香港、台湾。可在「价格与销售范围 → App 供应情况 → 管理」中修改。
- 没有欧盟国家，因此不涉及《数字服务法》（DSA）的商家身份要求。
- 上架中国大陆需要先办 ICP 备案，并在「App 合规」里补安全评估和 AIGC 声明。
- 「iPhone / iPad App 在 Apple 芯片 Mac 上运行」已关闭，因为有原生 Mac 版，避免同一 Bundle ID 出现两个 Mac 版本。

### App 图标

`OhMyTodoIOS/Assets.xcassets/AppIcon.appiconset/icon_ios_1024.png`：1024 × 1024、RGB、无透明通道，符合 App Store 要求，上传构建时会自动带上，无需另外上传。
