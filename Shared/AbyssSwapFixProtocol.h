#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <limits.h>
#include <string.h>
#include <stdio.h>
#include <stdint.h>
#include <math.h>

#if !ABYSS_SWAPFIX_UI_TEST
#import <roothide.h>
#if !defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
#error AbyssSwapFix requires the official RootHide package scheme
#endif
#endif

// 这里只定义固定路径与受限 JSON 协议；状态文件不是授权凭据。
static NSString * const AbyssSwapFixVersion = @"1.0.5";
static const NSUInteger AbyssSwapFixRequestLimit = 4096;
static const NSUInteger AbyssSwapFixStatusLimit = 262144;

static inline uid_t AbyssSwapFixMobileUID(void) {
#if ABYSS_SWAPFIX_UI_TEST
    return getuid();
#else
    return 501;
#endif
}

static inline NSString *AbyssSwapFixDirectoryPath(void) {
#if ABYSS_SWAPFIX_UI_TEST
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/AbyssSwapFix"];
#else
    return jbroot(@"/var/mobile/Library/Application Support/AbyssSwapFix");
#endif
}

static inline NSString *AbyssSwapFixLibraryPath(void) {
#if ABYSS_SWAPFIX_UI_TEST
    return nil; // 模拟器永远不接触越狱原语。
#else
    return jbroot(@"/basebin/libjailbreak.dylib");
#endif
}

static inline BOOL AbyssSwapFixFail(NSString **error, NSString *message) {
    int code = errno;
    if (error) *error = message;
    errno = code;
    return NO;
}

static inline NSString *AbyssSwapFixPOSIXError(NSString *operation) {
    int code = errno;
    NSString *message = [NSString stringWithFormat:@"%@失败（errno %d）", operation, code];
    errno = code;
    return message;
}

static inline BOOL AbyssSwapFixIsSchemaOne(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
        [value doubleValue] == 1.0;
}

static inline NSString *AbyssSwapFixUUID(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 36) return nil;
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:value];
    return uuid.UUIDString;
}

static inline BOOL AbyssSwapFixValidateRequest(id object, NSString **requestID, NSString **error) {
    if (![object isKindOfClass:NSDictionary.class] || [object count] != 3 ||
        !AbyssSwapFixIsSchemaOne(object[@"schema"]) ||
        ![object[@"action"] isKindOfClass:NSString.class] ||
        ![@[@"probe", @"apply", @"restore"] containsObject:object[@"action"]]) {
        return AbyssSwapFixFail(error, @"请求必须仅含 schema=1、action=probe/apply/restore 和 UUID requestID。");
    }
    NSString *uuid = AbyssSwapFixUUID(object[@"requestID"]);
    if (!uuid) return AbyssSwapFixFail(error, @"requestID 不是有效 UUID。");
    if (requestID) *requestID = uuid;
    return YES;
}

// 不修复已有目录的所有权或权限，避免 root 对 mobile 换入的 inode 执行 chmod/chown。
// 缺失的末级目录以 mobile 有效身份创建，之后再用目录 fd 验证。
static inline BOOL AbyssSwapFixMakeMobileDirectory(int parentFD, const char *name, NSString **error) {
    uid_t savedUID = geteuid();
    gid_t savedGID = getegid();
    BOOL lowered = savedUID == 0;
    if (lowered) {
        if (setegid((gid_t)AbyssSwapFixMobileUID()) != 0)
            return AbyssSwapFixFail(error, AbyssSwapFixPOSIXError(@"降低目录创建组身份"));
        if (seteuid(AbyssSwapFixMobileUID()) != 0) {
            int savedError = errno;
            if (setegid(savedGID) != 0) _exit(77);
            errno = savedError;
            return AbyssSwapFixFail(error, AbyssSwapFixPOSIXError(@"降低目录创建身份"));
        }
    }
    int result = mkdirat(parentFD, name, 0700);
    int savedError = errno;
    if (lowered && (seteuid(savedUID) != 0 || setegid(savedGID) != 0)) _exit(77);
    errno = savedError;
    return result == 0 || errno == EEXIST ||
        AbyssSwapFixFail(error, AbyssSwapFixPOSIXError(@"创建通信目录"));
}

