#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import "../Shared/AbyssSwapFixProtocol.h"
#import "../Kernel/AbyssSwapFixKernel.h"
#include <stdio.h>

static NSDictionary *AbyssSwapFixSafeResult(NSDictionary *result) {
    if (AbyssSwapFixValidateResult(result) && [NSJSONSerialization isValidJSONObject:result]) return result;
    return @{@"ok": @NO, @"stage": @"protocol", @"message": @"检测模块返回了不合规结果。", @"details": @{}};
}

static NSDictionary *AbyssSwapFixStatus(NSString *serviceID, NSDictionary *basic, NSString *state,
                                      NSString *requestID, NSString *message, NSDictionary *probe, BOOL consumed) {
    return @{@"schema": @1, @"version": AbyssSwapFixVersion, @"serviceID": serviceID,
             @"state": state, @"requestID": requestID ?: (id)NSNull.null, @"message": message,
             @"basic": basic, @"probe": probe ?: (id)NSNull.null, @"probeConsumed": @(consumed),
             @"updatedAt": @([NSDate date].timeIntervalSince1970)};
}

static BOOL AbyssSwapFixPublish(int directoryFD, NSDictionary *status) {
    NSString *error = nil;
    BOOL ok = AbyssSwapFixWriteJSON(directoryFD, "status.json", status, 0644, AbyssSwapFixStatusLimit, &error);
    if (!ok) fprintf(stderr, "AbyssSwapFix: %s\n", (error ?: @"状态写入失败").UTF8String);
    return ok;
}

int main(int argc, char *argv[]) {
    (void)argc; (void)argv;
    @autoreleasepool {
        if (getuid() != 0 || geteuid() != 0) {
            fprintf(stderr, "AbyssSwapFix: 服务必须以真实及有效 root 身份启动。\n");
            return 77;
        }
        umask(0077);
        // 启动只采集基础信息；不加载库，不调用 init，不接触 swap/Jetsam 写入。
        NSDictionary *basic = AbyssSwapFixSafeResult(AbyssSwapFixCollectBasic());
        NSString *serviceID = NSUUID.UUID.UUIDString;
        __block NSDictionary *status = AbyssSwapFixStatus(serviceID, basic, @"idle", nil,
            @"基础信息已采集。等待明确启用或恢复；不自动初始化或写入。", nil, NO);
        __block NSDictionary *lastRequest = nil;
        __block NSString *lastError = nil;
        __block BOOL initialScan = YES;
        __block BOOL consumed = NO;
        __block BOOL publishNeeded = YES;
        dispatch_queue_t queue = dispatch_queue_create("com.abyss.swapfix.daemon", DISPATCH_QUEUE_SERIAL);
        static dispatch_source_t AbyssSwapFixDaemonTimer;
        AbyssSwapFixDaemonTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_t timer = AbyssSwapFixDaemonTimer;
        dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(timer, ^{
            @autoreleasepool {
                NSString *error = nil;
                int directoryFD = AbyssSwapFixOpenDirectory(YES, &error);
                if (directoryFD < 0) {
                    if (![lastError isEqual:error]) fprintf(stderr, "AbyssSwapFix: %s\n", (error ?: @"目录不可用").UTF8String);
                    lastError = error;
                    publishNeeded = YES;
                    return;
                }
                BOOL missing = NO;
                NSDictionary *request = AbyssSwapFixReadJSON(directoryFD, "request.json", AbyssSwapFixMobileUID(),
                    0600, AbyssSwapFixRequestLimit, &missing, &error);
                NSString *requestID = nil;
                NSString *validationError = nil;
                BOOL valid = request && AbyssSwapFixValidateRequest(request, &requestID, &validationError);
                if (initialScan) {
                    // 重启不能自动重放残留请求；第一次看到的文件只作为基线。
                    initialScan = NO;
                    lastRequest = request;
                    if (request || (!missing && error)) {
                        status = AbyssSwapFixStatus(serviceID, basic, @"failure", valid ? requestID : nil,
                            @"已忽略启动前遗留或不安全的请求。请在面板重新明确确认，不会自动初始化。", nil, NO);
                    }
                    publishNeeded = YES;
                } else if (!request && !missing && error) {
                    if (![lastError isEqual:error]) {
                        status = AbyssSwapFixStatus(serviceID, basic, @"failure", nil, error, nil, consumed);
                        publishNeeded = YES;
                    }
                } else if (request && ![request isEqualToDictionary:lastRequest]) {
                    lastRequest = request;
                    if (!valid) {
                        status = AbyssSwapFixStatus(serviceID, basic, @"failure", nil,
                            validationError ?: @"请求格式不合法。", nil, consumed);
                    } else if (consumed && [request[@"action"] isEqual:@"probe"]) {
                        status = AbyssSwapFixStatus(serviceID, basic, @"failure", requestID,
                            @"本服务进程已消耗唯一验证机会。再次验证需手动重启服务并重新确认。", nil, YES);
                    } else if (getuid() != 0 || geteuid() != 0) {
                        status = AbyssSwapFixStatus(serviceID, basic, @"failure", requestID,
                            @"服务 root 身份检查失败，未调用检测模块。", nil, consumed);
                    } else {
                        // 先消耗机会再调用；失败、异常或关闭面板均不会触发自动重试。
                        consumed = YES;
                        status = AbyssSwapFixStatus(serviceID, basic, @"pending", requestID,
                            @"正在执行用户确认的受限操作；先校验库、内核及资源，不改变freezer/Jetsam。", nil, YES);
                        if (AbyssSwapFixPublish(directoryFD, status)) {
                            NSDictionary *result = nil;
                            @try {
                                result = AbyssSwapFixSafeResult([request[@"action"] isEqual:@"probe"] ? AbyssSwapFixProbe(AbyssSwapFixLibraryPath()) : AbyssSwapFixOperate(AbyssSwapFixLibraryPath(),request[@"action"]));
                            } @catch (NSException *exception) {
                                (void)exception;
                                result = @{@"ok": @NO, @"stage": @"exception", @"message": @"检测模块异常，已停止且不会重试。", @"details": @{}};
                            }
                            status = AbyssSwapFixStatus(serviceID, basic,
                                [result[@"ok"] boolValue] ? @"success" : @"failure", requestID,
                                result[@"message"], result, YES);
                        } else {
                            status = AbyssSwapFixStatus(serviceID, basic, @"failure", requestID,
                                @"无法发布待处理状态，未调用检测模块；本进程不再重试。", nil, YES);
                        }
                    }
                    publishNeeded = YES;
                }
                lastError = error;
                if (publishNeeded) publishNeeded = !AbyssSwapFixPublish(directoryFD, status);
                close(directoryFD);
            }
        });
        dispatch_resume(timer);
        dispatch_main();
    }
}
