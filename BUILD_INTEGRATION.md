# 打包代理集成进度

- **构建/验包/UI harness与文档均已就绪，可立即提交推送**：Makefile/CI/package_tools.py/run_ui.py/ui harness/release.py/README/AGENTS/CHANGELOG/图标均已落盘。全部测试只远端跑，本地没有编译/语法/test执行；没有git提交/推送。
- `run_ui.py`使用真实Prefs源文件及公开注入方法 `AbyssSwapFixInjectStatusForTesting:activeRequestID:`、`AbyssSwapFixInjectReadErrorForTesting:`；模拟器分支的 AbyssSwapFixPrefsController 必须仍提供 UITableViewController 表格接口。若生产用私有PSViewController包装，可只在非测试宏分支使用包装，必须保持相同生产表格实现而不是复制UI。
- CI流程：Theos编译 → 真实UIKit三场景 → 最终DEB严检 → 工件上传。macOS runner缺精确匹配所选SDK的iOS运行时或SE3机型会失败，不会静默改用大屏。
- 无postinst/prerm，安装不自动bootstrap；launchd加载仅运行被动基础采集，KeepAlive=false。README明确服务加载/设备安装由用户自行。
- 父代理需先处理下述PL入口兼容风险，再观察远端实际编译、验包及UI断言结果；不得把当前文件落盘声明为构建或真机通过。
- **重要入口兼容风险**：核实 roothide/PreferenceLoader `prefs.xm` HEAD `88d3795435dfb842bc70f3723fac8df976ed9c06` 的 `controllerForSpecifier:`：非 `PSViewController` 子类返回 nil，支持 `initForContentSize:`，后续调用 `setRootController:`/`setParentController:`。纯 UITableViewController 不能未经验证承诺在所有PL路径启动。请UI代理在其控制器文件内提供兼容（例如生产 PSViewController 包装/承载真实 UITableViewController，测试宏保留 UIKit 容器）；打包代理不会改 Prefs .h/.m。Info 与 entry 的 principal/detail 统一 AbyssSwapFixPrefsController。
- 官方 RootHide 固定 Theos SHA 的 headers gitlink 为 e1132e2bbc3ca15c50e2311bcd349cb7353409e1，公开入口 `<roothide.h>` 转到 `<roothide/roothide.h>`；显式 LIBRARIES = roothide，避免关闭modules时漏链接。
- 模拟器harness将编译真实 Prefs/AbyssSwapFixPrefs.m + ABYSS_SWAPFIX_UI_TEST=1，非静态假UI。请UI代理把注入接口/状态结构记录到 UI_CONTRACT.md 供适配。
