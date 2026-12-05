# SwapFix 适配版 · AbyssSwapFix 1.0.5

作者Ty，仅RootHide，目标iPhone16,2 / iOS17.3.1 (21D61)。本版新增真实受控App swap策略apply/原值恢复，不再只是读取诊断；但不扩大启动预留、不增加文件数，不宣称4GB可用或无限后台。

- 用户自行安装；本包不包含postinst等维护脚本，不自动bootstrap、关闭设置或申请原语。启动仅基础报告。
- 设置中可直接选择“启用 App swap 策略”，无需先安装另一诊断版。确认后验证官方库部署变换、内核UUID、当前已分配资源及已开启的freezer-swap前提；仅在通过时把一个固定4字节App swap字段从0写1并回读。缺前提明确拒绝，不强开freezer、不猜偏移。
- root原值事务日志保存在当前basebin的`.AbyssSwapFix-policy.json`，绑定同boot/UUID/slide；写失败尝试恢复，后续可单独确认“恢复策略原值”。不关闭freezer、不终止App、不改Jetsam；恢复不撤销已经发生的换页。卸载前先恢复；卸载服务不等于立即恢复参数。
- 初始化最多一次尝试，失败不自动重试；成功会话可继续处理明确确认的apply/restore，每次重验身份。没有确认不会写入，不重放启动前请求。
- “策略操作完成”仅指配置/恢复回读通过，不表示容量扩展已生效。真机安装、原语、压力下换页与后台效果未测。详见IMPLEMENTATION.md。
- unknown local profile仍隔离；不任意白名单hash，不忽略整段Mach-O头或签名。官方根ID归一化后仍需完整官方摘要一致。
- 本轮main仅构建CI工件，无tag/Release授权；实际交付以本次SHA的CI结果、SHA256SUMS与provenance为准。

下面为1.0.4及以前的历史背景，旧版“只读/单次请求”说明已被上述1.0.5契约取代。

---

# SwapFix 适配版 · AbyssSwapFix

**1.0.4 · 作者 Ty · 仅 RootHide · 运行验证版，尚未启用扩容。**

本项目是独立重写的运行验证工程，不是原作者版本升级，不复用或分发原版可执行文件、内核镜像、IPA、用户报告或设备截图。

## 实际交付功能与边界

- `AbyssSwapFixDaemon`：以真实 UID/EUID 0 运行的被动服务。启动仅采集基础信息，不加载内核原语；只有设置面板明确确认、提交合法 UUID 请求之后才尝试读取验证。
- 中文 PreferenceLoader 面板：显示环境、基础/运行报告及版本边界，提供确认后验证、复制完整 JSON、系统分享。没有外观可调实则无效的容量或保护开关。
- 本版不编入内核写入、Jetsam 优先级修改、swap/freezer 参数修改，不含 Hook、不注入 SpringBoard。
- 每个服务进程仅允许一次原语初始化尝试；失败不自动重试。读取成功只证明该次身份检查和读取路径通过，不代表 swap 扩容已经启用。
- 原语库的 `init` 涉及进程映射初始化，仍有副作用及失败风险；“受控读取”不等于“初始化零风险”。

## 支持范围

| 项目 | 范围 |
|---|---|
| 包标识 | `com.abyss.swapfix` |
| Debian 架构 | `iphoneos-arm64e`，RootHide |
| Mach-O 切片 | `arm64` + `arm64e` |
| 指定环境 | iPhone16,2 / iOS build 21D61 / 3.0.13-30 basebin 内容档案；来源与运行兼容性单独未验证 |
| 编译部署下限 | iOS 16.0；不代表该版本或其他设备已实测 |
| 作者、首版 | Ty / 1.0.0 |

工具安装到逻辑路径 `/usr/libexec/AbyssSwapFixDaemon`，面板安装到 `/Library/PreferenceBundles/AbyssSwapFixPrefs.bundle`。RootHide 由其官方工具链处理安装根；源码通过官方 `<roothide.h>` / `jbroot()` 解析逻辑路径，不搜索随机根目录。两个目标均显式链接 `libroothide`。

## 安装与使用

1. 下载**本次 CI 已验包**的 `com.abyss.swapfix_1.0.4_iphoneos-arm64e-roothide.deb`，核对同批 `SHA256SUMS`、`provenance.json` 与 `verification.json`。
2. 用户自行决定是否在匹配的 RootHide 环境安装。仓库和 CI 不连接设备、不自动安装。
3. 本包不含安装/卸载维护脚本，不主动 `killall Preferences`，不在安装时申请原语。launchd 配置 `RunAtLoad=true`、`KeepAlive=false`，启动只做基础报告；服务未加载时需用户通过已确认的越狱服务管理方式加载或在下一次正常加载 launchd 项目时启动。不要把无报告误认为已检测成功。
4. 升级到 1.0.4 后先关闭并重新打开设置、导出诊断；旧版磁盘报告不作为当前版结论。本版新增未知来源本地构建内容识别，但不自动重试、加载未知构建或改变初始化模式。匹配只说明内容，不说明来源认证、服务端运行身份或运行兼容性；识别到 local profile 会在加载前停止。不要为了查看新消息立即点击“验证内核读取”；是否另行确认尝试须由用户决定。仅打开页面/确认框不会发出请求。
5. 等待同 UUID 报告。失败、超时或旧报告不会自动重发。服务退出也不会由 KeepAlive 无限重启。若确需再次验证，用户须自行重启服务及设置进程并重新确认。
6. 无服务报告也可点击“复制诊断 JSON”或“系统分享诊断 JSON”。导出明确标注 `local_diagnostic`，包含设置进程身份、实际解析目标、读取/发布阶段的路径失败证据，以及请求是否发布、结果是否未知。有效服务报告仅单列在 `serviceReport`；本地诊断不冒充 daemon 报告或检测成功。
7. 目录安全错误不证明 daemon 未运行或初始化失败。先导出诊断，不要反复提交 UUID、修改系统目录权限或自行猜测随机 RootHide 路径。分享前检查诊断中的路径与设备信息，不将真实报告自动上传到本公开仓库。

