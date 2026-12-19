# OhMyTodo for Mac

首发版本为 1.1.0（7），支持 macOS 26 及以上。与 iOS 共用套装 ID `com.ohmytodo.app` 和 iCloud 云盘容器 `iCloud.com.ohmytodo.app`。

| 资料 | 简体中文 | English |
|---|---|---|
| 商店文案 | [zh-Hans](metadata/zh-Hans.md) | [en-US](metadata/en-US.md) |
| 商店截屏 | [5 张中文图](screenshots/zh-Hans/) | [5 张英文图](screenshots/en-US/) |

[审核备注](review/review-notes.md) · [TestFlight 测试说明](review/testflight.md) · [截图计划](screenshots/plan.md)

## 版本检查

- 2026 年 12 月 13 日 15:11（北京时间），双语构建 7 已提交审核。当日 15:30 核对[审核详情](https://appstoreconnect.apple.com/apps/6846391789/distribution/reviewsubmissions/details/be6d84cd-947b-490d-b870-aa2fd3ce9b3e)时，状态为 In Review。设置为审核通过后自动发布。构建 5 和 6 均早于双语版本。
- 运行 `make mac-validate` 重新归档并检查签名、架构、沙盒、数据迁移清单、iCloud、隐私清单及中英文语言包。该命令不会上传构建。
- 正式切换前，先退出旧版本并备份本地数据。建议在真实设备上确认 iCloud 双向同步、通知操作和菜单栏全局快捷键。模拟同步使用临时文件，无法验证 Apple 账户和生产容器的连接。
- macOS 平台已加入现有 App 记录。简体中文和英语（美国）分别使用对应的描述及五张截图。
