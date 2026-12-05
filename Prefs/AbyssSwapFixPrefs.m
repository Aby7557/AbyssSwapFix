#import "AbyssSwapFixPrefs.h"
#import "../Shared/AbyssSwapFixProtocol.h"
#import <dispatch/dispatch.h>

// 只记录当前设置进程内的显式操作；绝不从磁盘 status 推导授权或自动发请求。
static NSString *AbyssSwapFixSubmittedRequestID;
static BOOL AbyssSwapFixSubmissionAttempted = NO;
// UUID 生成不等于发布成功；仅原子 rename 完成后才记录 published。
static NSString *AbyssSwapFixWriteState = @"notAttempted";
static NSDictionary *AbyssSwapFixSubmissionDiagnostic;

static NSMutableDictionary *AbyssSwapFixLocalObservation(NSString *operation) {
    return [@{@"operation": operation, @"observedAt": @(NSDate.date.timeIntervalSince1970),
        @"resolvedTargetPath": AbyssSwapFixDirectoryPath() ?: (id)NSNull.null,
        @"identity": @{@"uid": @(getuid()), @"euid": @(geteuid()), @"gid": @(getgid()),
            @"egid": @(getegid()), @"pid": @(getpid())},
        @"pathFailure": NSNull.null} mutableCopy];
}

@interface AbyssSwapFixTableController ()
@property (nonatomic, strong) NSTimer *AbyssSwapFixTimer;
@property (nonatomic, strong) dispatch_queue_t AbyssSwapFixIOQueue;
@property (nonatomic, strong) NSDictionary *AbyssSwapFixReport;
@property (nonatomic, strong) NSDictionary *AbyssSwapFixReadDiagnostic;
@property (nonatomic, copy) NSString *AbyssSwapFixActiveRequestID;
@property (nonatomic, copy) NSString *AbyssSwapFixDisplayState;
@property (nonatomic, copy) NSString *AbyssSwapFixOperation;
@property (nonatomic, copy) NSString *AbyssSwapFixDisplayMessage;
@property (nonatomic, strong) NSDate *AbyssSwapFixPendingSince;
@property (nonatomic) BOOL AbyssSwapFixVisible;
@property (nonatomic) BOOL AbyssSwapFixReading;
@property (nonatomic) BOOL AbyssSwapFixConfirming;
@property (nonatomic) BOOL AbyssSwapFixTestInput;
@property (nonatomic) NSUInteger AbyssSwapFixGeneration;
@end