### IPC 与权限

通信逻辑目录为 `/var/mobile/Library/Application Support/AbyssSwapFix`，经 RootHide `jbroot()` 转换。末级目录由 daemon 创建，mobile 所有、0700；请求由 mobile 写入且0600，状态由 root 写入且0644。实现执行目录 fd、`O_NOFOLLOW`、文件类型、所有者、大小和权限校验，拒绝不可信符号链接与目录替换。状态文件仅供展示，不构成授权凭据。请求 schema 与状态类型定义见 `Shared/AbyssSwapFixProtocol.h`。

1.0.2 只为已确认的系统祖先 `/private/var/containers/Bundle/Application` 增加精确例外：非末级、UID/GID=33/33、目录0755且无特殊位，且必须由已打开 FD 的 `F_GETPATH` 返回该路径。解析目标、调用者 fallback、路径别名、其他 UID 33 目录均不能获得例外；真实路径获取失败则拒绝例外。既有逐段 `openat`、inode 对照、符号链接信任边界与末级规则不变，也不执行 chmod/chown。首个失败点修正不代表整个 RootHide 链路可用；下一处如有拒绝仍须读取新诊断，不预先放宽。

### 未知来源构建内容档案（1.0.4）

- 本版补录精确 IPA 内容身份：`c524572487dd95be167eb84afe70821c5eed07c1eff25f3388f1ebce172100ab`；其中 basebin `934096fce588cb3143995a5436efae1aafefeabe978f51923e7b86963281b1a6` 与已分析安装 App 的 basebin 逐字一致。内容来源链到该 IPA，但没有下载链接或构建记录，故 `provenance=unknown/user_supplied`，不是官方认证。
- local profile 以四个部署样本的完整 SHA256/大小/UUID 做精确内容识别：libjailbreak `9e3fa506b4c25501cba0e7c24cf3185bf72c4b39dd0d32c45ea7d95e777e070e`/605552，libchoma `4db3ec4ffa96ae8d915aaff83385b8c22c716c49decf3526de5f1d6ff5ad41cb`/404960，libroothider `72aa5e4c437349adfa7db8160f699fc384626da5a0520f5ffa8a8602e0640bb2`/544240，libxpf `0f5268808906918a7f8a649bfcb5c5877fd54543d267350453fabcdb948c8b71`/457680。归档原始 SHA 单独记录，不能代替部署 SHA。
- 完整内容匹配、来源接受和运行时验证是三个独立结果。内容匹配不授权加载；识别到本地 profile 后在 `probe.localProfile.stop` 停止，`libraryLoaded=false`、`initializationAttempted=false`。未匹配不猜测来源。
- 服务端实际运行身份仍为 `unverified`：公开进程/映像信息不足以证明 PID1 的 UUID；launchdhook/boomerang 仅可作为磁盘 candidate，不把归档散列当部署散列。实现不读取 PID1、不注入、不 task_for_pid、不调用原语 RPC，也不要求重启来越过缺口。
- 面板只新增最小诊断行，显示本地构建、来源、服务端身份和初始化授权状态；不新增开关或截图流程。

### 文件校验诊断（1.0.3）

- `probe.files.open/stat/policy/identity/size/recheck` 分开报告打开、取属性、类型/所有者/可写位/单链接/大小边界、FD/路径身份和参考大小失败；路径和散列失败另有 `probe.path.*`、`probe.sha256.*` 阶段。
- `probe.details.fileDiagnostic` 含 `stage/object/check/expected/observed/errno/errnoMessage/classification`；系统调用记录现场 errno，策略/比较拒绝为 0。`libraryMetadata` 与散列成功后的 `fileEvidence` 保留实际 stat、预期/实测 SHA-256、读取字节数和上限。检查止于首个失败，不宣称后续检查通过。
- 主库不等于参考大小 605664 字节时，只有原有 root 所有、无组/其他可写、普通单链接、1..32 MiB 和初始 FD 身份核对通过，才在同一 FD 上做有界散列并前后复核。之后仍无条件返回失败，不进入 `dlopen` 或 init。大小边界外不做散列；散列期间 I/O 或身份失败优先记录真实故障，不伪造有效摘要。
- 大小或 SHA-256 与固定参考不匹配显示 `libraryBuildStatus=unknown_build`；它只表示未匹配已绑定参考，不认定损坏、恶意或官方身份，不把 App 版本名、SDK、UUID 或上传散列作为来源认证。现有四库散列不变，没有新增白名单。
- 既有面板失败消息直接显示对象、检查、预期/实测及 errno，完整结构保留在导出的 `serviceReport.probe.details`。无需新 UI 页面或协议 schema。单次 probe、加载前后 FD/路径/散列复核和原有初始化调用保持不变。
- 远端 `AbyssSwapFixFileDiagnosticsTests.m` 使用同一份生产文件校验函数与临时普通文件/合成 stat，覆盖大小、散列、权限、打开失败、符号链接和替换拒绝；不调用 Probe、目标库或 init。模拟器另验证 unknown_build 失败消息和导出证据；不新增截图。

