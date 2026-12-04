# UI 集成契约（1.0.0）

## 入口与同源页面

- Info/detail/NSPrincipalClass 统一保持 `AbyssSwapFixPrefsController`。
- 生产：`AbyssSwapFixPrefsController : PSViewController`，满足 PreferenceLoader 的 superclass 检查；使用标准 addChildViewController/view constraints/didMove containment 包装 `AbyssSwapFixTableController : UITableViewController`。仅此一个类包含真实 UI、状态机、确认与轮询逻辑，没有复制页面。
- 生产 import `<Preferences/PSViewController.h>`，链接 Preferences 私有框架；现有 Prefs/Makefile 已配置。
- `ABYSS_SWAPFIX_UI_TEST=1`：入口继承同一个 `AbyssSwapFixTableController`，保留 tableView 与 UITableViewDataSource/Delegate 方法；不引入 Preferences/RootHide/Kernel。生产包装本身及 PreferenceLoader 的真机加载不在模拟器验收范围。
- 兼容固定 selector：specifier/setSpecifier: 为强引用；parentController/setParentController: 与 rootController/setRootController: 为弱引用；initForContentSize:、initForContentSize:parentController:。包装器将引用传给同一个真实表格。

## 测试 API

主线程调用，签名与现有 harness 保持一致：

```objc
- (void)AbyssSwapFixInjectStatusForTesting:(NSDictionary *)status
                       activeRequestID:(NSString *)requestID;
- (void)AbyssSwapFixInjectReadErrorForTesting:(NSString *)message;
- (NSDictionary *)AbyssSwapFixPresentationForTesting;
```

注入仅替代外部状态文件输入并停止轮询，复用生产校验和渲染。完整状态格式见 Shared/AbyssSwapFixUIHarness.md。测试路径位于 NSHomeDirectory()/Library/Application Support/AbyssSwapFix；不加载内核库。

成功必须同时满足：state=success、requestID 匹配本次显式提交 UUID、probeConsumed=true、probe.ok=true、probe.stage="probe.complete"、probe.details.kernelReadVerified 为 CFBoolean true；basic/库存在或单独 ok=true 不能作为成功。无本次 UUID 时历史成功只显示 idle；错 UUID 保持 pending；非法成功字段进入 failure。

scripts/ui/AbyssSwapFixHarness.m 已同步真实成功 fixture，并补充非完整阶段、kernelReadVerified=false 的负向断言，未放宽生产校验。

本轮仅人工静态复核；没有本地测试、语法检查、编译、提交或推送。可以交由父代理推送远端 CI。模拟器通过不代表真机内核读取、权限、PSViewController 包装或 PreferenceLoader 加载已验证。