@implementation AbyssSwapFixTableController

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (instancetype)initForContentSize:(CGSize)size {
    self = [self init];
    if (self) self.preferredContentSize = size;
    return self;
}
- (instancetype)initForContentSize:(CGSize)size parentController:(id)parent {
    self = [self initForContentSize:size];
    if (self) self.parentController = parent;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"SwapFix 适配版";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 88;
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.AbyssSwapFixIOQueue = dispatch_queue_create("com.abyss.swapfix.prefs.io", DISPATCH_QUEUE_SERIAL);
    self.AbyssSwapFixActiveRequestID = AbyssSwapFixSubmittedRequestID;
    self.AbyssSwapFixDisplayState = self.AbyssSwapFixActiveRequestID ? @"pending" : @"idle";
    self.AbyssSwapFixDisplayMessage = @"尚未读取服务报告。仅打开页面不会申请内核原语。";
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(AbyssSwapFixEnterBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(AbyssSwapFixBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(AbyssSwapFixContentSizeChanged:) name:UIContentSizeCategoryDidChangeNotification object:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.AbyssSwapFixVisible = YES;
    [self AbyssSwapFixStartPolling];
}
- (void)viewWillDisappear:(BOOL)animated {
    self.AbyssSwapFixVisible = NO;
    [self AbyssSwapFixStopPolling];
    [super viewWillDisappear:animated];
}
- (void)dealloc {
    [_AbyssSwapFixTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)AbyssSwapFixEnterBackground:(NSNotification *)notification {
    (void)notification;
    [self AbyssSwapFixStopPolling];
}
- (void)AbyssSwapFixBecomeActive:(NSNotification *)notification {
    (void)notification;
    if (self.AbyssSwapFixVisible) [self AbyssSwapFixStartPolling];
}
- (void)AbyssSwapFixContentSizeChanged:(NSNotification *)notification {
    (void)notification;
    [self.tableView reloadData];
}
- (void)AbyssSwapFixStartPolling {
    if (self.AbyssSwapFixTimer || self.AbyssSwapFixTestInput) return;
    [self AbyssSwapFixPoll];
    __weak typeof(self) weakSelf = self;
    self.AbyssSwapFixTimer = [NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        [weakSelf AbyssSwapFixPoll];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.AbyssSwapFixTimer forMode:NSRunLoopCommonModes];
}
- (void)AbyssSwapFixStopPolling {
    [self.AbyssSwapFixTimer invalidate];
    self.AbyssSwapFixTimer = nil;
    self.AbyssSwapFixGeneration += 1;
    self.AbyssSwapFixReading = NO;
}
- (void)AbyssSwapFixPoll {
    if (self.AbyssSwapFixReading || self.AbyssSwapFixTestInput || !self.AbyssSwapFixVisible) return;
    self.AbyssSwapFixReading = YES;
    NSUInteger generation = self.AbyssSwapFixGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.AbyssSwapFixIOQueue, ^{
        @autoreleasepool {
            NSString *error = nil;
            NSDictionary *report = nil;
            NSMutableDictionary *diagnostic = AbyssSwapFixLocalObservation(@"status.read");
            int fd = AbyssSwapFixOpenDirectoryWithDiagnostics(YES, diagnostic, &error);
            if (fd >= 0) {
                BOOL missing = NO;
#if ABYSS_SWAPFIX_UI_TEST
                uid_t statusOwner = getuid();
#else
                uid_t statusOwner = 0;
#endif
                report = AbyssSwapFixReadJSONWithDiagnostics(fd, "status.json", statusOwner, 0644,
                    AbyssSwapFixStatusLimit, &missing, diagnostic, &error);
                diagnostic[@"statusFileMissing"] = @(missing);
                if (missing) error = @"尚无服务报告，无法据此判断服务是否运行；不会自动请求验证。";
                close(fd);
            }
            diagnostic[@"error"] = error ?: (id)NSNull.null;
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf || strongSelf.AbyssSwapFixGeneration != generation || !strongSelf.AbyssSwapFixVisible) return;
                strongSelf.AbyssSwapFixReading = NO;
                strongSelf.AbyssSwapFixReadDiagnostic = [diagnostic copy];
                [strongSelf AbyssSwapFixReceiveReport:report error:error];
            });
        }
    });
}

