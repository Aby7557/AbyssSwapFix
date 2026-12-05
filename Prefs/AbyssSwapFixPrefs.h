#import <UIKit/UIKit.h>
#if !ABYSS_SWAPFIX_UI_TEST
#import <Preferences/PSViewController.h>
#endif

NS_ASSUME_NONNULL_BEGIN

// 生产与模拟器共同使用的唯一真实表格实现。
@interface AbyssSwapFixTableController : UITableViewController
// PreferenceLoader 的固定 selector；parent/root 弱引用，specifier 强引用。
@property (nonatomic, strong, nullable) id specifier;
@property (nonatomic, weak, nullable) id parentController;
@property (nonatomic, weak, nullable) id rootController;
- (instancetype)initForContentSize:(CGSize)size;
- (instancetype)initForContentSize:(CGSize)size parentController:(nullable id)parent;

#if ABYSS_SWAPFIX_UI_TEST
// 主线程调用；注入只替代磁盘输入，复用生产解析、状态机及 UITableView。
// status 完整遵循 Shared/AbyssSwapFixProtocol.h；nil 表示尚无报告。
// activeRequestID=nil 时，即使注入 success 也只作为历史报告显示。
- (void)AbyssSwapFixInjectStatusForTesting:(nullable NSDictionary *)status
                       activeRequestID:(nullable NSString *)requestID;
- (void)AbyssSwapFixInjectReadErrorForTesting:(NSString *)message;
- (void)AbyssSwapFixInjectSubmissionFailureForTesting:(NSDictionary *)diagnostic requestID:(NSString *)requestID;
- (NSDictionary *)AbyssSwapFixExportObject;
- (NSDictionary *)AbyssSwapFixPresentationForTesting;
#endif
@end

#if ABYSS_SWAPFIX_UI_TEST
// 测试入口继承相同真实表格，保留 harness 的 tableView/dataSource API。
@interface AbyssSwapFixPrefsController : AbyssSwapFixTableController
@end
#else
// PreferenceLoader 要求 PSViewController 子类；只包装，不复制表格或状态机。
@interface AbyssSwapFixPrefsController : PSViewController
- (instancetype)initForContentSize:(CGSize)size;
- (instancetype)initForContentSize:(CGSize)size parentController:(nullable id)parent;
@end
#endif

NS_ASSUME_NONNULL_END
