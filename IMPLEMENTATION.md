# AbyssSwapFix 1.0.0 实现接口

目标仅 RootHide / iPhone16,2 / 21D61 / 官方 3.0.13-30 basebin lib；显示名 SwapFix 适配版，作者 Ty，包名 com.abyss.swapfix。不是原作者版本升级，不复用其可执行文件。

## 本轮交付边界
先交付可构建、带设置面板的「运行验证版」：默认不加载内核原语，用户点明确确认的“验证内核读取”后才请求 root 原语并读目标；不编入任何 kwrite / memorystatus优先级写入。验证成功只表示运行读取与身份匹配，不宣称已启用swap扩容。正式写入功能需依据这份真实运行验证结果另轮完成，面板必须直说“运行验证版，尚未启用扩容”。不制造外观可调实则无效的容量/保护开关。

## 文件分工与契约
- Kernel/AbyssSwapFixKernel.h/.m: 仅静态profile与受控读取验证模块。
  `NSDictionary *AbyssSwapFixCollectBasic(void);`
  `NSDictionary *AbyssSwapFixProbe(NSString *libraryPath);`
  Basic不dlopen、不初始化；Probe允许init但只调用kreadbuf，不解析或调用kwrite。所有输出JSON安全类型，不返回nil，`ok` NSNumber bool，`message`中文，`stage`字符串，`details`字典。
- Daemon/AbyssSwapFixDaemon.m: 常驻root服务；只读basic；通过mobile可写request.json接收 `{schema:1, action:"probe", requestID:<UUID>}`；输出status.json。request/status存 `jbroot("/var/mobile/Library/Application Support/AbyssSwapFix")`。目录mobile0700、request由mobile0600，status root0644，所有输入用O_NOFOLLOW+fstat约束大小/类型/uid；原子状态写入以目录fd，拒绝symlink。服务本体真实uid/euid均0。处理请求ID避免重复初始化，同一进程只接受一次probe，后续报告要求重启服务。每2秒检查request；对app关闭不自动重试初始化。启动输出基础信息。不调用kwrite，不改变Jetsam，不自动probe。
- Prefs/AbyssSwapFixPrefs.m: 唯一 UIKit 原生 UITableViewController 表格实现并支持动态字体；生产用 PSViewController 包装以满足 PreferenceLoader 父类检查，模拟器只隔离该私有框架包装。入口PreferenceLoader principal class AbyssSwapFixPrefsController；页面仅目标环境、说明、检测按钮、完整结果分享/复制、作者版本。检测按钮先alert说明“将申请内核读取原语，涉及进程映射初始化；不修改 swap/freezer 参数”，用户确认才原子写request；UI轮询status但绑定requestID防旧结果。用roothide.h jbroot对应路径。basic数据显示服务是否响应，不把仅库存在视为成功。图标默认齿轮生成。
- parent: Theos Makefile/CI/build scripts/package metadata、repo/Actions、报告交付。

共享路径可分别静态inline实现，所有自有函数/类以AbyssSwapFix前缀。中文注释，Foundation JSON错误都检查。只使用roothide官方API，不glob选择jbroot，不system/命令拼接。不执行本地测试/语法/构建，远端CI进行实际构建验包。不要引入hook，不注入SpringBoard。
