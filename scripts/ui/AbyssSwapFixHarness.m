#import <UIKit/UIKit.h>
#import "../../Prefs/AbyssSwapFixPrefs.h"
#import "../../Shared/AbyssSwapFixProtocol.h"

// 此程序编入真实面板源文件，只隔离RootHide路径与磁盘输入；绝不模拟一份UI。
static NSUInteger AbyssSwapFixAssertions;
static NSMutableArray<NSString *> *AbyssSwapFixFailures;
static NSString *AbyssSwapFixScenario;
static NSString *AbyssSwapFixOutput;
static void AbyssSwapFixCheck(BOOL value, NSString *reason) {
    AbyssSwapFixAssertions++;
    if (!value) [AbyssSwapFixFailures addObject:reason];
}
static NSArray<UILabel *> *AbyssSwapFixLabels(UIView *view) {
    NSMutableArray *labels = NSMutableArray.array;
    if ([view isKindOfClass:UILabel.class]) [labels addObject:view];
    for (UIView *child in view.subviews) [labels addObjectsFromArray:AbyssSwapFixLabels(child)];
    return labels;
}
static void AbyssSwapFixCheckView(UIView *view) {
    AbyssSwapFixCheck(!view.hasAmbiguousLayout, [NSString stringWithFormat:@"歧义布局：%@",view.class]);
    for (UIView *child in view.subviews) AbyssSwapFixCheckView(child);
}
static NSDictionary *AbyssSwapFixFixture(NSString *state, NSString *request) {
    BOOL complete = [state isEqualToString:@"success"];
    NSDictionary *basic = @{@"ok":@YES,@"stage":@"basic",@"message":@"模拟器外部基础报告输入，不代表真机检测。",@"details":@{@"fixture":@YES}};
    NSDictionary *result = @{@"ok":@(complete),@"stage":complete ? @"probe.complete" : @"probe.fixture",@"message":@"模拟器外部报告输入：仅验证布局和状态解析，不代表真机内核读取。",@"details":@{@"fixture":@YES,@"kernelReadVerified":@(complete)}};
    return @{@"schema":@1,@"version":@"1.0.0",@"serviceID":@"10000000-0000-4000-8000-000000000001",@"state":state,@"requestID":request ?: (id)NSNull.null,@"updatedAt":@1700000000,@"probeConsumed":@YES,@"message":@"读取报告已完成。尚未启用扩容。",@"basic":basic,@"probe":result};
}
static void AbyssSwapFixScreenshot(UIWindow *window, NSString *suffix) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:window.bounds];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        (void)context; [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
    }];
    NSString *file = [AbyssSwapFixOutput stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.png",AbyssSwapFixScenario,suffix]];
    AbyssSwapFixCheck([UIImagePNGRepresentation(image) writeToFile:file atomically:YES], @"截图写入失败");
}
@interface AbyssSwapFixHarness : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) AbyssSwapFixPrefsController *panel;
@property(nonatomic,strong) UINavigationController *navigation;
@property(nonatomic) NSUInteger attempts;
@end
@implementation AbyssSwapFixHarness
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    (void)application; (void)options;
    AbyssSwapFixFailures=NSMutableArray.array;
    AbyssSwapFixScenario=NSProcessInfo.processInfo.environment[@"ABYSS_SCENARIO"] ?: @"small";
    AbyssSwapFixOutput=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    [[NSFileManager defaultManager] createDirectoryAtPath:AbyssSwapFixOutput withIntermediateDirectories:YES attributes:nil error:nil];
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.panel=[[AbyssSwapFixPrefsController alloc] init];
    self.navigation=[[UINavigationController alloc] initWithRootViewController:self.panel];
    self.window.rootViewController=self.navigation;
    [self.window makeKeyAndVisible];
    [self.panel loadViewIfNeeded];
    [self.panel AbyssSwapFixInjectStatusForTesting:nil activeRequestID:nil];
    if ([AbyssSwapFixScenario isEqualToString:@"large-type"]) {
        UITraitCollection *traits=[UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
        [self.navigation setOverrideTraitCollection:traits forChildViewController:self.panel];
        [NSNotificationCenter.defaultCenter postNotificationName:UIContentSizeCategoryDidChangeNotification object:nil];
    }
    [self AbyssSwapFixAwaitLayout];
    return YES;
}
- (void)AbyssSwapFixAwaitLayout {
    // 有条件的有界主队列等待，不使用嵌套runloop或把固定等待当作转场成功。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        [self.window layoutIfNeeded];
        BOOL landscape=[AbyssSwapFixScenario isEqualToString:@"landscape"];
        CGSize size=self.window.bounds.size;
        BOOL ready=self.panel.view.window && self.panel.tableView.bounds.size.height>40 && ((size.width>size.height)==landscape) && !self.navigation.transitionCoordinator;
        if (ready) [self AbyssSwapFixRun];
        else if (++self.attempts<100) [self AbyssSwapFixAwaitLayout];
        else { AbyssSwapFixCheck(NO,@"真实窗口方向/布局未在10秒内就绪"); [self AbyssSwapFixFinish]; }
    });
}
- (void)AbyssSwapFixLayoutRows {
    UITableView *table=self.panel.tableView;
    [table reloadData]; [table layoutIfNeeded];
    AbyssSwapFixCheck(table.numberOfSections==4,@"真实面板章节数错误");
    for (NSInteger section=0;section<table.numberOfSections;section++) {
        for (NSInteger row=0;row<[table numberOfRowsInSection:section];row++) {
            NSIndexPath *index=[NSIndexPath indexPathForRow:row inSection:section];
            [table scrollToRowAtIndexPath:index atScrollPosition:UITableViewScrollPositionTop animated:NO];
            [table layoutIfNeeded];
            UITableViewCell *cell=[table cellForRowAtIndexPath:index];
            AbyssSwapFixCheck(cell!=nil,@"滚动后真实cell不可达");
            AbyssSwapFixCheck(cell.bounds.size.height>=44,@"行点击区域不足44pt");
            AbyssSwapFixCheckView(cell.contentView);
            for (UILabel *label in AbyssSwapFixLabels(cell.contentView)) {
                if (!label.text.length || label.hidden) continue;
                CGSize needed=[label sizeThatFits:CGSizeMake(label.bounds.size.width,CGFLOAT_MAX)];
                AbyssSwapFixCheck(label.bounds.size.width>0 && needed.height<=label.bounds.size.height+2,[@"文字垂直截断：" stringByAppendingString:label.text]);
                CGRect rect=[label convertRect:label.bounds toView:cell.contentView];
                AbyssSwapFixCheck(CGRectContainsRect(CGRectInset(cell.contentView.bounds,-2,-2),rect),@"标签超出单元格边界");
            }
            if (cell.textLabel && cell.detailTextLabel) {
                CGRect a=[cell.textLabel convertRect:cell.textLabel.bounds toView:cell.contentView];
                CGRect b=[cell.detailTextLabel convertRect:cell.detailTextLabel.bounds toView:cell.contentView];
                AbyssSwapFixCheck(!CGRectIntersectsRect(CGRectInset(a,1,1),CGRectInset(b,1,1)),@"标题和正文重叠");
            }
        }
    }
    AbyssSwapFixCheck(table.contentSize.height>table.bounds.size.height,@"小屏/横屏/大字体应需要真实滚动");
    NSIndexPath *last=[NSIndexPath indexPathForRow:0 inSection:3];
    [table scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:NO]; [table layoutIfNeeded];
    CGRect rect=[table rectForRowAtIndexPath:last];
    AbyssSwapFixCheck(CGRectGetMaxY(rect)<=table.contentOffset.y+table.bounds.size.height-table.adjustedContentInset.bottom+2,@"底部关于行无法滚动完整显示");
}
- (NSString *)AbyssSwapFixStateTitle {
    NSIndexPath *index=[NSIndexPath indexPathForRow:0 inSection:1];
    UITableViewCell *cell=[self.panel tableView:self.panel.tableView cellForRowAtIndexPath:index];
    return cell.textLabel.text ?: @"";
}
- (void)AbyssSwapFixRun {
    CGSize size=self.window.bounds.size;
    if ([AbyssSwapFixScenario isEqualToString:@"small"]) AbyssSwapFixCheck(size.width<=375 && size.height<=667,@"未运行最窄小屏模拟器");
    if ([AbyssSwapFixScenario isEqualToString:@"landscape"]) AbyssSwapFixCheck(size.width>size.height && size.height<=375,@"非小屏横屏");
    NSString *request=@"20000000-0000-4000-8000-000000000002";
    NSString *old=@"30000000-0000-4000-8000-000000000003";
    [self AbyssSwapFixLayoutRows];
    AbyssSwapFixScreenshot(self.window,@"idle-bottom");
    [self.panel.tableView setContentOffset:CGPointMake(0,-self.panel.tableView.adjustedContentInset.top) animated:NO];
    [self.panel.tableView layoutIfNeeded];
    AbyssSwapFixScreenshot(self.window,@"idle");
    UITableViewCell *first=[self.panel.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    CGFloat point=first.textLabel.font.pointSize;
    if ([AbyssSwapFixScenario isEqualToString:@"large-type"]) {
        AbyssSwapFixCheck(point>30,@"大字体trait未改变实际标签字号");
        AbyssSwapFixCheck([self.panel.traitCollection.preferredContentSizeCategory isEqualToString:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge],@"面板trait不匹配");
    } else AbyssSwapFixCheck(point>=16 && point<=22,@"默认字号异常");
    [self.panel AbyssSwapFixInjectStatusForTesting:AbyssSwapFixFixture(@"success",old) activeRequestID:nil];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"尚未提交"],@"历史成功报告不应变成本次成功");
    [self.panel AbyssSwapFixInjectStatusForTesting:AbyssSwapFixFixture(@"success",old) activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"等待"],@"错误UUID未阻止旧成功结果");
    [self AbyssSwapFixLayoutRows]; AbyssSwapFixScreenshot(self.window,@"pending-bottom");
    [self.panel AbyssSwapFixInjectReadErrorForTesting:@"模拟器注入：服务报告读取失败，不自动重发。"];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"失败"],@"读取错误未进入失败态");
    [self AbyssSwapFixLayoutRows]; AbyssSwapFixScreenshot(self.window,@"failure-bottom");
    NSMutableDictionary *incomplete = [AbyssSwapFixFixture(@"success",request) mutableCopy];
    NSMutableDictionary *incompleteProbe = [incomplete[@"probe"] mutableCopy];
    incompleteProbe[@"stage"] = @"probe.library";
    incomplete[@"probe"] = incompleteProbe;
    [self.panel AbyssSwapFixInjectStatusForTesting:incomplete activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"失败"],@"仅库阶段却被显示为成功");
    incompleteProbe[@"stage"] = @"probe.complete";
    incompleteProbe[@"details"] = @{@"kernelReadVerified":@NO};
    [self.panel AbyssSwapFixInjectStatusForTesting:incomplete activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"失败"],@"未验证内核读取却被显示为成功");
    [self.panel AbyssSwapFixInjectStatusForTesting:AbyssSwapFixFixture(@"success",request) activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"成功"],@"匹配UUID成功态不可达");
    [self AbyssSwapFixLayoutRows]; AbyssSwapFixScreenshot(self.window,@"success-bottom");
    [self.panel.tableView setContentOffset:CGPointMake(0,-self.panel.tableView.adjustedContentInset.top) animated:NO]; [self.panel.tableView layoutIfNeeded];
    AbyssSwapFixScreenshot(self.window,@"success");
    [self.panel AbyssSwapFixInjectStatusForTesting:nil activeRequestID:nil];
    NSIndexPath *probe=[NSIndexPath indexPathForRow:0 inSection:2];
    [self.panel.tableView scrollToRowAtIndexPath:probe atScrollPosition:UITableViewScrollPositionTop animated:NO]; [self.panel.tableView layoutIfNeeded];
    [self.panel tableView:self.panel.tableView didSelectRowAtIndexPath:probe];
    [self AbyssSwapFixAwaitAlert];
}
- (void)AbyssSwapFixAwaitAlert {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIViewController *presented=self.panel.presentedViewController;
        if (presented.view.window && !presented.isBeingPresented) {
            AbyssSwapFixCheck([presented isKindOfClass:UIAlertController.class],@"验证操作未弹出原生确认框");
            if ([presented isKindOfClass:UIAlertController.class]) {
                UIAlertController *alert=(id)presented;
                AbyssSwapFixCheck(alert.actions.count==2,@"确认框必须含确认和取消");
                AbyssSwapFixCheck([alert.message containsString:@"init"] && [alert.message containsString:@"不修改"],@"缺少初始化风险与只读说明");
            }
            AbyssSwapFixScreenshot(self.window,@"confirmation");
            NSString *request=[AbyssSwapFixDirectoryPath() stringByAppendingPathComponent:@"request.json"];
            AbyssSwapFixCheck(![[NSFileManager defaultManager] fileExistsAtPath:request],@"仅打开确认框就写入了请求");
            [self.panel dismissViewControllerAnimated:NO completion:^{
                [self.panel.tableView setContentOffset:CGPointMake(0,-self.panel.tableView.adjustedContentInset.top) animated:NO];
                [self.panel.tableView layoutIfNeeded]; [self AbyssSwapFixFinish];
            }];
        } else if (++self.attempts<150) [self AbyssSwapFixAwaitAlert];
        else { AbyssSwapFixCheck(NO,@"确认框未在期限内显示"); [self AbyssSwapFixFinish]; }
    });
}
- (void)AbyssSwapFixFinish {
    NSDictionary *result=@{@"schema":@1,@"scenario":AbyssSwapFixScenario,@"passed":(AbyssSwapFixFailures.count==0 ? @YES : @NO),@"assertions":@(AbyssSwapFixAssertions),@"failures":AbyssSwapFixFailures,@"width":@(self.window.bounds.size.width),@"height":@(self.window.bounds.size.height),@"fontCategory":self.panel.traitCollection.preferredContentSizeCategory,@"states":@[@"idle",@"stale-success",@"pending",@"failure",@"success",@"confirmation"],@"isolation":@"RootHide路径和状态文件输入；生产面板、UITableView与原生确认框未替换"};
    NSError *error=nil;
    NSData *data=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:&error];
    NSString *file=[AbyssSwapFixOutput stringByAppendingPathComponent:[AbyssSwapFixScenario stringByAppendingString:@".json"]];
    if (!data || ![data writeToFile:file options:NSDataWritingAtomic error:&error]) NSLog(@"AbyssSwapFix harness output error %@",error);
}
@end
int main(int argc,char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(AbyssSwapFixHarness.class)); }
}
