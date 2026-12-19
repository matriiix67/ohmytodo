# Mac · TestFlight

## beta_description
OhMyTodo 是一款支持简体中文和英文的 Mac 待办应用。支持从菜单栏记录，按 ⌥ 空格键呼出主窗口，用中英文写下提醒时间，按需通过个人 iCloud 云盘同步。

## what_to_test
打开设置切换到 English，输入 “Send the draft tomorrow at 3 PM”，核对时间、分组名称、通知和重启后的语言。切回简体中文，确认已有待办的原文不变。

首次从本地编译版升级前，请先退出旧版并备份待办。核对首次启动后的清单、分组和完成状态。输入“明天下午 3 点交设计稿”，确认时间为明天 15:00。测试菜单栏快速添加、窗口置顶、关闭窗口后快捷键呼出、通知中的完成与推迟操作。两端都开启 iCloud 后，在同一 Apple 账户下从 Mac 和 iPhone 分别新建、修改和完成一条测试待办。

## privacy_policy_url
https://github.com/matriiix67/ohmytodo/blob/main/PRIVACY.md
