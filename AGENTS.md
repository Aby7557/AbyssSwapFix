# 维护约定

- 包名 `com.abyss.swapfix`；显示名“SwapFix 适配版”；作者 Ty。自有类/函数/文件使用 AbyssSwapFix 身份。
- 仅 RootHide，不添加 rootless/rootful、Hook 或 SpringBoard 注入。主工具与面板都必须链接官方 libroothide，不能伪造 roothide.h 或硬编码随机 jbroot。
- 1.0.5允许经完整身份与现有容量预检后的单一4字节 memorystatus_swap_all_apps 策略写入/原值恢复；唯一原语kwritebuf。禁止Jetsam/freezer/容量布局写入、kcall、任意地址或值IPC；必须保留root快照、boot绑定、回读、失败恢复与CI。不得只为过CI弱化路径、权限、launchd、UUID或UIKit断言。
- 服务真实 UID/EUID 均为0；launchd 只能被动运行，不能安装时 probe、强制关闭设置、无限 KeepAlive 重试。安装始终由用户自行。
- 新增公开文件必须排除原厂kernel、IPA、用户设备截图、真实诊断报告和凭据；只引用公开来源与必要证据摘要。
- 不执行本地 tests/doctor/语法检查/编译。实际编译、测试、验包、模拟器 UI 全由 GitHub Actions 远端执行，失败读取本次 SHA 日志后做必要修复。
- main/PR 只构建，只有 vtag 或显式 workflow_dispatch publish 才可发布。已有 Release 不覆盖；普通调试不升版，正式修正版需递增并同步 control 与 Info 的两个版本字段。
- 提交者负责等待本次 SHA 的完整远端结果；不得把旧工件或启动命令成功当成验收成功。下载本次DEB后核对 SHA、版本、架构和来源。
- 真实 UITableView 页面使用同一份生产实现；测试宏只隔离外部依赖。必须保留小屏、横屏、实际大字体、截断/重叠、触控区域、滚动、状态/UUID 与确认交互断言。
- PreferenceLoader 兼容必须核实实际入口实现及父类约束，不能仅设置 Info principal/detail 字符串后宣称可用。
- UIKit模拟器通过、DEB验包通过、真机安装成功、读取验证成功是不同测试层级，逐项报告；不宣称读取成功等于扩容成功。

## 并行修改边界

本轮 Kernel/Daemon/Shared 由内核代理维护，Prefs 的 .h/.m 由 UI 代理维护；打包代理仅维护 Makefile、control、layout、Prefs/Resources、scripts、CI、文档和图标。父代理独占 Git/GitHub 创建、提交、推送和远端监控，子代理不推送。
