#import <UIKit/UIKit.h>
#include <stdlib.h>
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
    return @{@"schema":@1,@"version":@"1.0.5",@"serviceID":@"10000000-0000-4000-8000-000000000001",@"state":state,@"requestID":request ?: (id)NSNull.null,@"updatedAt":@1700000000,@"probeConsumed":@YES,@"message":@"读取报告已完成。尚未启用扩容。",@"basic":basic,@"probe":result};
}
static void AbyssSwapFixScreenshot(UIWindow *window, NSString *suffix) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:window.bounds];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        (void)context; [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
    }];
    NSString *file = [AbyssSwapFixOutput stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.png",AbyssSwapFixScenario,suffix]];
    AbyssSwapFixCheck([UIImagePNGRepresentation(image) writeToFile:file atomically:YES], @"截图写入失败");
}
static void AbyssSwapFixTestAncestorPolicy(void) {
    // 纯策略夹具：模拟器不拥有该系统目录或 UID/GID 33，不能声称真机 FD 已通过。
    NSString *exact = @"/private/var/containers/Bundle/Application";
    struct stat fixture = {0};
    fixture.st_uid = 33; fixture.st_gid = 33; fixture.st_mode = S_IFDIR | 0755;
    AbyssSwapFixCheck(AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, exact), @"确切容器祖先策略未接受33:33/0755");
    AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, YES, exact), @"容器例外错误用于末级目录");
    AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, nil), @"无FD真实路径时仍授予例外");
    for (NSString *wrong in @[@"/var/containers/Bundle/Application", @"/private/var/containers/Bundle",
        @"/private/var/containers/Bundle/Application/child", @"/private/var/containers/Bundle/Application-other",
        @"/private/var/containers/Bundle/Application/", @"/private/var/containers/Bundle/./Application",
        @"/private/var/containers/Bundle/application", @"/tmp/Application"]) {
        AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, wrong), @"错误路径被当作确切系统祖先");
    }
    for (NSNumber *uid in @[@0, @501, @34]) {
        fixture.st_uid = uid.unsignedIntValue;
        AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, exact), @"容器例外未限定UID33");
    }
    fixture.st_uid = 33;
    for (NSNumber *gid in @[@0, @501, @34]) {
        fixture.st_gid = gid.unsignedIntValue;
        AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, exact), @"容器例外未限定GID33");
    }
    fixture.st_gid = 33;
    for (NSNumber *mode in @[@0700, @0750, @0754, @0775, @0757, @0777, @01755, @02755, @04755, @07755]) {
        fixture.st_mode = S_IFDIR | mode.unsignedIntValue;
        AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, exact), @"容器例外接受非0755、组/其他可写或特殊位");
    }
    for (NSNumber *type in @[@(S_IFLNK), @(S_IFREG), @(S_IFIFO)]) {
        fixture.st_mode = type.unsignedIntValue | 0755;
        AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, exact), @"容器例外接受链接或非目录类型");
    }
    fixture.st_mode = S_IFDIR | 0755;

    // 真实 FD 流程仅使用自身临时目录；不创建系统路径，不 chmod/chown，不伪造 fstat。
    char name[PATH_MAX];
    snprintf(name, sizeof(name), "%s", [NSTemporaryDirectory() stringByAppendingPathComponent:@"AbyssSwapFix-ancestor-XXXXXX"].fileSystemRepresentation);
    char *created = mkdtemp(name);
    AbyssSwapFixCheck(created != NULL, @"无法创建真实FD目录夹具");
    if (!created) return;
    int fd = open(name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    AbyssSwapFixCheck(fd >= 0, @"无法打开真实目录FD");
    if (fd >= 0) {
        NSString *opened = AbyssSwapFixFDPath(fd, exact);
        AbyssSwapFixCheck(opened != nil && ![opened isEqual:exact], @"FD真实路径被调用方fallback覆盖");
        AbyssSwapFixCheck(!AbyssSwapFixIsSystemContainerAncestor(&fixture, NO, opened), @"临时目录FD冒充系统容器");
        NSString *error = nil;
        AbyssSwapFixCheck(AbyssSwapFixCheckDirectoryWithDiagnostics(fd, YES, exact, @"directory.checkFinal", nil, &error), @"现有mobile/0700末级规则回归");
        AbyssSwapFixCheck(mkdirat(fd, "public", 0755) == 0, @"无法创建非0700末级夹具");
        int publicFD = openat(fd, "public", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        AbyssSwapFixCheck(publicFD >= 0, @"无法打开非0700末级FD");
        if (publicFD >= 0) {
            NSMutableDictionary *diagnostic = NSMutableDictionary.dictionary;
            AbyssSwapFixCheck(!AbyssSwapFixCheckDirectoryWithDiagnostics(publicFD, YES, exact, @"directory.checkFinal", diagnostic, &error), @"非0700末级未被拒绝");
            AbyssSwapFixCheck([diagnostic[@"pathFailure"][@"path"] isEqual:AbyssSwapFixFDPath(publicFD, nil)], @"诊断使用了伪造fallback而非真实FD路径");
            close(publicFD);
        }
        AbyssSwapFixCheck(symlinkat("public", fd, "link") == 0, @"无法创建真实符号链接夹具");
        struct stat entry = {0};
        AbyssSwapFixCheck(fstatat(fd, "link", &entry, AT_SYMLINK_NOFOLLOW) == 0 && S_ISLNK(entry.st_mode), @"真实链接元数据未保留链接类型");
        int linkFD = openat(fd, "link", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        AbyssSwapFixCheck(linkFD < 0, @"O_NOFOLLOW错误跟随真实目录链接");
        if (linkFD >= 0) close(linkFD);
        unlinkat(fd, "link", 0); unlinkat(fd, "public", AT_REMOVEDIR);
        close(fd);
    }
    rmdir(name);
    NSMutableDictionary *invalid = NSMutableDictionary.dictionary;
    NSString *error = nil;
    AbyssSwapFixCheck(!AbyssSwapFixCheckDirectoryWithDiagnostics(-1, NO, exact, @"directory.checkAncestor", invalid, &error) &&
        [invalid[@"pathFailure"][@"errno"] intValue] == EBADF, @"无效FD凭fallback获得兼容例外");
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
    AbyssSwapFixTestAncestorPolicy();
    CGSize size=self.window.bounds.size;
    if ([AbyssSwapFixScenario isEqualToString:@"small"]) AbyssSwapFixCheck(size.width<=375 && size.height<=667,@"未运行最窄小屏模拟器");
    if ([AbyssSwapFixScenario isEqualToString:@"landscape"]) AbyssSwapFixCheck(size.width>size.height && size.height<=375,@"非小屏横屏");
    NSString *request=@"20000000-0000-4000-8000-000000000002";
    NSString *old=@"30000000-0000-4000-8000-000000000003";
    NSDictionary *emptyExport = [self.panel AbyssSwapFixExportObject];
    NSDictionary *emptyPresentation = [self.panel AbyssSwapFixPresentationForTesting];
    AbyssSwapFixCheck([emptyPresentation[@"canCopy"] boolValue] && [emptyPresentation[@"canShare"] boolValue], @"无服务报告时诊断导出被禁用");
    AbyssSwapFixCheck([emptyExport[@"kind"] isEqual:@"local_diagnostic"] && emptyExport[@"serviceReport"] == NSNull.null, @"本地诊断冒充服务报告");
    AbyssSwapFixCheck([emptyExport[@"local"][@"resolvedTargetPath"] isEqual:AbyssSwapFixDirectoryPath()] &&
        [emptyExport[@"local"][@"identity"][@"uid"] unsignedIntValue] == getuid(), @"本地解析路径/实际身份遗漏");
    AbyssSwapFixCheck([emptyExport[@"local"][@"request"][@"writeState"] isEqual:@"notAttempted"] &&
        emptyExport[@"local"][@"request"][@"writeSucceeded"] == NSNull.null, @"尚未尝试被误报成写入成功或失败");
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
    NSMutableDictionary *basicOnly=[AbyssSwapFixFixture(@"idle",nil) mutableCopy];basicOnly[@"probe"]=NSNull.null;
    [self.panel AbyssSwapFixInjectStatusForTesting:basicOnly activeRequestID:nil];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"尚未提交"],@"真实基础报告的空probe必须安全展示");
    [self.panel AbyssSwapFixInjectStatusForTesting:AbyssSwapFixFixture(@"success",old) activeRequestID:nil];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"尚未提交"],@"历史成功报告不应变成本次成功");
    [self.panel AbyssSwapFixInjectStatusForTesting:AbyssSwapFixFixture(@"success",old) activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"等待"],@"错误UUID未阻止旧成功结果");
    [self AbyssSwapFixLayoutRows]; AbyssSwapFixScreenshot(self.window,@"pending-bottom");
    [self.panel AbyssSwapFixInjectReadErrorForTesting:@"模拟器注入：服务报告读取失败，不自动重发。"];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"失败"],@"读取错误未进入失败态");
    NSDictionary *unknown = [self.panel AbyssSwapFixExportObject][@"local"][@"request"];
    AbyssSwapFixCheck([unknown[@"writeSucceeded"] isEqual:@YES] && [unknown[@"result"] isEqual:@"unknown"], @"发布成功但读取失败应明确结果未知");
    [self AbyssSwapFixLayoutRows]; AbyssSwapFixScreenshot(self.window,@"failure-bottom");
    // 只增加既有流程中的消息/导出断言，不新增页面或截图。
    NSMutableDictionary *unknownBuild = [AbyssSwapFixFixture(@"failure",request) mutableCopy];
    NSDictionary *fileDiagnostic = @{@"stage": @"probe.files.size", @"object": @"libjailbreak.dylib",
        @"check": @"reference_size", @"expected": @605664, @"observed": @600000, @"errno": @0,
        @"errnoMessage": @"非系统调用错误", @"classification": @"unknown_build"};
    NSString *fileMessage = @"libjailbreak.dylib：reference_size 检查失败；expected=605664；observed=600000；errno=0。unknown_build：与固定参考构建不匹配，拒绝加载/初始化；不据此判断来源、损坏或恶意。";
    unknownBuild[@"message"] = fileMessage;
    NSDictionary *localProfile = @{@"profileId": @"abyss-swapfix-local-content-candidate-2026-11",
        @"profileMatched": @YES, @"primaryContentMatch": @YES,
        @"provenance": @{@"status": @"unknown", @"category": @"user_supplied", @"accepted": @NO},
        @"runtimeCompatibility": @"unverified", @"mode": @"nonPTE",
        @"serverRuntimeIdentity": @"unverified", @"libraryLoaded": @NO,
        @"initializationAuthorized": @NO, @"initializationAttempted": @NO};
    unknownBuild[@"probe"] = @{@"ok": @NO, @"stage": @"probe.files.size", @"message": fileMessage,
        @"details": @{@"libraryBuildStatus": @"unknown_build", @"libraryLoaded": @NO,
            @"initializationAttempted": @NO, @"fileDiagnostic": fileDiagnostic, @"localBuildProfile": localProfile}};
    [self.panel AbyssSwapFixInjectStatusForTesting:unknownBuild activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"失败"], @"未知构建不能显示成功");
    NSDictionary *filePresentation = [self.panel AbyssSwapFixPresentationForTesting];
    AbyssSwapFixCheck([filePresentation[@"message"] isEqual:fileMessage], @"面板丢失具体文件失败消息");
    UITableViewCell *fileCell = [self.panel tableView:self.panel.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    AbyssSwapFixCheck([fileCell.detailTextLabel.text containsString:@"unknown_build"] &&
        [fileCell.detailTextLabel.text containsString:@"errno=0"], @"真实状态cell未呈现未知构建和errno");
    UITableViewCell *profileCell = [self.panel tableView:self.panel.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:1]];
    AbyssSwapFixCheck([profileCell.detailTextLabel.text containsString:@"四库部署内容精确匹配"] &&
        [profileCell.detailTextLabel.text containsString:@"未知、未认证"] &&
        [profileCell.detailTextLabel.text containsString:@"服务端运行身份：未验证"] &&
        [profileCell.detailTextLabel.text containsString:@"initAttempted=false"], @"本地构建识别、来源和运行授权边界未呈现");
    NSDictionary *fileExport = [self.panel AbyssSwapFixExportObject];
    AbyssSwapFixCheck([fileExport[@"serviceReport"][@"probe"][@"details"][@"fileDiagnostic"] isEqual:fileDiagnostic], @"导出丢失结构化文件诊断");
    AbyssSwapFixCheck([NSJSONSerialization isValidJSONObject:fileExport], @"文件诊断导出不可编码");
    [self AbyssSwapFixLayoutRows];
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
    NSMutableDictionary *policy=[AbyssSwapFixFixture(@"success",request) mutableCopy];
    policy[@"probe"]=@{@"ok":@YES,@"stage":@"policy.complete",@"message":@"配置回读完成，非扩容证明",@"details":@{@"kernelReadVerified":@YES,@"policyApplied":@YES,@"expansionEnabled":@NO}};
    [self.panel AbyssSwapFixInjectStatusForTesting:policy activeRequestID:request];
    AbyssSwapFixCheck([[self AbyssSwapFixStateTitle] containsString:@"非扩容"],@"策略回读不得显示容量生效");
    NSString *validation=nil,*identifier=nil;
    for(NSString *action in @[@"apply",@"restore"]) AbyssSwapFixCheck(AbyssSwapFixValidateRequest(@{@"schema":@1,@"action":action,@"requestID":request},&identifier,&validation),@"受限操作协议不可达");
    AbyssSwapFixCheck(!AbyssSwapFixValidateRequest(@{@"schema":@1,@"action":@"apply",@"requestID":request,@"address":@0},&identifier,&validation),@"不得接受任意地址字段");
    [self AbyssSwapFixTestLocalDiagnostic];
}
- (void)AbyssSwapFixBeginConfirmation {
    [self.panel AbyssSwapFixInjectStatusForTesting:nil activeRequestID:nil];
    NSIndexPath *probe=[NSIndexPath indexPathForRow:0 inSection:2];
    [self.panel.tableView scrollToRowAtIndexPath:probe atScrollPosition:UITableViewScrollPositionTop animated:NO]; [self.panel.tableView layoutIfNeeded];
    [self.panel tableView:self.panel.tableView didSelectRowAtIndexPath:probe];
    [self AbyssSwapFixAwaitAlert];
}
- (void)AbyssSwapFixTestLocalDiagnostic {
    // 仅CI自身沙盒中的普通临时文件用于触发类型拒绝；不改系统目录权限。
    NSString *temporary = [NSTemporaryDirectory() stringByAppendingPathComponent:@"AbyssSwapFix-diagnostic-XXXXXX"];
    char name[PATH_MAX];
    snprintf(name, sizeof(name), "%s", temporary.fileSystemRepresentation);
    int fd = mkstemp(name);
    AbyssSwapFixCheck(fd >= 0, @"无法创建目录类型诊断夹具");
    NSMutableDictionary *diagnostic = [@{@"fixture": @YES, @"operation": @"request.openDirectory",
        @"resolvedTargetPath": AbyssSwapFixDirectoryPath()} mutableCopy];
    NSString *error = nil;
    struct stat st = {0};
    if (fd >= 0) {
        AbyssSwapFixCheck(fstat(fd, &st) == 0, @"无法读取夹具身份");
        AbyssSwapFixCheck(!AbyssSwapFixCheckDirectoryWithDiagnostics(fd, NO, nil, @"directory.checkAncestor", diagnostic, &error), @"普通文件未被目录策略拒绝");
        NSDictionary *failure = diagnostic[@"pathFailure"];
        AbyssSwapFixCheck([failure[@"path"] isEqual:AbyssSwapFixFDPath(fd, nil)], @"错误未包含实际打开路径");
        AbyssSwapFixCheck([failure[@"uid"] unsignedIntValue] == st.st_uid && [failure[@"gid"] unsignedIntValue] == st.st_gid &&
            [failure[@"modeOctal"] isEqual:[NSString stringWithFormat:@"%06o",(unsigned int)st.st_mode]], @"错误身份/八进制权限与真实stat不一致");
        AbyssSwapFixCheck([failure[@"errno"] isEqual:@0] && [failure[@"stage"] isEqual:@"directory.checkAncestor"], @"策略拒绝伪造errno或丢失阶段");
        close(fd); unlink(name);
    }
    diagnostic[@"error"] = error ?: @"CI夹具创建失败";
    diagnostic[@"writeSucceeded"] = @NO;
    [self.panel AbyssSwapFixInjectSubmissionFailureForTesting:diagnostic requestID:@"40000000-0000-4000-8000-000000000004"];
    NSDictionary *presentation = [self.panel AbyssSwapFixPresentationForTesting];
    NSDictionary *export = [self.panel AbyssSwapFixExportObject];
    AbyssSwapFixCheck(![presentation[@"canRequest"] boolValue] && [presentation[@"canCopy"] boolValue] && [presentation[@"canShare"] boolValue], @"发布失败后应禁止重发但允许导出");
    AbyssSwapFixCheck([presentation[@"message"] containsString:@"未发布"] && ![presentation[@"message"] containsString:@"已提交"], @"未发布的UUID被误报为已提交");
    AbyssSwapFixCheck([export[@"local"][@"request"][@"writeSucceeded"] isEqual:@NO] &&
        [export[@"local"][@"request"][@"result"] isEqual:@"unknown"] && export[@"serviceReport"] == NSNull.null, @"本地失败导出状态不准确");
    AbyssSwapFixCheck([export[@"local"][@"submission"][@"pathFailure"] isEqual:diagnostic[@"pathFailure"]], @"导出丢失路径失败证据");
    AbyssSwapFixCheck([NSJSONSerialization isValidJSONObject:export], @"本地诊断不可编码为JSON");
    [self AbyssSwapFixLayoutRows]; AbyssSwapFixScreenshot(self.window,@"local-diagnostic-bottom");
    [self.panel.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1] atScrollPosition:UITableViewScrollPositionTop animated:NO];
    [self.panel.tableView layoutIfNeeded]; AbyssSwapFixScreenshot(self.window,@"local-diagnostic");
    [self.panel tableView:self.panel.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:2]];
    self.attempts=0;
    [self AbyssSwapFixAwaitCopy];
}
- (void)AbyssSwapFixAwaitCopy {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIViewController *presented=self.panel.presentedViewController;
        if (presented.view.window && !presented.isBeingPresented) {
            AbyssSwapFixCheck([presented isKindOfClass:UIAlertController.class], @"复制诊断未完成反馈");
            NSData *data=[UIPasteboard.generalPasteboard.string dataUsingEncoding:NSUTF8StringEncoding];
            NSDictionary *copied=data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            AbyssSwapFixCheck([copied[@"kind"] isEqual:@"local_diagnostic"] && copied[@"serviceReport"]==NSNull.null &&
                [copied[@"local"][@"request"][@"writeSucceeded"] isEqual:@NO], @"复制动作没有导出准确的本地失败诊断");
            [self.panel dismissViewControllerAnimated:NO completion:^{
                NSIndexPath *share=[NSIndexPath indexPathForRow:2 inSection:2];
                [self.panel.tableView scrollToRowAtIndexPath:share atScrollPosition:UITableViewScrollPositionTop animated:NO];
                [self.panel.tableView layoutIfNeeded];
                [self.panel tableView:self.panel.tableView didSelectRowAtIndexPath:share];
                self.attempts=0; [self AbyssSwapFixAwaitShare];
            }];
        } else if (++self.attempts<100) [self AbyssSwapFixAwaitCopy];
        else { AbyssSwapFixCheck(NO,@"复制诊断未在期限内完成"); [self AbyssSwapFixFinish]; }
    });
}
- (void)AbyssSwapFixAwaitShare {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIViewController *presented=self.panel.presentedViewController;
        if (presented.view.window && !presented.isBeingPresented) {
            AbyssSwapFixCheck([presented isKindOfClass:UIActivityViewController.class], @"无报告时无法打开原生分享");
            AbyssSwapFixScreenshot(self.window,@"local-share");
            [self.panel dismissViewControllerAnimated:NO completion:^{
                self.attempts=0; [self AbyssSwapFixBeginConfirmation];
            }];
        } else if (++self.attempts<100) [self AbyssSwapFixAwaitShare];
        else { AbyssSwapFixCheck(NO,@"分享诊断未在期限内打开"); [self AbyssSwapFixFinish]; }
    });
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
                [self.panel.tableView layoutIfNeeded]; [self AbyssSwapFixBeginPolicyConfirmation:3];
            }];
        } else if (++self.attempts<150) [self AbyssSwapFixAwaitAlert];
        else { AbyssSwapFixCheck(NO,@"确认框未在期限内显示"); [self AbyssSwapFixFinish]; }
    });
}
- (void)AbyssSwapFixBeginPolicyConfirmation:(NSInteger)row {
    // 上个确认框由测试取消；不执行其确认handler，不提交原语请求。
    [self.panel setValue:@NO forKey:@"AbyssSwapFixConfirming"];
    [self.panel AbyssSwapFixInjectStatusForTesting:nil activeRequestID:nil];
    NSIndexPath *index=[NSIndexPath indexPathForRow:row inSection:2];
    [self.panel.tableView scrollToRowAtIndexPath:index atScrollPosition:UITableViewScrollPositionTop animated:NO];[self.panel.tableView layoutIfNeeded];
    [self.panel tableView:self.panel.tableView didSelectRowAtIndexPath:index];self.attempts=0;
    [self AbyssSwapFixAwaitPolicyAlert:row];
}
- (void)AbyssSwapFixAwaitPolicyAlert:(NSInteger)row {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIViewController *presented=self.panel.presentedViewController;
        if(presented.view.window && !presented.isBeingPresented) {
            AbyssSwapFixCheck([presented isKindOfClass:UIAlertController.class],@"策略操作必须原生确认");
            if([presented isKindOfClass:UIAlertController.class]) {UIAlertController *a=(id)presented;AbyssSwapFixCheck(a.actions.count==2 && [a.title containsString:(row==3?@"启用":@"恢复")],@"启用恢复确认不可区分");}
            NSString *request=[AbyssSwapFixDirectoryPath() stringByAppendingPathComponent:@"request.json"];
            AbyssSwapFixCheck(![[NSFileManager defaultManager] fileExistsAtPath:request],@"打开策略确认框不得发布请求");
            [self.panel dismissViewControllerAnimated:NO completion:^{if(row==3)[self AbyssSwapFixBeginPolicyConfirmation:4];else [self AbyssSwapFixFinish];}];
        }else if(++self.attempts<150)[self AbyssSwapFixAwaitPolicyAlert:row];
        else {AbyssSwapFixCheck(NO,@"策略确认框超时");[self AbyssSwapFixFinish];}
    });
}
- (void)AbyssSwapFixFinish {
    NSDictionary *result=@{@"schema":@1,@"scenario":AbyssSwapFixScenario,@"passed":(AbyssSwapFixFailures.count==0 ? @YES : @NO),@"assertions":@(AbyssSwapFixAssertions),@"failures":AbyssSwapFixFailures,@"width":@(self.window.bounds.size.width),@"height":@(self.window.bounds.size.height),@"fontCategory":self.panel.traitCollection.preferredContentSizeCategory,@"states":@[@"idle",@"stale-success",@"pending",@"failure",@"success",@"local-diagnostic",@"local-share",@"confirmation"],@"isolation":@"RootHide路径和状态文件输入；系统容器33:33/0755仅纯策略夹具，另测沙盒真实FD；生产面板、UITableView与原生确认框未替换"};
    NSError *error=nil;
    NSData *data=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:&error];
    NSString *file=[AbyssSwapFixOutput stringByAppendingPathComponent:[AbyssSwapFixScenario stringByAppendingString:@".json"]];
    if (!data || ![data writeToFile:file options:NSDataWritingAtomic error:&error]) NSLog(@"AbyssSwapFix harness output error %@",error);
}
@end
int main(int argc,char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(AbyssSwapFixHarness.class)); }
}