// 诊断只记录本次检查所得事实，不尝试修复系统目录或推断服务存活。
static inline NSString *AbyssSwapFixFDPath(int fd, NSString *fallback) {
    char path[PATH_MAX];
    if (fd >= 0 && fcntl(fd, F_GETPATH, path) == 0) {
        NSString *value = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)];
        if (value) return value;
    }
    return fallback;
}

static inline BOOL AbyssSwapFixDirectoryFailure(NSString **error, NSMutableDictionary *diagnostic,
    NSString *path, NSString *stage, const struct stat *st, int code, NSString *reason) {
    NSDictionary *failure = @{@"path": path ?: (id)NSNull.null, @"stage": stage,
        @"uid": st ? @(st->st_uid) : (id)NSNull.null, @"gid": st ? @(st->st_gid) : (id)NSNull.null,
        @"modeOctal": st ? [NSString stringWithFormat:@"%06o", (unsigned int)st->st_mode] : (id)NSNull.null,
        @"errno": @(code), @"reason": reason,
        @"errnoMeaning": code ? [NSString stringWithUTF8String:strerror(code)] : @"策略拒绝或一致性检查失败；非系统调用错误"};
    if (diagnostic) diagnostic[@"pathFailure"] = failure;
    return AbyssSwapFixFail(error, [NSString stringWithFormat:@"%@\n路径：%@\n阶段：%@；UID=%@ GID=%@ mode=%@；errno=%d（%@）",
        reason, path ?: @"未知", stage, failure[@"uid"], failure[@"gid"], failure[@"modeOctal"], code, failure[@"errnoMeaning"]]);
}

// 仅兼容已定位的系统容器祖先；openedPath 必须来自已打开 fd 的 F_GETPATH，
// 不能传解析目标、逐段拼接路径或诊断 fallback。取不到真实路径时不授予例外。
// 保留纯策略函数供隔离夹具覆盖 UID 33；模拟器不创建/改权系统容器目录。
static inline BOOL AbyssSwapFixIsSystemContainerAncestor(const struct stat *st, BOOL final, NSString *openedPath) {
    return !final && [openedPath isEqualToString:@"/private/var/containers/Bundle/Application"] &&
        S_ISDIR(st->st_mode) && st->st_uid == 33 && st->st_gid == 33 &&
        (st->st_mode & 07777) == 0755;
}

static inline BOOL AbyssSwapFixCheckDirectoryWithDiagnostics(int fd, BOOL final, NSString *fallback,
    NSString *stage, NSMutableDictionary *diagnostic, NSString **error) {
    NSString *openedPath = AbyssSwapFixFDPath(fd, nil);
    NSString *path = openedPath ?: fallback; // fallback 仅用于错误展示，绝不用于兼容判定。
    struct stat st;
    if (fstat(fd, &st) != 0) {
        int code = errno;
        return AbyssSwapFixDirectoryFailure(error, diagnostic, path, stage, NULL, code, @"检查目录失败。");
    }
    BOOL trustedOwner = st.st_uid == 0 || st.st_uid == AbyssSwapFixMobileUID() ||
        AbyssSwapFixIsSystemContainerAncestor(&st, final, openedPath);
    if (!S_ISDIR(st.st_mode) || !trustedOwner || (st.st_mode & 0022) || (st.st_mode & 07000))
        return AbyssSwapFixDirectoryFailure(error, diagnostic, path, stage, &st, 0, @"目录类型、所有者或权限不符合安全策略。");
    if (final && (st.st_uid != AbyssSwapFixMobileUID() || (st.st_mode & 0777) != 0700))
        return AbyssSwapFixDirectoryFailure(error, diagnostic, path, stage, &st, 0, @"通信目录必须为 mobile 所有且权限为 0700；未自动修复。");
    return YES;
}