- (void)AbyssSwapFixReceiveReport:(NSDictionary *)report error:(NSString *)error {
    if (report && !AbyssSwapFixValidateStatus(report)) {
        error = @"报告字段或类型不符合协议，未将其解释为检测成功。";
        report = nil;
    }
    self.AbyssSwapFixReport = report;
    if (self.AbyssSwapFixActiveRequestID && ![AbyssSwapFixWriteState isEqualToString:@"published"]) {
        BOOL failed = [AbyssSwapFixWriteState isEqualToString:@"notPublished"];
        self.AbyssSwapFixDisplayState = failed ? @"failure" : @"pending";
        NSString *submissionError = AbyssSwapFixSubmissionDiagnostic[@"error"];
        if (![submissionError isKindOfClass:NSString.class]) submissionError = nil;
        self.AbyssSwapFixDisplayMessage = failed ?
            [NSString stringWithFormat:@"%@ 本次请求未发布；UUID 仅为尝试标识。本设置进程不再重试。服务是否运行未知。%@",
                submissionError ?: @"请求写入失败。", error ? [@"\n最新读取：" stringByAppendingString:error] : @""] :
            @"请求提交结果尚未确认，不会重复发送；服务状态未知。";
    } else if (error) {
        self.AbyssSwapFixDisplayState = @"failure";
        self.AbyssSwapFixDisplayMessage = self.AbyssSwapFixActiveRequestID ?
            [error stringByAppendingString:@" 请求文件已发布，但服务处理结果未知；不会自动重发。"] : error;
    } else if (!report) {
        self.AbyssSwapFixDisplayState = self.AbyssSwapFixActiveRequestID ? @"pending" : @"idle";
        self.AbyssSwapFixDisplayMessage = @"暂无报告；不会自动申请内核原语。";
    } else if (!self.AbyssSwapFixActiveRequestID) {
        self.AbyssSwapFixDisplayState = @"idle";
        self.AbyssSwapFixDisplayMessage = @"已读取基础/历史报告，仅供展示。本页面尚未提交验证；报告不构成授权，也不能证明服务当前在线。";
    } else if (![AbyssSwapFixUUID(report[@"requestID"]) isEqualToString:self.AbyssSwapFixActiveRequestID]) {
        self.AbyssSwapFixDisplayState = @"pending";
        self.AbyssSwapFixDisplayMessage = @"等待与本次 UUID 匹配的报告。已忽略其他请求或旧报告的成功状态，不会重发。";
    } else {
        NSString *state = report[@"state"];
        self.AbyssSwapFixDisplayState = [state isEqualToString:@"idle"] ? @"pending" : state;
        self.AbyssSwapFixDisplayMessage = report[@"message"];
        if ([state isEqualToString:@"success"]) {
            self.AbyssSwapFixDisplayMessage = [self.AbyssSwapFixDisplayMessage stringByAppendingString:
                @" 报告仅描述已完成步骤，不代表容量扩展或真机压力效果已实测。"];
        }
    }
    if ([self.AbyssSwapFixDisplayState isEqualToString:@"pending"] && self.AbyssSwapFixPendingSince &&
        -self.AbyssSwapFixPendingSince.timeIntervalSinceNow > 90) {
        self.AbyssSwapFixDisplayState = @"failure";
        self.AbyssSwapFixDisplayMessage = @"等待结果超过 90 秒。服务可能仍在运行；继续被动读取结果，不会重发请求或再次初始化。";
    }
    [self.tableView reloadData];
}

