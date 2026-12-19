# 回复 App Review：指南 2.1「需要补充信息」（2026-12-12 被拒）

苹果要求两样东西：真机录屏，以及 2～7 项的文字说明。文字说明已经写进 App Store Connect → 版本页 → App 审核信息 → 备注（build 4）。下面是回复审核团队时要粘贴的英文正文和录屏清单。

## 一、录一段真机屏幕录像（只能你来录）

**设备和版本**：用 iPhone，系统要更新到最新版。从 TestFlight 安装 **build 4**。

**怎么录**：从控制中心打开「屏幕录制」，录制前先删掉 App 重新安装，这样能录到首次启动。

**录制顺序**（约 1～2 分钟）：
1. 从主屏幕点图标启动 OhMyTodo。苹果要求录像从启动开始。
2. 在底部输入框输入「明天下午3点交报告」，停一下，让识别出的时间标签出现，再点 ↑ 添加。
3. 再添加一条「1小时后喝水」。
4. 点右上角齿轮进入设置 →「通知与提醒」→「请求权限」→ 允许 → 点「3 秒后发送测试通知」，等横幅出现后长按，展示「标记完成 / 推迟 10 分钟」。
5. 回到列表，点文件夹 + 图标新建一个分组，切换「按时间 / 按分组」两种视图。
6. 左右滑动一条待办完成或删除，再点「撤销」恢复。
7. 进入设置，滑到最下方「关于」→ 点「隐私政策」，展示能打开网页。
8. 可选：设置 →「iCloud 同步」开关。

录好的视频存到电脑上，把路径告诉我，我来上传并重新提交。也可以自己在 App Store Connect →「App 审核」→ 这次提交 →「回复 App Review」里上传。

## 二、回复正文（英文，直接粘贴）

```
Hello App Review team,

Thank you for the review. We've resubmitted version 1.1.0 with build 4 and added the information below to the App Review Notes as well.

1. Screen recording: attached. It was recorded on a physical iPhone running the latest iOS, starts from launching the app and shows the typical flow: adding tasks with natural-language reminder times, enabling notifications and the test reminder with its actions, groups, completing/deleting with undo, and the privacy policy link in Settings > About.

2. Purpose and audience: OhMyTodo is a minimal personal to-do app for individuals who want a fast, distraction-free task list. It solves "I need to note this down and be reminded at the right time" with no setup: typing a sentence such as "明天 14:30 开会" (meeting tomorrow at 2:30 pm) detects the time and schedules a local reminder. Data stays on the device, with optional sync to the companion Mac app through the user's own iCloud.

3. How to access the main features: no account or login is required. Type a task in the bottom input bar and tap the arrow button (try "明天下午3点交报告" — tomorrow 3 pm hand in report). Reminders: Settings (gear, top right) > 通知与提醒 > 请求权限, then "3 秒后发送测试通知" sends a test banner with "Mark done" and "Snooze 10 min" actions. Groups: the folder+ chip creates a group; switch between by-time and by-group views. Swipe a task to complete or delete it, with undo. Settings > 关于 (About) contains the privacy policy and support links.

4. External services: none besides Apple frameworks — local notifications (UserNotifications) and optional iCloud Drive in the user's own iCloud account. No third-party SDKs, analytics, advertising, authentication providers, payment processors, AI services or backend servers.

5. Regional differences: none. The app works the same in all regions. The interface is in Simplified Chinese, and natural-language time detection understands Chinese phrases.

6. The app is not in a regulated industry and contains no protected third-party material.

7. There are no in-app purchases; the app is free with no paid content.

Thank you!
```

## 三、提交步骤（拿到录屏后）

1. App Store Connect → OhMyTodo →「App 审核」→ 点击这次提交（Unresolved Issues）。
2. 在「回复 App Review」里粘贴上面的正文，附上录屏，发送。
3. 确认版本页的构建是 **4**，然后点「Resubmit to App Review」重新提交。