static inline BOOL AbyssSwapFixCheckDirectory(int fd, BOOL final, NSString **error) {
    return AbyssSwapFixCheckDirectoryWithDiagnostics(fd, final, nil, @"directory.recheck", nil, error);
}

// 从 / 逐段 openat，绝不直接 open 用户可控制的完整路径。
// 只允许 root 所有且不可由 mobile 改写的父目录中的 root 符号链接（如 /var）。
// 到达 mobile 可写路径后，任何符号链接和 .. 都失败关闭。诊断不改变此策略。
static inline int AbyssSwapFixOpenDirectoryWithDiagnostics(BOOL create, NSMutableDictionary *diagnostic, NSString **error) {
    NSString *path = AbyssSwapFixDirectoryPath();
    if (diagnostic) {
        diagnostic[@"resolvedTargetPath"] = path ?: (id)NSNull.null;
        diagnostic[@"pathFailure"] = NSNull.null;
    }
    if (![path isAbsolutePath]) {
        AbyssSwapFixDirectoryFailure(error, diagnostic, path, @"path.resolve", NULL, 0, @"官方路径解析未返回绝对路径。"); return -1;
    }
    NSMutableArray<NSString *> *parts = [path.pathComponents mutableCopy];
    if (parts.count && [parts[0] isEqualToString:@"/"]) [parts removeObjectAtIndex:0];
    int fd = open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) {
        int code = errno;
        AbyssSwapFixDirectoryFailure(error, diagnostic, @"/", @"directory.openRoot", NULL, code, @"打开根目录失败。"); return -1;
    }
    NSString *current = @"/";
    BOOL mobilePath = NO;
    NSUInteger links = 0;
    while (parts.count) {
        NSString *part = parts.firstObject;
        [parts removeObjectAtIndex:0];
        if ([part isEqualToString:@"."] || part.length == 0) continue;
        current = AbyssSwapFixFDPath(fd, current);
        NSString *entryPath = [current stringByAppendingPathComponent:part];
        if ([part isEqualToString:@".."] && mobilePath) {
            AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.boundary", NULL, 0, @"拒绝越过 mobile 目录边界。"); close(fd); return -1;
        }
        if (!AbyssSwapFixCheckDirectoryWithDiagnostics(fd, NO, current, @"directory.checkParent", diagnostic, error)) { close(fd); return -1; }
        struct stat parentStat;
        if (fstat(fd, &parentStat) != 0) {
            int code = errno;
            AbyssSwapFixDirectoryFailure(error, diagnostic, current, @"directory.statParent", NULL, code, @"读取父目录身份失败。"); close(fd); return -1;
        }
        BOOL final = parts.count == 0;
        struct stat entry;
        int sr = fstatat(fd, part.fileSystemRepresentation, &entry, AT_SYMLINK_NOFOLLOW);
        if (sr != 0 && errno == ENOENT && create &&
            (final || [part isEqualToString:@"Application Support"])) {
            if (!AbyssSwapFixMakeMobileDirectory(fd, part.fileSystemRepresentation, error)) {
                int code = errno;
                NSString *reason = (error && *error) ? *error : @"创建通信目录失败。";
                AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.create", NULL, code, reason); close(fd); return -1;
            }
            sr = fstatat(fd, part.fileSystemRepresentation, &entry, AT_SYMLINK_NOFOLLOW);
        }
        if (sr != 0) {
            int code = errno;
            AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.statEntry", NULL, code, @"定位通信目录失败。"); close(fd); return -1;
        }
        if (S_ISLNK(entry.st_mode)) {
            if (mobilePath || parentStat.st_uid != 0 || entry.st_uid != 0 || final || ++links > 16) {
                AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.checkSymlink", &entry, 0, @"拒绝不可信目录符号链接。"); close(fd); return -1;
            }
            char target[PATH_MAX + 1];
            ssize_t count = readlinkat(fd, part.fileSystemRepresentation, target, PATH_MAX);
            if (count <= 0 || count >= PATH_MAX) {
                int code = count < 0 ? errno : 0;
                AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.readlink", &entry, code, @"目录链接目标无效。"); close(fd); return -1;
            }
            target[count] = '\0';
            NSString *link = [[NSString alloc] initWithBytes:target length:(NSUInteger)count encoding:NSUTF8StringEncoding];
            if (!link) {
                AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.decodeLink", &entry, 0, @"目录链接编码无效。"); close(fd); return -1;
            }
            NSMutableArray *expanded = [link.pathComponents mutableCopy];
            if (link.isAbsolutePath) {
                close(fd);
                fd = open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
                if (fd < 0) {
                    int code = errno;
                    AbyssSwapFixDirectoryFailure(error, diagnostic, @"/", @"directory.reopenRoot", NULL, code, @"重新打开根目录失败。"); return -1;
                }
                current = @"/";
                if (expanded.count) [expanded removeObjectAtIndex:0];
            }
            [expanded addObjectsFromArray:parts];
            parts = expanded;
            continue;
        }
        int next = openat(fd, part.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        int openError = next < 0 ? errno : 0;
        close(fd);
        fd = next;
        if (fd < 0) {
            AbyssSwapFixDirectoryFailure(error, diagnostic, entryPath, @"directory.openEntry", &entry, openError, @"打开通信目录失败（元数据来自此前 fstatat）。"); return -1;
        }
        current = AbyssSwapFixFDPath(fd, entryPath);
        if (!AbyssSwapFixCheckDirectoryWithDiagnostics(fd, final, current, final ? @"directory.checkFinal" : @"directory.checkAncestor", diagnostic, error)) { close(fd); return -1; }
        struct stat opened;
        if (fstat(fd, &opened) != 0) {
            int code = errno;
            AbyssSwapFixDirectoryFailure(error, diagnostic, current, @"directory.statOpened", NULL, code, @"读取已打开目录身份失败。"); close(fd); return -1;
        }
        if (opened.st_dev != entry.st_dev || opened.st_ino != entry.st_ino) {
            AbyssSwapFixDirectoryFailure(error, diagnostic, current, @"directory.compareInode", &opened, 0, @"目录在检查期间被替换。"); close(fd); return -1;
        }
        if (opened.st_uid == AbyssSwapFixMobileUID()) mobilePath = YES;
    }
    if (!AbyssSwapFixCheckDirectoryWithDiagnostics(fd, YES, current, @"directory.checkFinal", diagnostic, error)) { close(fd); return -1; }
    if (diagnostic) diagnostic[@"openedDirectoryPath"] = AbyssSwapFixFDPath(fd, current);
    return fd;
}