- (NSArray<NSArray<NSDictionary *> *> *)AbyssSwapFixRows {
    NSDictionary *titles = @{@"idle": @"尚未提交验证", @"pending": @"等待 / 正在验证", @"failure": @"未完成 / 验证失败", @"success": @"本次读取验证成功（报告）"};
    NSString *stateTitle = titles[self.AbyssSwapFixDisplayState ?: @"idle"] ?: @"状态未知";
    if([self.AbyssSwapFixReport[@"probe"][@"stage"] isEqual:@"policy.complete"] && [self.AbyssSwapFixDisplayState isEqual:@"success"]) stateTitle=@"策略操作完成（非扩容证明）";
    NSDictionary *basicReport = [self.AbyssSwapFixReport[@"basic"] isKindOfClass:NSDictionary.class] ? self.AbyssSwapFixReport[@"basic"] : nil;
    NSString *basic = basicReport[@"message"] ?: @"尚无可用基础报告。";
    NSDictionary *probe = [self.AbyssSwapFixReport[@"probe"] isKindOfClass:NSDictionary.class] ? self.AbyssSwapFixReport[@"probe"] : nil;
    NSDictionary *probeDetails = [probe[@"details"] isKindOfClass:NSDictionary.class] ? probe[@"details"] : nil;
    NSDictionary *profile = [probeDetails[@"localBuildProfile"] isKindOfClass:NSDictionary.class] ? probeDetails[@"localBuildProfile"] : nil;
    NSString *profileSummary = @"本地构建内容档案：尚未检查\n来源：未认证；服务端运行身份：未验证\n初始化：未授权；未加载、未尝试。";
    if (profile) {
        BOOL matched = [profile[@"profileMatched"] boolValue];
        BOOL primaryMatched = [profile[@"primaryContentMatch"] boolValue];
        NSString *content = matched ? @"四库部署内容精确匹配（仅内容身份）" :
            (primaryMatched ? @"主库候选匹配；完整四库档案未匹配或未完成" : @"档案内容不匹配或证据不完整");
        profileSummary = [NSString stringWithFormat:@"本地构建内容：%@\n来源：未知、未认证\n服务端运行身份：未验证\n初始化：未授权；libraryLoaded=false、initAttempted=false。", content];
    }
    if([probeDetails[@"provenanceAccepted"] boolValue]) profileSummary=[NSString stringWithFormat:@"官方四库：完整官方摘要或严格部署还原通过\n本次初始化：%@；已加载：%@\n服务端PID1运行身份仍未单独验证。",[probeDetails[@"initializationAttempted"] boolValue]?@"已尝试":@"复用已验证会话",[probeDetails[@"libraryLoaded"] boolValue]?@"是":@"否"];
    NSString *request = self.AbyssSwapFixActiveRequestID ?: @"未提交";
    NSString *version = [[NSBundle bundleForClass:self.class] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (![version isKindOfClass:NSString.class] || !version.length) version = AbyssSwapFixVersion;
    NSString *(^limited)(NSString *) = ^NSString *(NSString *text) {
        return text.length > 1500 ? [[text substringToIndex:1500] stringByAppendingString:@"…（完整内容见 JSON）"] : text;
    };
    return @[
        @[@{@"title": @"现有资源内的 App swap 策略", @"detail": @"启用将先验证官方库、目标内核、已分配资源及子系统前提，再限定写入一个策略字段并回读。可恢复原值；不扩大启动预留、不增加文件数、不改freezer/Jetsam，不能保证4GB或无限后台。"},
          @{@"title": @"仅面向指定环境", @"detail": @"RootHide · iPhone16,2\niOS 构建 21D61\n3.0.13-30 basebin 内容档案；来源状态单独核验\n其他设备、系统或库版本不在本次适配范围。"}],
        @[@{@"title": stateTitle, @"detail": limited(self.AbyssSwapFixDisplayMessage ?: @"正在读取报告。")},
          @{@"title": @"基础报告与请求标识", @"detail": [NSString stringWithFormat:@"%@\n本次 UUID：%@\n磁盘报告仅展示，不作为授权。", limited(basic), request]},
          @{@"title": @"本地构建与运行身份", @"detail": profileSummary}],
        @[@{@"title": @"验证内核读取", @"detail": @"需再次明确确认。每个服务进程仅尝试一次；仅打开页面不会触发。", @"action": @"probe"},
          @{ @"title": @"复制诊断 JSON", @"detail": @"无服务报告也可导出本地诊断；不是 daemon 报告，不表示验证成功。", @"action": @"copy"},
          @{ @"title": @"系统分享诊断 JSON", @"detail": @"本地诊断与服务报告（如有）分开标注。分享前请检查实际路径、身份及设备信息。", @"action": @"share"},
          @{@"title":@"启用 App swap 策略",@"detail":@"非容量滑条。严格预检后仅在当前预留范围内应用；缺前提直接拒绝，不强开freezer。",@"action":@"apply"},
          @{@"title":@"恢复策略原值",@"detail":@"仅接受同boot、内核及slide绑定的root快照。不调用freezer关闭，不强制清理App。",@"action":@"restore"}],
        @[@{@"title": @"SwapFix 适配版", @"detail": [NSString stringWithFormat:@"作者 Ty · 版本 %@\n这是独立适配的受控策略实现，不是原作者版本升级。", version]}]
    ];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    return (NSInteger)[self AbyssSwapFixRows][(NSUInteger)section].count;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    return @[@"版本边界与目标环境", @"检测状态", @"手动操作", @"关于"][(NSUInteger)section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    if (section == 1) return @"页面可见时每 2 秒被动读取；离开页面或进入后台即停止轮询。旧报告不代表本次检测成功。";
    if (section == 2) return @"读取验证不自动重试。启用和恢复每次均需单独确认；请求待处理期间不能提交另一操作。原语初始化失败需手动重启服务；已成功会话复用原语但重新校验身份。";
    return nil;
}
- (BOOL)AbyssSwapFixActionEnabled:(NSString *)action {
    if ([action isEqualToString:@"probe"]) return !AbyssSwapFixSubmissionAttempted && !self.AbyssSwapFixActiveRequestID && !self.AbyssSwapFixConfirming;
    if([@[@"apply",@"restore"] containsObject:action]) return !self.AbyssSwapFixConfirming && ![self.AbyssSwapFixDisplayState isEqual:@"pending"];
    return [@[@"copy", @"share"] containsObject:action];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"AbyssSwapFixCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"AbyssSwapFixCell"];
    NSDictionary *row = [self AbyssSwapFixRows][(NSUInteger)indexPath.section][(NSUInteger)indexPath.row];
    NSString *action = row[@"action"];
    BOOL enabled = action && [self AbyssSwapFixActionEnabled:action];
    cell.textLabel.text = row[@"title"];
    cell.detailTextLabel.text = row[@"detail"];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:self.traitCollection];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:self.traitCollection];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.lineBreakMode = NSLineBreakByWordWrapping;
    cell.detailTextLabel.lineBreakMode = NSLineBreakByWordWrapping;
    cell.textLabel.textColor = action ? (enabled ? self.view.tintColor : UIColor.tertiaryLabelColor) : UIColor.labelColor;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessoryType = enabled ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.accessibilityIdentifier = action ? [@"AbyssSwapFix.action." stringByAppendingString:action] :
        [NSString stringWithFormat:@"AbyssSwapFix.info.%ld.%ld", (long)indexPath.section, (long)indexPath.row];
    cell.accessibilityTraits = action ? (UIAccessibilityTraitButton | (enabled ? 0 : UIAccessibilityTraitNotEnabled)) : UIAccessibilityTraitStaticText;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *action = [self AbyssSwapFixRows][(NSUInteger)indexPath.section][(NSUInteger)indexPath.row][@"action"];
    if (!action || ![self AbyssSwapFixActionEnabled:action]) return;
    if ([action isEqualToString:@"probe"]) [self AbyssSwapFixConfirmProbe];
    else if([@[@"apply",@"restore"] containsObject:action]) [self AbyssSwapFixConfirmPolicy:action];
    else [self AbyssSwapFixExportJSON:[action isEqualToString:@"share"] sourceIndexPath:indexPath];
}

