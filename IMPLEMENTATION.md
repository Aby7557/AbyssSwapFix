# AbyssSwapFix 1.0.5 实现契约

仅RootHide / iPhone16,2 / 21D61 / 内核UUID5301F8A1-054D-31CB-BC1E-FF61B6C3E6CA。用户明确确认apply才初始化原语并尝试策略写入；启动、打开设置、安装均不自动执行。

## 允许的实际功能

`AbyssSwapFixOperate(path, action)`仅接受apply/restore；IPC仍精确3键schema/action/requestID，不接受地址、大小或任意值。唯一写点为已验证common中的memorystatus_swap_all_apps（静态VA0xfffffff02a5eeb48 + 已验证slide，4字节）。apply只允许原值0变1；restore仅接受同boot/UUID/slide的root原值日志。唯一写原语kwritebuf，其符号必须与已验证kreadbuf来自同一主库。所有读调用检查int状态。

apply必须先验证c_seg_bufsize/allocsize、segment总/内存limit、buffer VA长度、数组及buffer指针、文件上限和已开启的freezer-swap/freezer前提；还原当前预留可追踪文件范围，文件数不许超过该范围。写前重读这些稳定字段和目标原值。绝不提高文件上限或segment limit，不在线改变buffer步长，不调用freezer启停，不写Jetsam、预算或reclaim。预检是保守拒绝门控，不是可用容量承诺。

## 事务与恢复

原值日志`.AbyssSwapFix-policy.json`位于已验证的basebin root目录，root0600、单链接、O_NOFOLLOW、有界JSON；不放在mobile可写目录。先fsync prepared快照，再写入及回读，最后保存applied。任何写入/回读/最终日志失败均尝试回写原值并回读，保存restored/recovery_required。日志包含boot时间、UUID、slide、原值和资源预检；同boot未恢复日志不被新apply覆盖。另一个boot的日志不能用于restore。进程意外退出后用户可明确restore；不会启动时自动恢复或重放请求。恢复仅恢复策略值，不撤销已发生换页，也不清理冻结App。卸载不等于原值恢复，卸载前应明确恢复，重启后的状态由系统重新初始化。

## 库与会话

原有权限/单链接/32MiB上限/FD-inode前后核对保留。官方部署只归一化精确的section segname NUL后8字节根ID与CodeDirectory页0；逐页重新计算部署SHA256，再还原这两处后核完整官方摘要，其他字节必须完全相同。活跃根ID从官方jbroot路径解析；unknown local-profile继续在加载前隔离。每进程最多一次init尝试；成功后apply/restore复用会话，重新校验库、内核和gSystemInfo，失败不自动重试。

## UI与证据

保留原读取验证和JSON导出，新增原生独立确认的启用/恢复动作，未完成请求期间不发送另一请求，继续绑定UUID防旧成功。状态区分probe.complete与policy.complete；capacityExpanded/expansionEnabled始终false，policyApplied才表示受限配置回读通过。远端CI运行部署正反例、生产事务原语隔离回归、Theos双切片编译、严格验包和原有UIKit场景；不运行本地tests/语法/doctor/编译，不人工查图、不自动安装。版本1.0.5，无tag/Release授权。

## 参考项目

本轮git fetch确认weishifashao-cloud/swapfix-ios17 main仍为0dfa0ff57fe4de508c2a85fab7f78cc4c281a1d8，无更新，无LICENSE/COPYING。只参考既有思路，不复制其代码；未引入kread64忽错、候选猜地址、无回滚及配置容量冒充实测等行为。本实现不承诺4GB或无限后台，真机安装/原语/写入效果仍需用户明确操作后分层验证。