static inline int AbyssSwapFixOpenDirectory(BOOL create, NSString **error) {
    return AbyssSwapFixOpenDirectoryWithDiagnostics(create, nil, error);
}

static inline NSDictionary *AbyssSwapFixReadJSONWithDiagnostics(int directoryFD, const char *name,
                                                uid_t owner, mode_t mode, NSUInteger limit,
                                                BOOL *missing, NSMutableDictionary *diagnostic, NSString **error) {
    if (missing) *missing = NO;
    if (strcmp(name, "request.json") != 0 && strcmp(name, "status.json") != 0) {
        AbyssSwapFixFail(error, @"不允许的通信读取目标。"); return nil;
    }
    if (!AbyssSwapFixCheckDirectoryWithDiagnostics(directoryFD, YES, nil, @"read.recheckDirectory", diagnostic, error)) return nil;
    int fd = openat(directoryFD, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        if (errno == ENOENT) { if (missing) *missing = YES; return nil; }
        AbyssSwapFixFail(error, AbyssSwapFixPOSIXError(@"读取 JSON 文件")); return nil;
    }
    struct stat before, after;
    if (fstat(fd, &before) != 0 || !S_ISREG(before.st_mode) || before.st_uid != owner ||
        (before.st_mode & 07777) != mode || before.st_nlink != 1 || before.st_size <= 0 ||
        (uint64_t)before.st_size > limit) {
        close(fd); AbyssSwapFixFail(error, @"JSON 文件的类型、所有者、权限、链接数或大小不合规。"); return nil;
    }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)before.st_size];
    NSUInteger offset = 0;
    while (offset < data.length) {
        ssize_t count = read(fd, (char *)data.mutableBytes + offset, data.length - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { close(fd); AbyssSwapFixFail(error, @"JSON 文件读取不完整。"); return nil; }
        offset += (NSUInteger)count;
    }
    BOOL stable = fstat(fd, &after) == 0 && before.st_dev == after.st_dev &&
        before.st_ino == after.st_ino && before.st_size == after.st_size &&
        before.st_uid == after.st_uid && before.st_mode == after.st_mode && after.st_nlink == 1 &&
        before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec &&
        before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec &&
        before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec &&
        before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec;
    close(fd);
    if (!stable) { AbyssSwapFixFail(error, @"JSON 文件在读取期间发生变化。"); return nil; }
    NSError *jsonError = nil;
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
    if (jsonError || ![object isKindOfClass:NSDictionary.class]) {
        AbyssSwapFixFail(error, @"JSON 解析失败或顶层不是字典。"); return nil;
    }
    return object;
}

