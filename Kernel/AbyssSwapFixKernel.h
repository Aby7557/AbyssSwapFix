#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 仅检查静态目标与系统身份；不加载动态库、不初始化内核原语。
/// ok 仅表示基础身份符合要求，不表示读取验证或扩容已经成功。
FOUNDATION_EXPORT NSDictionary *AbyssSwapFixCollectBasic(void);

/// 仅由真实 UID/EUID 均为 0 的常驻服务，在用户明确确认后调用。
/// libraryPath 应由服务使用 RootHide 官方 jbroot API 取得。
/// 初始化有映射交接副作用；之后仅使用 kreadbuf 进行读取检测。
/// 同一进程仅允许一次调用（包括失败）；返回后不得卸载已加载的原语库。
/// 返回统一的 JSON 安全字典：ok / message / stage / details。
FOUNDATION_EXPORT NSDictionary *AbyssSwapFixProbe(NSString *libraryPath);

FOUNDATION_EXPORT NSDictionary *AbyssSwapFixOperate(NSString *libraryPath, NSString *action);

NS_ASSUME_NONNULL_END
