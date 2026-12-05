# 真实设置页 harness 接口

编译 `Prefs/AbyssSwapFixPrefs.m`，开启 ARC、`ABYSS_SWAPFIX_UI_TEST=1`，仅链接 UIKit/Foundation/CoreFoundation；不编译 Daemon/Kernel，不需要 roothide.h。使用 `AbyssSwapFixPrefsController`，放入真实 UINavigationController/UIWindow。没有替代页面。

主线程接口（已公开于 Prefs/AbyssSwapFixPrefs.h）：

```objc
- (void)AbyssSwapFixInjectStatusForTesting:(NSDictionary *)status
                       activeRequestID:(NSString *)requestID;
- (void)AbyssSwapFixInjectReadErrorForTesting:(NSString *)message;
- (void)AbyssSwapFixInjectSubmissionFailureForTesting:(NSDictionary *)diagnostic requestID:(NSString *)requestID;
- (NSDictionary *)AbyssSwapFixExportObject;
- (NSDictionary *)AbyssSwapFixPresentationForTesting;
```

注入会停止磁盘轮询，直接调用生产状态解析与 table 数据源。`nil` status 表示没有报告；`nil` activeRequestID 表示本页面未显式提交，注入 success 也必须呈现 idle/历史报告。读取错误应为 failure。返回快照含 state/message/activeRequestID/canRequest/canCopy/canShare/report。状态注入有 UUID 时显式模拟 published；无 UUID 时模拟 notAttempted。提交失败注入显式模拟 notPublished。它们仅为外部输入夹具，生产代码仅以真实原子写入结果确认发布。

完整合法样例（JSON 转 NSDictionary；schema 是数字、ok/probeConsumed 是布尔）：

```json
{
  "schema": 1,
  "version": "1.0.2",
  "serviceID": "11111111-1111-4111-8111-111111111111",
  "state": "success",
  "requestID": "22222222-2222-4222-8222-222222222222",
  "message": "内核读取验证完成，仅用于界面替身场景。",
  "updatedAt": 1770000000,
  "probeConsumed": true,
  "basic": {"ok": true, "stage": "basic", "message": "已采集基础信息。", "details": {}},
  "probe": {"ok": true, "stage": "probe.complete", "message": "只读验证通过。", "details": {"kernelReadVerified": true}}
}
```

pending：state=pending、probe=null、probeConsumed=true；failure：state=failure、probe.ok=false；idle：state=idle、requestID=null、probe=null、probeConsumed=false。匹配本次结果时传相同 activeRequestID；错 UUID 必须保持 pending。布尔或字符串 schema、非法 UUID、非法字段类型必须失败关闭。success 仅表明报告的只读验证结果，不宣称扩容。

表格 section/row：0=说明与目标环境（2行）；1=状态和基础报告（2行）；2=验证/复制/分享（3行）；3=作者版本（1行）。操作 cell 标识：AbyssSwapFix.action.probe / .copy / .share；信息行 AbyssSwapFix.info.<section>.<row>。确认弹窗含 init 映射副作用、不写 swap/freezer/Jetsam 和一次限制。取消不写请求；只有确认才写 UUID 请求。测试宏下通信目录为 NSHomeDirectory()/Library/Application Support/AbyssSwapFix，状态读取 owner 是当前 uid，生产为 root；其他安全检查不放宽。测试不应调用任何真实内核 API。

生产入口 `AbyssSwapFixPrefsController : PSViewController` 仅通过标准 containment 包装唯一真实表格 `AbyssSwapFixTableController : UITableViewController`；测试宏下入口继承同一个真实表格类，保留 tableView/dataSource API，不复制 UI。生产需要链接 Preferences，测试不需要。

PreferenceLoader 兼容 selector：specifier/setSpecifier:（强引用）、parentController/setParentController: 与 rootController/setRootController:（弱引用）、initForContentSize:、initForContentSize:parentController:。模拟器通过不等于 PreferenceLoader 真机加载通过。

success 还必须满足 probe.ok=true、probe.stage="probe.complete"、probe.details.kernelReadVerified 为真正的布尔 true；缺失、false、数字或字符串标志均不能视为成功。harness 含未完成阶段及未验证读取的负向断言。

建议覆盖：小屏/横屏/辅助功能大字体/滚到底部，idle、pending、failure、匹配success、错UUID、历史success、错误JSON字段、确认与取消、复制完整JSON/系统分享，退出页面及后台停止轮询。未运行任何本地测试、语法检查或编译。

1.0.2 的祖先目录回归在每个远端场景执行：纯策略夹具覆盖确切路径+33:33+0755 正例，以及错路径、无真实路径、错误 UID/GID、末级、符号链接/普通文件/FIFO、非0755、组/其他可写及特殊位负例。此处只调用生产策略函数，不伪造 `fstat` 或修改真实系统路径。另以自身临时目录执行真实 `F_GETPATH`/`fstat`/`openat(O_NOFOLLOW)`：fallback 不覆盖 FD 路径、mobile/0700 末级仍接受、非0700末级拒绝、真实符号链接无法被无跟随打开、无效FD不能借fallback放行；既有真实普通文件拒绝及诊断导出断言保留。模拟器无法证明设备上的 UID33 系统容器 FD 或整段 RootHide 路径已通过。
