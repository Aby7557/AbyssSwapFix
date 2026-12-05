# UI 集成契约（1.0.3）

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

本轮不执行本地测试、语法检查或编译；由对应提交的远端 CI 提供构建、验包及 UIKit 结果。模拟器通过不代表真机内核读取、权限、PSViewController 包装或 PreferenceLoader 加载已验证。

## 本地诊断导出（1.0.3）

- 复制/分享不再依赖服务报告存在。导出顶层 `kind=local_diagnostic`、`source=preferences_process`，与服务协议分离；`serviceReport` 为通过当前版本协议校验的磁盘报告或 null。
- `local.resolvedTargetPath` 是导出时官方路径解析的实际返回；`local.identity` 记录 UID/EUID/GID/EGID/PID。`local.lastRead` 和 `local.submission` 分别保留读取与请求发布的观察，不以轮询覆盖原始提交失败。
- `pathFailure` 含路径、阶段、实际 stat 的 UID/GID/modeOctal、errno 和原因；策略拒绝 errno=0，不冒充系统调用错误；未读到元数据用 null。已打开 fd 优先使用 F_GETPATH，无法取得时保留逐段遍历路径。
- 请求状态为 `notAttempted/inProgress/notPublished/published`；`writeSucceeded` 只有确认发布/失败时为 true/false，其余为 null。生成 UUID 不是发布证明；未匹配终态报告的 `result=unknown`。`serviceLiveness` 始终 unknown，磁盘报告不证明在线。
- 测试新增真实沙盒临时文件触发目录类型拒绝，以及无服务报告的真实复制/原生分享交互；临时文件不属于用户设备，不改系统目录权限。保留既有全部布局和 UUID/成功门控断言。


## 文件诊断传递（1.0.3）

`probe.message` 沿用失败态呈现通道，包含对象、检查、expected/observed、errno 与中立 unknown_build 说明。详细 `fileDiagnostic` 和 `fileEvidence` 经 `serviceReport.probe.details` 原样导出；不把文件不匹配提升为成功，不增加加载授权。本轮不改生产面板布局，不新增截图；仅在既有模拟器流程增加消息和导出断言。