- (void)AbyssSwapFixNotice:(NSString *)message {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"SwapFix 适配版" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)AbyssSwapFixConfirmProbe {
    if (![self AbyssSwapFixActionEnabled:@"probe"] || self.presentedViewController) return;
    self.AbyssSwapFixConfirming = YES;
    [self.tableView reloadData];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"确认验证内核读取？"
        message:@"将申请内核读取原语，并调用库的 init。init 涉及进程映射初始化，存在副作用与失败风险。\n\n仅执行受控读取，不修改 swap/freezer 参数，不写 Jetsam，也不会启用扩容。每个服务进程仅尝试一次，失败不会自动重试。"
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        (void)action;
        weakSelf.AbyssSwapFixConfirming = NO;
        [weakSelf.tableView reloadData];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"我已了解，开始验证" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        (void)action;
        weakSelf.AbyssSwapFixConfirming = NO;
        [weakSelf AbyssSwapFixSubmitConfirmedProbe];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)AbyssSwapFixConfirmPolicy:(NSString *)operation {
    if(![self AbyssSwapFixActionEnabled:operation] || self.presentedViewController)return;
    self.AbyssSwapFixConfirming=YES;[self.tableView reloadData];
    BOOL restore=[operation isEqual:@"restore"];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:restore?@"确认恢复策略原值？":@"确认启用 App swap 策略？" message:restore?@"仅恢复本boot受控策略快照；无法撤销已经发生的换页。不会关闭freezer、清理App或修改Jetsam。":@"将加载已验证官方库并申请原语（初始化有映射副作用），读取目标内核和当前预留。仅在前提满足时，把一个App swap策略字段设为1，并保存root原值日志、回读与失败恢复。不会扩大启动容量或文件上限，不保证4GB可用；缺前提将明确拒绝。" preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){(void)a;weakSelf.AbyssSwapFixConfirming=NO;[weakSelf.tableView reloadData];}]];
    [alert addAction:[UIAlertAction actionWithTitle:restore?@"确认恢复":@"确认启用" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){(void)a;typeof(self) strong=weakSelf;if(!strong)return;strong.AbyssSwapFixConfirming=NO;strong.AbyssSwapFixOperation=operation;AbyssSwapFixSubmissionAttempted=NO;strong.AbyssSwapFixActiveRequestID=nil;[strong AbyssSwapFixSubmitConfirmedProbe];}]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)AbyssSwapFixSubmitConfirmedProbe {
    if (AbyssSwapFixSubmissionAttempted || self.AbyssSwapFixActiveRequestID) return;
    AbyssSwapFixSubmissionAttempted = YES;
    AbyssSwapFixWriteState = @"inProgress";
    NSString *requestID = NSUUID.UUID.UUIDString;
    AbyssSwapFixSubmittedRequestID = requestID;
    self.AbyssSwapFixActiveRequestID = requestID;
    self.AbyssSwapFixPendingSince = NSDate.date;
    self.AbyssSwapFixDisplayState = @"pending";
    self.AbyssSwapFixDisplayMessage = @"正在提交本次明确确认的请求；不会自动重发。";
    [self.tableView reloadData];
    NSString *operation=self.AbyssSwapFixOperation ?: @"probe";
    self.AbyssSwapFixOperation=nil;
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.AbyssSwapFixIOQueue, ^{
        @autoreleasepool {
            NSString *error = nil;
            BOOL ok = NO;
            NSMutableDictionary *diagnostic = AbyssSwapFixLocalObservation(@"request.identity");
            if (getuid() != AbyssSwapFixMobileUID() || geteuid() != AbyssSwapFixMobileUID()) {
                error = @"设置面板不是预期的 mobile 身份，已拒绝发送。";
            } else {
                diagnostic[@"operation"] = @"request.openDirectory";
                int fd = AbyssSwapFixOpenDirectoryWithDiagnostics(YES, diagnostic, &error);
                if (fd >= 0) {
                    diagnostic[@"operation"] = @"request.writeJSON";
                    NSDictionary *request = @{@"schema": @1, @"action": operation, @"requestID": requestID};
                    ok = AbyssSwapFixWriteJSONWithDiagnostics(fd, "request.json", request, 0600, AbyssSwapFixRequestLimit, diagnostic, &error);
                    close(fd);
                }
            }
            diagnostic[@"error"] = error ?: (id)NSNull.null;
            diagnostic[@"writeSucceeded"] = @(ok);
            dispatch_async(dispatch_get_main_queue(), ^{
                // 控制器离开后仍保留结果；重进页面不能把失败的尝试误报成已提交。
                AbyssSwapFixWriteState = ok ? @"published" : @"notPublished";
                AbyssSwapFixSubmissionDiagnostic = [diagnostic copy];
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.AbyssSwapFixDisplayState = ok ? @"pending" : @"failure";
                strongSelf.AbyssSwapFixDisplayMessage = ok ? @"请求文件已发布，等待同 UUID 的服务报告；服务处理结果未知，不会重复发送。" :
                    [(error ?: @"请求发送失败。") stringByAppendingString:@" 本次请求未发布；UUID 仅为尝试标识。本设置进程不再重试。服务是否运行未知。"];
                [strongSelf.tableView reloadData];
                if (ok) [strongSelf AbyssSwapFixPoll];
            });
        }
    });
}