## 构建与远端验收

遵循本项目约定：**不运行本地 doctor、测试、语法检查或编译；实际构建和验收由 macOS GitHub Actions 完成。**

- runner：`macos-15-intel`（macOS 15 x64）；Xcode 16.4。`macos-15` 当前映射到 arm64，曾因官方容量不足未获分配而失败；改用官方支持且预装 Xcode 16.4 的 Intel 标签，不改变目标 DEB 双切片或验收范围。
- Theos：`roothide/theos@958fea4f779943505b15b93c88bb4db8d97b346d`，子模块按 gitlink 固定。
- SDK：`theos/sdks@0222fd5413cf4b9af096f37b4621afa2688572f7` 中的 iPhoneOS16.5.sdk。
- 主工程和面板共用 `AbyssSwapFixBuild.mk`；Rootless/rootful 被明确拒绝。
- main/PR/手动 `publish=false`：只构建和上传工件，不创建 Release。
- `v*` 标签或手动 `publish=true`：全部构建、UIKit 验收和验包通过后才进入独立发布任务。标签必须等于 `v` + control 版本，必须指向本次 SHA；已有 Release 或其他 SHA 的旧标签一律拒绝覆盖。

远端执行的关键命令：

```sh
sh build.sh roothide
python3 scripts/run_ui.py
python3 scripts/package_tools.py verify --output artifacts/roothide
```

验包读取**最终实际 DEB**，校验严格路径清单、包版本/作者/依赖/架构、arm64+arm64e 真实 Mach-O 切片、禁止写入/Hook 符号、RootHide 动态库链接、daemon entitlements、root 所有权和安全权限、无维护脚本、无注入目录、launchd 被动服务、入口/Info 一致性及 29/58/87px 三倍率纯齿轮图标。验包不能替代真机安装、签名执行和 root 权限验证。

### UIKit 界面验收

`run_ui.py` 使用模拟器 SDK 直接将**真实 `Prefs/AbyssSwapFixPrefs.m`** 和 harness 编入 UIKit App，不复制 UI，不使用静态图片或 HTML 替身。`ABYSS_SWAPFIX_UI_TEST=1` 只隔离越狱路径及外部状态输入。

场景为 iPhone SE 3 尺寸小屏、横屏、辅助功能最大字体。断言覆盖真实 UIWindow/导航/UITableView、实际字体变大、文字截断和重叠、44pt 行区域、滚动到底部、历史成功隔离、UUID 匹配、等待/失败/成功态，以及真实确认弹窗在确认前不写请求。输出每场景 JSON、系统截图及页面状态截图；崩溃、超时、缺结果、断言失败均阻断发布。

**模拟器不能证明 PreferenceLoader 在设置进程中加载成功、真实设备权限正确、内核原语运行成功或扩容生效。** 面板需遵守具体 PreferenceLoader 的控制器入口约定：上游 `controllerForSpecifier:` 存在 `PSViewController` 子类检查，不能仅靠 `isController`/`NSPrincipalClass` 声称任意 `UITableViewController` 自动兼容。真实加载由真机单独验收。

### 工件

成功任务上传 `packages-roothide`：DEB、绑定当前 HEAD 的源码 ZIP、UIKit 截图/报告 ZIP、SHA256SUMS、provenance.json、verification.json。失败也尽可能上传 `ui-evidence` 与模拟器日志。发布任务重新校验完整工件清单、每个 SHA256 和当前源码提交，不拼接其他构建的旧产物。

目前测试状态以**对应提交的 Actions 结果**为准；本文没有预先声明构建或真机已通过。保留既有远端自动 UI 断言与截图工件；本轮不要求人工查看截图，不新增截图流程。真机未测项单独记录。

## 公开来源

- [RootHide 开发说明与 entitlement](https://github.com/roothide/Developer)
- [RootHide 官方 Theos](https://github.com/roothide/theos)
- [官方 RootHide 头文件](https://github.com/roothide/headers)
- [RootHide PreferenceLoader](https://github.com/roothide/PreferenceLoader)
- [Theos SDK 仓库](https://github.com/theos/sdks)

仓库只保存自行实现的源码、默认图标和公开来源说明。不提交设备内存内容、原厂内核二进制或用户隐私数据。
