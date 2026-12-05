// 仅在远端 macOS 运行生产文件校验函数；不调用 Probe、dlopen 或任何目标库/init。
#import "../Kernel/AbyssSwapFixKernel.m"
#include <stdio.h>

static NSUInteger AbyssSwapFixAssertions = 0;
static void AbyssSwapFixExpect(BOOL condition, NSString *message) {
    AbyssSwapFixAssertions++;
    if (!condition) { fprintf(stderr, "%s\n", message.UTF8String); exit(1); }
}
static NSMutableDictionary *AbyssSwapFixFixtureDetails(void) {
    return [@{@"libraryLoaded": @NO, @"initializationAttempted": @NO} mutableCopy];
}
static void AbyssSwapFixExpectFailure(NSDictionary *details, NSString *check, int code) {
    NSDictionary *d = details[@"fileDiagnostic"];
    AbyssSwapFixExpect([d[@"check"] isEqual:check], [@"检查类型不符：" stringByAppendingString:check]);
    AbyssSwapFixExpect([d[@"errno"] intValue] == code, @"errno 不符");
    AbyssSwapFixExpect([d[@"stage"] length] && [d[@"object"] length] && d[@"expected"] && d[@"observed"], @"结构化证据不完整");
    AbyssSwapFixExpect([NSJSONSerialization isValidJSONObject:details], @"证据不是 JSON 安全字典");
    AbyssSwapFixExpect(![details[@"libraryLoaded"] boolValue] && ![details[@"initializationAttempted"] boolValue], @"诊断不应加载或初始化");
}
int main(void) {
    @autoreleasepool {
        AbyssSwapFixExpect(getuid() == 0, @"夹具需要 sudo，以使用真实 root 所有文件");
        NSDictionary *matchedDisposition = AbyssSwapFixLocalProfileDisposition(YES);
        AbyssSwapFixExpect([matchedDisposition[@"profileMatched"] boolValue] && [matchedDisposition[@"contentMatch"] boolValue], @"精确内容匹配必须能单独报告");
        AbyssSwapFixExpect(![matchedDisposition[@"provenanceAccepted"] boolValue] && ![matchedDisposition[@"provenance"][@"accepted"] boolValue], @"内容匹配不得接受未知来源");
        AbyssSwapFixExpect([matchedDisposition[@"serverRuntimeIdentity"] isEqual:@"unverified"] && ![matchedDisposition[@"serverRuntimeIdentityVerified"] boolValue], @"内容匹配不得验证服务运行身份");
        AbyssSwapFixExpect(![matchedDisposition[@"loadAuthorized"] boolValue] && ![matchedDisposition[@"libraryLoaded"] boolValue] &&
            ![matchedDisposition[@"initializationAuthorized"] boolValue] && ![matchedDisposition[@"initializationAttempted"] boolValue], @"未知来源档案不能授权加载或初始化");
        NSDictionary *unmatchedDisposition = AbyssSwapFixLocalProfileDisposition(NO);
        AbyssSwapFixExpect(![unmatchedDisposition[@"profileMatched"] boolValue] && ![unmatchedDisposition[@"contentMatch"] boolValue], @"不匹配档案不能标为命中");
        AbyssSwapFixExpect([NSJSONSerialization isValidJSONObject:matchedDisposition], @"档案状态必须可导出 JSON");
        struct stat good = {.st_mode = S_IFREG | 0644, .st_uid = 0, .st_nlink = 1, .st_size = 3};
        NSString *error = nil;
        NSMutableDictionary *details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(AbyssSwapFixCheckMode(&good, NO, @"fixture", @"probe.files.policy", details, &error), @"原有安全策略应接受夹具");
        struct stat bad = good; bad.st_uid = 501;
        AbyssSwapFixExpect(!AbyssSwapFixCheckMode(&bad, NO, @"fixture", @"probe.files.policy", details, &error), @"应拒绝非 root");
        AbyssSwapFixExpectFailure(details, @"owner", 0);
        bad = good; bad.st_mode |= S_IWGRP;
        AbyssSwapFixExpect(!AbyssSwapFixCheckMode(&bad, NO, @"fixture", @"probe.files.policy", details, &error), @"应拒绝组可写");
        AbyssSwapFixExpectFailure(details, @"writable_bits", 0);
        bad = good; bad.st_mode = S_IFLNK | 0644;
        AbyssSwapFixExpect(!AbyssSwapFixCheckMode(&bad, NO, @"fixture", @"probe.files.policy", details, &error), @"应拒绝非普通文件");
        AbyssSwapFixExpectFailure(details, @"type", 0);
        bad = good; bad.st_nlink = 2;
        AbyssSwapFixExpect(!AbyssSwapFixCheckMode(&bad, NO, @"fixture", @"probe.files.policy", details, &error), @"应拒绝多链接");
        AbyssSwapFixExpectFailure(details, @"single_link", 0);
        for (NSUInteger i = 0; i < 2; i++) {
            bad = good; bad.st_size = i ? 32 * 1024 * 1024 + 1 : 0;
            AbyssSwapFixExpect(!AbyssSwapFixCheckMode(&bad, NO, @"fixture", @"probe.files.policy", details, &error), @"应保留大小上下限");
            AbyssSwapFixExpectFailure(details, @"size_bounds", 0);
        }
        char temporary[] = "/tmp/AbyssSwapFix-diagnostics-XXXXXX";
        char *directory = mkdtemp(temporary);
        AbyssSwapFixExpect(directory != NULL, @"创建临时目录失败");
        int dirFD = open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        AbyssSwapFixExpect(dirFD >= 0, @"打开临时目录失败");
        const char *known = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
        AbyssSwapFixPinnedFile file = {.fd = -1, .name = "fixture", .hash = known};
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(!AbyssSwapFixOpenPinned(dirFD, &file, NULL, details, &error), @"缺失文件应拒绝");
        AbyssSwapFixExpectFailure(details, @"openat", ENOENT);
        int writeFD = openat(dirFD, "fixture", O_WRONLY | O_CREAT | O_EXCL, 0644);
        AbyssSwapFixExpect(writeFD >= 0 && write(writeFD, "abc", 3) == 3, @"创建已知散列夹具失败");
        close(writeFD);
        struct stat original;
        AbyssSwapFixExpect(fstatat(dirFD, "fixture", &original, AT_SYMLINK_NOFOLLOW) == 0, @"读取夹具身份失败");
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(!AbyssSwapFixOpenPinned(dirFD, &file, &original, details, &error), @"即使散列符合夹具参考，大小不符仍必须拒绝");
        AbyssSwapFixExpectFailure(details, @"reference_size", 0);
        AbyssSwapFixExpect([details[@"libraryBuildStatus"] isEqual:@"unknown_build"], @"大小差异不是权限错误");
        AbyssSwapFixExpect([details[@"fileEvidence"][@"fixture"][@"observedSHA256"] isEqual:[NSString stringWithUTF8String:known]], @"有界散列证据不符");
        AbyssSwapFixExpect([details[@"fileEvidence"][@"fixture"][@"hashedBytes"] intValue] == 3, @"散列字节数不符");
        AbyssSwapFixExpect([error containsString:@"unknown_build"], @"面板消息应包含中立未知构建标记");
        close(file.fd); file.fd = -1;
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(AbyssSwapFixOpenPinned(dirFD, &file, NULL, details, &error), @"依赖文件无固定大小要求");
        AbyssSwapFixExpect(AbyssSwapFixHash(&file, details, YES, &error), @"正确散列应通过");
        static const AbyssSwapFixLocalArchiveFile profileFixture = {
            "fixture", UINT64_C(4), "0000000000000000000000000000000000000000000000000000000000000000",
            "00000000-0000-0000-0000-000000000000", "00000000-0000-0000-0000-000000000001",
            UINT64_C(3), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"};
        NSDictionary *profileEvidence = AbyssSwapFixCollectLocalArchiveFile(dirFD, &profileFixture);
        AbyssSwapFixExpect([profileEvidence[@"checked"] boolValue] && [profileEvidence[@"deploymentContentMatch"] boolValue], @"精确部署字节候选未匹配");
        AbyssSwapFixExpect(![profileEvidence[@"archiveByteMatch"] boolValue] &&
            ![profileEvidence[@"archiveSizeMatch"] boolValue], @"归档散列/尺寸不能冒充部署散列/尺寸");
        AbyssSwapFixExpect([profileEvidence[@"hashRole"] isEqual:@"deployment_sample_reference_content_only"], @"部署参考用途标签丢失");
        file.hash = "0000000000000000000000000000000000000000000000000000000000000000";
        AbyssSwapFixExpect(!AbyssSwapFixHash(&file, details, YES, &error), @"不同散列必须拒绝");
        AbyssSwapFixExpectFailure(details, @"sha256", 0);
        AbyssSwapFixExpect([details[@"libraryBuildStatus"] isEqual:@"unknown_build"], @"散列差异应中立显示未知构建");
        struct stat changed = original; changed.st_ino++;
        close(file.fd); file.fd = -1;
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(!AbyssSwapFixOpenPinned(dirFD, &file, &changed, details, &error), @"初始身份不符必须拒绝");
        AbyssSwapFixExpectFailure(details, @"open_identity", 0);
        close(file.fd); file.fd = -1;
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(!AbyssSwapFixHash(&file, details, YES, &error), @"无效 FD 必须拒绝");
        AbyssSwapFixExpectFailure(details, @"fstat_before", EBADF);
        details = AbyssSwapFixFixtureDetails();
        file.fd = openat(dirFD, "fixture", O_WRONLY);
        AbyssSwapFixExpect(file.fd >= 0 && fstat(file.fd, &file.identity) == 0, @"只写 FD 夹具失败");
        AbyssSwapFixExpect(!AbyssSwapFixHash(&file, details, YES, &error), @"pread 失败应单独报告");
        AbyssSwapFixExpectFailure(details, @"pread", EBADF);
        close(file.fd); file.fd = -1;
        AbyssSwapFixExpect(symlinkat("fixture", dirFD, "link") == 0, @"创建符号链接失败");
        file.name = "link";
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(!AbyssSwapFixOpenPinned(dirFD, &file, NULL, details, &error), @"不能跟随末级符号链接");
        AbyssSwapFixExpectFailure(details, @"openat", ELOOP);
        AbyssSwapFixPinnedFile files[AbyssSwapFixFileCount] = {0};
        for (size_t i = 0; i < AbyssSwapFixFileCount; i++) {
            files[i] = (AbyssSwapFixPinnedFile){.fd = -1, .name = "fixture", .hash = known};
            details = AbyssSwapFixFixtureDetails();
            AbyssSwapFixExpect(AbyssSwapFixOpenPinned(dirFD, &files[i], NULL, details, &error), @"复核夹具打开失败");
        }
        struct stat directoryIdentity;
        AbyssSwapFixExpect(fstat(dirFD, &directoryIdentity) == 0, @"读取目录身份失败");
        details = AbyssSwapFixFixtureDetails();
        NSString *directoryPath = [NSString stringWithUTF8String:directory];
        AbyssSwapFixExpect(AbyssSwapFixVerifyPinned(dirFD, directoryPath, &directoryIdentity, files, details, &error), @"未变化的 FD 与路径应通过复核");
        // 替换后重新采集目录身份，仅隔离验证文件路径/FD 对照，不绕过生产目录复核。
        AbyssSwapFixExpect(renameat(dirFD, "fixture", dirFD, "old") == 0, @"重命名夹具失败");
        writeFD = openat(dirFD, "fixture", O_WRONLY | O_CREAT | O_EXCL, 0644);
        AbyssSwapFixExpect(writeFD >= 0 && write(writeFD, "abc", 3) == 3, @"替换夹具失败"); close(writeFD);
        AbyssSwapFixExpect(fstat(dirFD, &directoryIdentity) == 0, @"重读目录身份失败");
        details = AbyssSwapFixFixtureDetails();
        AbyssSwapFixExpect(!AbyssSwapFixVerifyPinned(dirFD, directoryPath, &directoryIdentity, files, details, &error), @"同内容异 inode 替换必须拒绝");
        AbyssSwapFixExpectFailure(details, @"path_identity", 0);
        for (size_t i = 0; i < AbyssSwapFixFileCount; i++) close(files[i].fd);
        unlinkat(dirFD, "fixture", 0); unlinkat(dirFD, "old", 0); unlinkat(dirFD, "link", 0);
        close(dirFD); rmdir(directory);
        printf("AbyssSwapFix 文件诊断远端夹具通过：%lu 项断言；未调用 Probe/目标库/init。\n", (unsigned long)AbyssSwapFixAssertions);
    }
    return 0;
}