static inline NSDictionary *AbyssSwapFixReadJSON(int directoryFD, const char *name,
    uid_t owner, mode_t mode, NSUInteger limit, BOOL *missing, NSString **error) {
    return AbyssSwapFixReadJSONWithDiagnostics(directoryFD, name, owner, mode, limit, missing, nil, error);
}

static inline BOOL AbyssSwapFixWriteJSONWithDiagnostics(int directoryFD, const char *name, NSDictionary *object,
                                       mode_t mode, NSUInteger limit, NSMutableDictionary *diagnostic, NSString **error) {
    if (strcmp(name, "status.json") != 0 && strcmp(name, "request.json") != 0)
        return AbyssSwapFixFail(error, @"不允许的通信写入目标。");
    if (!AbyssSwapFixCheckDirectoryWithDiagnostics(directoryFD, YES, nil, @"write.recheckDirectory", diagnostic, error)) return NO;
    struct stat destination;
    int destinationResult = fstatat(directoryFD, name, &destination, AT_SYMLINK_NOFOLLOW);
    if ((destinationResult != 0 && errno != ENOENT) ||
        (destinationResult == 0 && (!S_ISREG(destination.st_mode) || destination.st_uid != geteuid() ||
         (destination.st_mode & 07777) != mode || destination.st_nlink != 1)))
        return AbyssSwapFixFail(error, @"现有通信文件不安全，拒绝替换符号链接、异常权限或其他所有者的文件。");
    if (![NSJSONSerialization isValidJSONObject:object]) return AbyssSwapFixFail(error, @"输出含非 JSON 类型。");
    NSError *jsonError = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!data || jsonError || data.length > limit) return AbyssSwapFixFail(error, @"JSON 编码失败或超出大小限制。");
    NSString *temporary = [NSString stringWithFormat:@".AbyssSwapFix-%@.tmp", NSUUID.UUID.UUIDString];
    const char *temporaryName = temporary.fileSystemRepresentation;
    int fd = openat(directoryFD, temporaryName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return AbyssSwapFixFail(error, AbyssSwapFixPOSIXError(@"创建临时通信文件"));
    struct stat st;
    BOOL ok = fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == geteuid() && st.st_nlink == 1;
    NSUInteger offset = 0;
    while (ok && offset < data.length) {
        ssize_t count = write(fd, (const char *)data.bytes + offset, data.length - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { ok = NO; break; }
        offset += (NSUInteger)count;
    }
    if (ok) ok = fchmod(fd, mode) == 0 && fsync(fd) == 0;
    // 确认待发布名称仍指向本次创建的 inode；rename 不跟随目标符号链接。
    struct stat named;
    if (ok) ok = fstatat(directoryFD, temporaryName, &named, AT_SYMLINK_NOFOLLOW) == 0 &&
        named.st_dev == st.st_dev && named.st_ino == st.st_ino && named.st_nlink == 1;
    if (close(fd) != 0) ok = NO;
    if (ok) ok = renameat(directoryFD, temporaryName, directoryFD, name) == 0;
    if (!ok) {
        unlinkat(directoryFD, temporaryName, 0);
        return AbyssSwapFixFail(error, @"原子写入失败；未确认请求已发布。");
    }
    // rename 已完成即视为提交，避免目录 fsync 不受支持时误引导重复请求。
    (void)fsync(directoryFD);
    return YES;
}

static inline BOOL AbyssSwapFixWriteJSON(int directoryFD, const char *name, NSDictionary *object,
    mode_t mode, NSUInteger limit, NSString **error) {
    return AbyssSwapFixWriteJSONWithDiagnostics(directoryFD, name, object, mode, limit, nil, error);
}

static inline BOOL AbyssSwapFixValidateResult(id value) {
    return [value isKindOfClass:NSDictionary.class] &&
        [value[@"ok"] isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value[@"ok"]) == CFBooleanGetTypeID() &&
        [value[@"message"] isKindOfClass:NSString.class] &&
        [value[@"stage"] isKindOfClass:NSString.class] &&
        [value[@"details"] isKindOfClass:NSDictionary.class];
}

static inline BOOL AbyssSwapFixValidateStatus(id value) {
    if (![value isKindOfClass:NSDictionary.class] || !AbyssSwapFixIsSchemaOne(value[@"schema"]) ||
        !AbyssSwapFixUUID(value[@"serviceID"]) || ![value[@"version"] isEqual:AbyssSwapFixVersion] ||
        ![value[@"message"] isKindOfClass:NSString.class] ||
        ![value[@"updatedAt"] isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value[@"updatedAt"]) == CFBooleanGetTypeID() ||
        !isfinite([value[@"updatedAt"] doubleValue]) || [value[@"updatedAt"] doubleValue] <= 0 ||
        ![value[@"probeConsumed"] isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value[@"probeConsumed"]) != CFBooleanGetTypeID() ||
        !AbyssSwapFixValidateResult(value[@"basic"])) return NO;
    id state = value[@"state"];
    if (![state isKindOfClass:NSString.class] ||
        ![@[@"idle", @"pending", @"failure", @"success"] containsObject:state]) return NO;
    id requestID = value[@"requestID"];
    if (requestID != NSNull.null && !AbyssSwapFixUUID(requestID)) return NO;
    if ([state isEqualToString:@"pending"] || [state isEqualToString:@"success"]) {
        if (!AbyssSwapFixUUID(requestID) || ![value[@"probeConsumed"] boolValue]) return NO;
    }
    id probe = value[@"probe"];
    if (probe != NSNull.null && !AbyssSwapFixValidateResult(probe)) return NO;
    if ([state isEqualToString:@"success"]) {
        if (!AbyssSwapFixValidateResult(probe) || ![probe[@"ok"] boolValue] ||
            ![@[@"probe.complete",@"policy.complete"] containsObject:probe[@"stage"]]) return NO;
        id verified = probe[@"details"][@"kernelReadVerified"];
        if (![verified isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)verified) != CFBooleanGetTypeID() || ![verified boolValue]) return NO;
    }
    return YES;
}