- (NSDictionary *)AbyssSwapFixExportObject {
    BOOL published = [AbyssSwapFixWriteState isEqualToString:@"published"];
    BOOL notPublished = [AbyssSwapFixWriteState isEqualToString:@"notPublished"];
    BOOL matching = self.AbyssSwapFixActiveRequestID &&
        [AbyssSwapFixUUID(self.AbyssSwapFixReport[@"requestID"]) isEqualToString:self.AbyssSwapFixActiveRequestID];
    NSString *outcome = @"unknown";
    if (published && matching && [@[@"success", @"failure"] containsObject:self.AbyssSwapFixReport[@"state"]])
        outcome = [@"reported_" stringByAppendingString:self.AbyssSwapFixReport[@"state"]];
    NSMutableDictionary *local = AbyssSwapFixLocalObservation(@"export.snapshot");
    local[@"lastRead"] = self.AbyssSwapFixReadDiagnostic ?: (id)NSNull.null;
    local[@"submission"] = AbyssSwapFixSubmissionDiagnostic ?: (id)NSNull.null;
    local[@"request"] = @{@"requestID": self.AbyssSwapFixActiveRequestID ?: (id)NSNull.null,
        @"attemptedInThisProcess": @(AbyssSwapFixSubmissionAttempted), @"writeState": AbyssSwapFixWriteState,
        @"writeSucceeded": published ? @YES : (notPublished ? @NO : (id)NSNull.null),
        @"result": outcome, @"automaticResend": @NO};
    local[@"displayState"] = self.AbyssSwapFixDisplayState ?: @"idle";
    local[@"displayMessage"] = self.AbyssSwapFixDisplayMessage ?: @"尚未读取";
    return @{@"localDiagnosticSchema": @1, @"kind": @"local_diagnostic", @"source": @"preferences_process",
        @"version": AbyssSwapFixVersion, @"generatedAt": @(NSDate.date.timeIntervalSince1970),
        @"notice": @"本文件由设置面板生成，不是 daemon 报告，不代表验证成功或服务在线。serviceReport 仅附上通过协议校验的磁盘报告；实际路径与身份可能涉及隐私。",
        @"serviceLiveness": @"unknown", @"local": local,
        @"serviceReport": self.AbyssSwapFixReport ?: (id)NSNull.null};
}

- (void)AbyssSwapFixExportJSON:(BOOL)share sourceIndexPath:(NSIndexPath *)indexPath {
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:[self AbyssSwapFixExportObject]
        options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:&error];
    NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (error || !text) { [self AbyssSwapFixNotice:@"完整报告 JSON 编码失败，未导出。"]; return; }
    if (!share) {
        UIPasteboard.generalPasteboard.string = text;
        [self AbyssSwapFixNotice:@"已复制本地诊断 JSON（含服务报告附录，如有）。这不是 daemon 报告或验证成功证明。"]; return;
    }
    if (self.presentedViewController) return;
    UIActivityViewController *controller = [[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
    UIPopoverPresentationController *popover = controller.popoverPresentationController;
    if (popover) {
        popover.sourceView = self.tableView;
        popover.sourceRect = [self.tableView rectForRowAtIndexPath:indexPath];
        popover.permittedArrowDirections = UIPopoverArrowDirectionAny;
    }
    [self presentViewController:controller animated:YES completion:nil];
}

#if ABYSS_SWAPFIX_UI_TEST
- (void)AbyssSwapFixInjectStatusForTesting:(NSDictionary *)status activeRequestID:(NSString *)requestID {
    NSAssert(NSThread.isMainThread, @"测试注入必须在主线程执行");
    [self loadViewIfNeeded];
    self.AbyssSwapFixTestInput = YES;
    [self AbyssSwapFixStopPolling];
    self.AbyssSwapFixActiveRequestID = AbyssSwapFixUUID(requestID);
    // 外部输入夹具明确模拟已发布/未尝试，不把 UUID 本身当作生产提交证据。
    AbyssSwapFixWriteState = self.AbyssSwapFixActiveRequestID ? @"published" : @"notAttempted";
    AbyssSwapFixSubmissionAttempted = self.AbyssSwapFixActiveRequestID != nil;
    AbyssSwapFixSubmissionDiagnostic = nil;
    self.AbyssSwapFixReadDiagnostic = nil;
    self.AbyssSwapFixPendingSince = self.AbyssSwapFixActiveRequestID ? NSDate.date : nil;
    [self AbyssSwapFixReceiveReport:status error:nil];
}
- (void)AbyssSwapFixInjectReadErrorForTesting:(NSString *)message {
    NSAssert(NSThread.isMainThread, @"测试注入必须在主线程执行");
    [self loadViewIfNeeded];
    self.AbyssSwapFixTestInput = YES;
    [self AbyssSwapFixStopPolling];
    [self AbyssSwapFixReceiveReport:nil error:message];
}
- (void)AbyssSwapFixInjectSubmissionFailureForTesting:(NSDictionary *)diagnostic requestID:(NSString *)requestID {
    [self AbyssSwapFixInjectStatusForTesting:nil activeRequestID:requestID];
    AbyssSwapFixWriteState = @"notPublished";
    AbyssSwapFixSubmissionDiagnostic = diagnostic;
    [self AbyssSwapFixReceiveReport:nil error:nil];
}
- (NSDictionary *)AbyssSwapFixPresentationForTesting {
    [self loadViewIfNeeded];
    return @{@"state": self.AbyssSwapFixDisplayState ?: @"idle", @"message": self.AbyssSwapFixDisplayMessage ?: @"",
             @"activeRequestID": self.AbyssSwapFixActiveRequestID ?: (id)NSNull.null,
             @"canRequest": @([self AbyssSwapFixActionEnabled:@"probe"]),
             @"canCopy": @([self AbyssSwapFixActionEnabled:@"copy"]),
             @"canShare": @([self AbyssSwapFixActionEnabled:@"share"]),
             @"report": self.AbyssSwapFixReport ?: (id)NSNull.null};
}
#endif
@end

#if ABYSS_SWAPFIX_UI_TEST
@implementation AbyssSwapFixPrefsController
@end
#else
@interface AbyssSwapFixPrefsController ()
@property (nonatomic, strong) AbyssSwapFixTableController *AbyssSwapFixContentController;
@property (nonatomic, strong) id AbyssSwapFixSpecifier;
@property (nonatomic, weak) id AbyssSwapFixParentController;
@property (nonatomic, weak) id AbyssSwapFixRootController;
@end

@implementation AbyssSwapFixPrefsController
- (instancetype)init { return [super initWithNibName:nil bundle:nil]; }
- (instancetype)initForContentSize:(CGSize)size {
    self = [self init];
    if (self) self.preferredContentSize = size;
    return self;
}
- (instancetype)initForContentSize:(CGSize)size parentController:(id)parent {
    self = [self initForContentSize:size];
    if (self) [self setParentController:parent];
    return self;
}
- (void)setSpecifier:(id)specifier {
    self.AbyssSwapFixSpecifier = specifier;
    self.AbyssSwapFixContentController.specifier = specifier;
}
- (id)specifier { return self.AbyssSwapFixSpecifier; }
- (void)setParentController:(id)parent {
    self.AbyssSwapFixParentController = parent;
    self.AbyssSwapFixContentController.parentController = parent;
}
- (id)parentController { return self.AbyssSwapFixParentController; }
- (void)setRootController:(id)root {
    self.AbyssSwapFixRootController = root;
    self.AbyssSwapFixContentController.rootController = root;
}
- (id)rootController { return self.AbyssSwapFixRootController; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"SwapFix 适配版";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    AbyssSwapFixTableController *content = [[AbyssSwapFixTableController alloc] init];
    self.AbyssSwapFixContentController = content;
    content.specifier = self.AbyssSwapFixSpecifier;
    content.parentController = self.AbyssSwapFixParentController;
    content.rootController = self.AbyssSwapFixRootController;
    [self addChildViewController:content];
    content.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:content.view];
    [NSLayoutConstraint activateConstraints:@[
        [content.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [content.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [content.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [content.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    [content didMoveToParentViewController:self];
    // 标准 containment 传递显示/消失与 trait，唯一表格自身管理轮询清理。
}
@end
#endif
