#import "AbyssSwapFixKernel.h"
#import <CommonCrypto/CommonDigest.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

// 本表仅绑定审计中的 21D61/D84AP，不按设备相近、系统版本相近回退。
static const uint64_t AbyssSwapFixKC = UINT64_C(0xfffffff027004000);
static const uint64_t AbyssSwapFixInner = UINT64_C(0xfffffff02700c000);
static const uint64_t AbyssSwapFixCommon = UINT64_C(0xfffffff02a5a1000);
static const uint64_t AbyssSwapFixCommonSize = UINT64_C(0x57824);
static NSString * const AbyssSwapFixKernelUUID = @"5301F8A1-054D-31CB-BC1E-FF61B6C3E6CA";
static NSString * const AbyssSwapFixCollectionUUID = @"470634AC-3B63-20D3-73C9-D276C11F38BB";
static NSString * const AbyssSwapFixNotice = @"运行验证版，尚未启用扩容。仅进行读取检测；加载库及初始化可能执行构造器、申请原语和建立进程映射，不是无副作用检测；不修改 swap/freezer 参数或 Jetsam。";
static pthread_mutex_t AbyssSwapFixProbeLock = PTHREAD_MUTEX_INITIALIZER;
static BOOL AbyssSwapFixProbeAttempted = NO;
// 不调用 dlclose：初始化失败也可能已经交接部分映射，必须保留至进程结束。
static void *AbyssSwapFixLibraryHandle = NULL;

typedef int (*AbyssSwapFixInitializeFunction)(void);
typedef int (*AbyssSwapFixReadFunction)(uint64_t, void *, size_t);
typedef struct {
    const char *name;
    uint64_t address;
    uint8_t width;
} AbyssSwapFixParameter;
static const AbyssSwapFixParameter AbyssSwapFixParameters[] = {
    {"memorystatus_swap_all_apps", UINT64_C(0xfffffff02a5eeb48), 4},
    {"memorystatus_freeze_enabled", UINT64_C(0xfffffff02a5eec58), 4},
    {"memorystatus_freeze_pages_min", UINT64_C(0xfffffff02a5eec30), 4},
    {"memorystatus_freeze_pages_max", UINT64_C(0xfffffff02a5eea0c), 4},
    {"memorystatus_frozen_processes_max", UINT64_C(0xfffffff02a5eec3c), 4},
    {"memorystatus_freeze_jetsam_band", UINT64_C(0xfffffff02a5f0058), 4},
    {"memorystatus_freeze_budget_pages_remaining", UINT64_C(0xfffffff02a5eea10), 8},
    {"vm_num_swap_files_config", UINT64_C(0xfffffff02a5af190), 4},
    {"swapfile_reclaim_threshold_segs", UINT64_C(0xfffffff02a5af228), 8},
    {"swapfile_reclam_minimum_segs", UINT64_C(0xfffffff02a5af230), 8}
};

typedef struct {
    int fd;
    struct stat identity;
    const char *name;
    const char *hash;
} AbyssSwapFixPinnedFile;
enum { AbyssSwapFixFileCount = 4, AbyssSwapFixSymbolCount = 3 };

static NSString *AbyssSwapFixHex(uint64_t value) {
    return [NSString stringWithFormat:@"0x%016llx", (unsigned long long)value];
}
static NSString *AbyssSwapFixDecimal(uint64_t value) {
    return [NSString stringWithFormat:@"%llu", (unsigned long long)value];
}
static NSDictionary *AbyssSwapFixResult(BOOL ok, NSString *stage, NSString *message,
                                      NSDictionary *details) {
    NSDictionary *result = @{@"ok": @(ok), @"stage": stage, @"message": message,
                             @"details": [details copy]};
    if (![NSJSONSerialization isValidJSONObject:result]) {
        return @{@"ok": @NO, @"stage": @"json", @"message": @"检测结果不符合 JSON 格式，已停止。",
                 @"details": @{@"notice": AbyssSwapFixNotice}};
    }
    return result;
}
static BOOL AbyssSwapFixAdd(uint64_t a, uint64_t b, uint64_t *out) {
    if (UINT64_MAX - a < b) return NO;
    *out = a + b;
    return YES;
}
static BOOL AbyssSwapFixRange(uint64_t start, uint64_t size, uint64_t low, uint64_t high) {
    return start >= low && start < high && size > 0 && size <= high - start;
}
static NSString *AbyssSwapFixSystemString(const char *name) {
    char buffer[256] = {0};
    size_t length = sizeof(buffer);
    if (sysctlbyname(name, buffer, &length, NULL, 0) != 0 || length < 2 ||
        length > sizeof(buffer) || buffer[length - 1] != '\0' ||
        strnlen(buffer, length) != length - 1) return nil;
    return [[NSString alloc] initWithBytes:buffer length:length - 1 encoding:NSUTF8StringEncoding];
}

NSDictionary *AbyssSwapFixCollectBasic(void) {
    NSString *machine = AbyssSwapFixSystemString("hw.machine");
    NSString *build = AbyssSwapFixSystemString("kern.osversion");
    NSMutableDictionary *details = [@{
        @"machine": machine ?: @"无法读取", @"build": build ?: @"无法读取",
        @"expectedMachine": @"iPhone16,2", @"expectedBuild": @"21D61",
        @"expectedKernelUUID": AbyssSwapFixKernelUUID,
        @"uid": @(getuid()), @"euid": @(geteuid()), @"probePerformed": @NO,
        @"kernelReadVerified": @NO, @"expansionEnabled": @NO,
        @"notice": AbyssSwapFixNotice
    } mutableCopy];
    if (!machine || !build)
        return AbyssSwapFixResult(NO, @"basic.identity", @"无法完整读取设备身份，已停止。", details);
    BOOL match = [machine isEqualToString:@"iPhone16,2"] && [build isEqualToString:@"21D61"];
    return AbyssSwapFixResult(match, @"basic.identity", match ?
        @"基础身份符合 iPhone16,2 / 21D61；尚未加载库、验证原语或启用扩容。" :
        @"设备型号或系统构建不完全匹配，拒绝继续。", details);
}

// 比较 inode、元数据和修改时间。保留描述符，并在加载前后重新散列实际文件。
static BOOL AbyssSwapFixSameFile(const struct stat *a, const struct stat *b) {
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino &&
        a->st_mode == b->st_mode && a->st_uid == b->st_uid && a->st_gid == b->st_gid &&
        a->st_nlink == b->st_nlink && a->st_size == b->st_size &&
        a->st_mtimespec.tv_sec == b->st_mtimespec.tv_sec &&
        a->st_mtimespec.tv_nsec == b->st_mtimespec.tv_nsec &&
        a->st_ctimespec.tv_sec == b->st_ctimespec.tv_sec &&
        a->st_ctimespec.tv_nsec == b->st_ctimespec.tv_nsec;
}
static BOOL AbyssSwapFixTrustedMode(const struct stat *s, BOOL directory) {
    return (directory ? S_ISDIR(s->st_mode) : S_ISREG(s->st_mode)) &&
        s->st_uid == 0 && !(s->st_mode & (S_IWGRP | S_IWOTH)) &&
        (directory || (s->st_nlink == 1 && s->st_size > 0 && s->st_size <= 32 * 1024 * 1024));
}
static BOOL AbyssSwapFixHash(AbyssSwapFixPinnedFile *file, NSString **error) {
    struct stat before, after;
    if (fstat(file->fd, &before) != 0 || !AbyssSwapFixTrustedMode(&before, NO) ||
        !AbyssSwapFixSameFile(&file->identity, &before)) {
        *error = @"库文件属性发生变化或不满足 root 所有、不可由组/其他用户写入的要求。";
        return NO;
    }
    CC_SHA256_CTX context;
    if (CC_SHA256_Init(&context) != 1) { *error = @"SHA-256 初始化失败。"; return NO; }
    uint8_t buffer[16384];
    off_t offset = 0;
    while (offset < before.st_size) {
        size_t size = (size_t)MIN((off_t)sizeof(buffer), before.st_size - offset);
        ssize_t count = pread(file->fd, buffer, size, offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0 || CC_SHA256_Update(&context, buffer, (CC_LONG)count) != 1) {
            *error = @"读取实际库文件或计算 SHA-256 失败。"; return NO;
        }
        offset += count;
    }
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    if (CC_SHA256_Final(digest, &context) != 1 || fstat(file->fd, &after) != 0 ||
        !AbyssSwapFixSameFile(&before, &after)) {
        *error = @"散列期间文件发生变化或 SHA-256 失败。"; return NO;
    }
    char hex[CC_SHA256_DIGEST_LENGTH * 2 + 1];
    const char *digits = "0123456789abcdef";
    for (size_t i = 0; i < sizeof(digest); i++) {
        hex[i * 2] = digits[digest[i] >> 4]; hex[i * 2 + 1] = digits[digest[i] & 15];
    }
    hex[sizeof(hex) - 1] = 0;
    if (strcmp(hex, file->hash) != 0) {
        *error = [NSString stringWithFormat:@"%s 的 SHA-256 不匹配官方 3.0.13-30 basebin；拒绝初始化。", file->name];
        return NO;
    }
    return YES;
}

static BOOL AbyssSwapFixVerifyPinned(int directoryFD, NSString *directory,
                                    const struct stat *directoryIdentity,
                                    AbyssSwapFixPinnedFile files[AbyssSwapFixFileCount], NSString **error) {
    struct stat opened, named;
    if (fstat(directoryFD, &opened) != 0 || lstat(directory.fileSystemRepresentation, &named) != 0 ||
        !AbyssSwapFixSameFile(directoryIdentity, &opened) ||
        !AbyssSwapFixSameFile(directoryIdentity, &named)) {
        *error = @"basebin 目录已变化或被替换，已停止。"; return NO;
    }
    for (size_t i = 0; i < AbyssSwapFixFileCount; i++) {
        if (fstatat(directoryFD, files[i].name, &named, AT_SYMLINK_NOFOLLOW) != 0 ||
            !AbyssSwapFixSameFile(&files[i].identity, &named) ||
            !AbyssSwapFixHash(&files[i], error)) {
            if (!*error) *error = @"库路径与已打开文件不再一致，已停止。";
            return NO;
        }
    }
    return YES;
}
static BOOL AbyssSwapFixImageFile(const char *imagePath, AbyssSwapFixPinnedFile *file) {
    if (!imagePath) return NO;
    struct stat s;
    // dladdr/dyld 的路径可能采用 /var 别名；stat 的 inode 必须等于已验证文件。
    return stat(imagePath, &s) == 0 && AbyssSwapFixSameFile(&file->identity, &s);
}
static BOOL AbyssSwapFixLoadedImages(AbyssSwapFixPinnedFile files[AbyssSwapFixFileCount], void *symbols[3],
                                    NSString **error) {
    const void *base = NULL;
    for (size_t i = 0; i < AbyssSwapFixSymbolCount; i++) {
        Dl_info info = {0};
        if (!symbols[i] || dladdr(symbols[i], &info) == 0 ||
            !AbyssSwapFixImageFile(info.dli_fname, &files[0]) ||
            (base && base != info.dli_fbase)) {
            *error = @"初始化、读取或系统信息符号并非来自同一个已验证官方库。"; return NO;
        }
        base = info.dli_fbase;
    }
    unsigned int matches[AbyssSwapFixFileCount] = {0};
    uint32_t count = _dyld_image_count();
    if (count > 8192) { *error = @"加载映像数量异常。"; return NO; }
    for (uint32_t i = 0; i < count; i++) {
        const char *path = _dyld_get_image_name(i);
        if (!path) continue;
        const char *name = strrchr(path, '/'); name = name ? name + 1 : path;
        for (size_t j = 0; j < AbyssSwapFixFileCount; j++) {
            if (strcmp(name, files[j].name) == 0) {
                if (!AbyssSwapFixImageFile(path, &files[j]) || ++matches[j] != 1) {
                    *error = @"发现同名但异源或重复加载的越狱库，拒绝初始化。"; return NO;
                }
            }
        }
    }
    for (size_t i = 0; i < AbyssSwapFixFileCount; i++) {
        if (matches[i] != 1) { *error = @"未能确认全部同源运行时依赖已加载。"; return NO; }
    }
    return YES;
}

// 所有内核访问都经过带明确返回状态的 kreadbuf；不用无状态的 kread32/kread64。
static BOOL AbyssSwapFixRead(AbyssSwapFixReadFunction readFunction, uint64_t address,
                             void *output, size_t size, uint64_t low, uint64_t high,
                             NSString **error) {
    if (!AbyssSwapFixRange(address, size, low, high)) {
        *error = @"内核读取地址越界或存在整数溢出，已停止。"; return NO;
    }
    memset(output, 0, size);
    int status = readFunction(address, output, size);
    if (status != 0) {
        *error = [NSString stringWithFormat:@"kreadbuf 在 %@ 返回非零状态 %d，已停止；零值不被当作失败。",
                  AbyssSwapFixHex(address), status];
        return NO;
    }
    return YES;
}
static BOOL AbyssSwapFixMachName(const char bytes[16], const char *expected) {
    size_t n = strlen(expected);
    return n < 16 && memcmp(bytes, expected, n) == 0 && bytes[n] == 0;
}
static BOOL AbyssSwapFixMachAddress(uint64_t actual, uint64_t expected, uint64_t slide) {
    uint64_t relocated;
    return actual == expected || (AbyssSwapFixAdd(expected, slide, &relocated) && actual == relocated);
}

// 只允许审计范围内的 Mach-O；外 KC 的 UUID 绝不代替内部 kernel UUID。
static BOOL AbyssSwapFixMach(AbyssSwapFixReadFunction readFunction, uint64_t address,
                             uint64_t slide, BOOL collection, uint64_t low, uint64_t high,
                             NSMutableDictionary *details, NSString **error) {
    struct mach_header_64 header = {0};
    if (!AbyssSwapFixRead(readFunction, address, &header, sizeof(header), low, high, error)) return NO;
    if (header.magic != MH_MAGIC_64 || header.cputype != CPU_TYPE_ARM64 ||
        ((uint32_t)header.cpusubtype & 0x00ffffffU) != 2 ||
        header.filetype != (collection ? MH_FILESET : MH_EXECUTE) ||
        header.ncmds == 0 || header.ncmds > 1024 ||
        header.sizeofcmds < header.ncmds * sizeof(struct load_command) ||
        header.sizeofcmds > 256 * 1024 || (header.sizeofcmds & 7)) {
        *error = @"Mach-O 类型、架构或加载命令边界不符合目标内核。"; return NO;
    }
    uint64_t commandsAddress;
    if (!AbyssSwapFixAdd(address, sizeof(header), &commandsAddress)) {
        *error = @"Mach-O 加载命令地址溢出。"; return NO;
    }
    NSMutableData *data = [NSMutableData dataWithLength:header.sizeofcmds];
    if (!AbyssSwapFixRead(readFunction, commandsAddress, data.mutableBytes,
                         data.length, low, high, error)) return NO;
    const uint8_t *bytes = data.bytes;
    size_t offset = 0;
    unsigned int uuidCount = 0, entryCount = 0, commonCount = 0, textCount = 0;
    NSString *uuid = nil;
    for (uint32_t i = 0; i < header.ncmds; i++) {
        if (offset > data.length || data.length - offset < sizeof(struct load_command)) {
            *error = @"Mach-O 加载命令被截断。"; return NO;
        }
        struct load_command command;
        memcpy(&command, bytes + offset, sizeof(command));
        if (command.cmdsize < sizeof(command) || (command.cmdsize & 7) || command.cmdsize > data.length - offset) {
            *error = @"Mach-O 加载命令长度非法。"; return NO;
        }
        const uint8_t *cursor = bytes + offset;
        if (command.cmd == LC_UUID) {
            if (command.cmdsize != sizeof(struct uuid_command) || ++uuidCount != 1) {
                *error = @"Mach-O UUID 命令长度错误或重复。"; return NO;
            }
            struct uuid_command u; memcpy(&u, cursor, sizeof(u));
            uuid = [[NSUUID alloc] initWithUUIDBytes:u.uuid].UUIDString;
        } else if (command.cmd == LC_FILESET_ENTRY) {
            if (!collection || command.cmdsize < sizeof(struct fileset_entry_command)) {
                *error = @"fileset 入口位置或长度非法。"; return NO;
            }
            struct fileset_entry_command entry; memcpy(&entry, cursor, sizeof(entry));
            uint32_t stringOffset = entry.entry_id.offset;
            if (stringOffset < sizeof(entry) || stringOffset >= command.cmdsize ||
                !memchr(cursor + stringOffset, 0, command.cmdsize - stringOffset)) {
                *error = @"fileset 入口名称未在有界命令内终止。"; return NO;
            }
            if (strcmp((const char *)cursor + stringOffset, "com.apple.kernel") == 0) {
                if (++entryCount != 1 || entry.fileoff != 0x8000 ||
                    !AbyssSwapFixMachAddress(entry.vmaddr, AbyssSwapFixInner, slide)) {
                    *error = @"com.apple.kernel 入口不匹配审计映像头，拒绝推测偏移。"; return NO;
                }
            }
        } else if (command.cmd == LC_SEGMENT_64) {
            if (command.cmdsize < sizeof(struct segment_command_64)) {
                *error = @"Mach-O 段命令过短。"; return NO;
            }
            struct segment_command_64 segment; memcpy(&segment, cursor, sizeof(segment));
            if (segment.nsects > (command.cmdsize - sizeof(segment)) / sizeof(struct section_64) ||
                sizeof(segment) + (uint64_t)segment.nsects * sizeof(struct section_64) != command.cmdsize ||
                segment.vmsize > UINT64_MAX - segment.vmaddr) {
                *error = @"Mach-O 段/节边界非法。"; return NO;
            }
            if (AbyssSwapFixMachName(segment.segname, "__TEXT")) {
                if (++textCount != 1 || !AbyssSwapFixMachAddress(segment.vmaddr,
                    collection ? AbyssSwapFixKC : AbyssSwapFixInner, slide)) {
                    *error = @"Mach-O __TEXT 基址不匹配。"; return NO;
                }
            }
            for (uint32_t s = 0; s < segment.nsects; s++) {
                struct section_64 section;
                memcpy(&section, cursor + sizeof(segment) + s * sizeof(section), sizeof(section));
                if (!collection && AbyssSwapFixMachName(segment.segname, "__DATA") &&
                    AbyssSwapFixMachName(section.segname, "__DATA") &&
                    AbyssSwapFixMachName(section.sectname, "__common")) {
                    if (++commonCount != 1 ||
                        !AbyssSwapFixMachAddress(section.addr, AbyssSwapFixCommon, slide) ||
                        section.size != AbyssSwapFixCommonSize ||
                        (section.flags & SECTION_TYPE) != S_ZEROFILL ||
                        !AbyssSwapFixRange(section.addr, section.size, segment.vmaddr, segment.vmaddr + segment.vmsize)) {
                        *error = @"内部 kernel 的 __DATA.__common 范围与审计不符。"; return NO;
                    }
                }
            }
        }
        offset += command.cmdsize;
    }
    NSString *expectedUUID = collection ? AbyssSwapFixCollectionUUID : AbyssSwapFixKernelUUID;
    if (offset != data.length || uuidCount != 1 || textCount != 1 ||
        ![uuid isEqualToString:expectedUUID] || (collection ? entryCount != 1 : commonCount != 1)) {
        *error = collection ? @"外层 KC 身份或内部入口验证失败；不能把 KC UUID 当作 kernel UUID。" :
                              @"内部 kernel UUID 或目标公共区验证失败，禁止读取参数。";
        return NO;
    }
    details[collection ? @"collection" : @"kernel"] = @{
        @"header": AbyssSwapFixHex(address), @"uuid": uuid,
        @"ncmds": @(header.ncmds), @"sizeofcmds": @(header.sizeofcmds)};
    return YES;
}

NSDictionary *AbyssSwapFixProbe(NSString *libraryPath) {
    pthread_mutex_lock(&AbyssSwapFixProbeLock);
    BOOL attempted = AbyssSwapFixProbeAttempted;
    AbyssSwapFixProbeAttempted = YES;
    pthread_mutex_unlock(&AbyssSwapFixProbeLock);
    if (attempted) return AbyssSwapFixResult(NO, @"probe.once",
        @"本进程已接受过一次检测；为避免重复初始化，请重启服务后重新确认。",
        @{@"notice": AbyssSwapFixNotice, @"restartRequired": @YES});

    NSDictionary *basic = AbyssSwapFixCollectBasic();
    NSMutableDictionary *details = [basic[@"details"] mutableCopy];
    details[@"probePerformed"] = @YES;
    details[@"initializationAttempted"] = @NO;
    details[@"libraryLoaded"] = @NO;
    details[@"restartRequired"] = @YES;
    if (![basic[@"ok"] boolValue])
        return AbyssSwapFixResult(NO, @"probe.identity", basic[@"message"], details);
    if (getuid() != 0 || geteuid() != 0)
        return AbyssSwapFixResult(NO, @"probe.privilege", @"真实 UID 和有效 UID 必须同时为 0；未调用初始化。", details);

    // 只接受服务传入的实际 basebin 库。目录选择/活跃 RootHide 根由服务的官方 jbroot API 负责。
    if (![libraryPath isKindOfClass:[NSString class]] || !libraryPath.isAbsolutePath ||
        ![libraryPath.lastPathComponent isEqualToString:@"libjailbreak.dylib"] ||
        [libraryPath rangeOfString:[NSString stringWithFormat:@"%C", (unichar)0]].location != NSNotFound) {
        return AbyssSwapFixResult(NO, @"probe.path", @"库路径必须是无空字符的绝对 libjailbreak.dylib 路径。", details);
    }
    char resolved[PATH_MAX];
    struct stat original;
    if (lstat(libraryPath.fileSystemRepresentation, &original) != 0 ||
        !AbyssSwapFixTrustedMode(&original, NO) || !realpath(libraryPath.fileSystemRepresentation, resolved)) {
        return AbyssSwapFixResult(NO, @"probe.path", @"库不存在、是符号链接、属性不可信或无法解析实际路径。", details);
    }
    NSString *canonical = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved length:strlen(resolved)];
    NSString *directory = canonical.stringByDeletingLastPathComponent;
    if (!canonical || ![directory.lastPathComponent isEqualToString:@"basebin"] ||
        ![canonical.lastPathComponent isEqualToString:@"libjailbreak.dylib"]) {
        return AbyssSwapFixResult(NO, @"probe.path", @"实际文件的父目录必须为 basebin；不接受 App 顶层库。", details);
    }
    int directoryFD = open(directory.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat directoryIdentity;
    if (directoryFD < 0 || fstat(directoryFD, &directoryIdentity) != 0 ||
        !AbyssSwapFixTrustedMode(&directoryIdentity, YES)) {
        if (directoryFD >= 0) close(directoryFD);
        return AbyssSwapFixResult(NO, @"probe.path", @"basebin 必须是 root 所有且组/其他用户不可写的真实目录。", details);
    }
    // 同套 basebin 的直接/传递依赖均绑定原始字节；独立安装的 ElleKit 不冒称为同源。
    // Apple 系统依赖及可选 @rpath/CydiaSubstrate 依赖系统/越狱信任链，不在散列证明范围内。
    AbyssSwapFixPinnedFile files[AbyssSwapFixFileCount] = {
        {.fd = -1, .name = "libjailbreak.dylib", .hash = "a0de2870057d7a8068dffdf6782cb8fdec6b1ff6434b5e68d1e42d6a81c4a6c9"},
        {.fd = -1, .name = "libchoma.dylib", .hash = "3fea3d2bbfa266518f2ad4b40dbc67ee8167c5779b30d1f437e4d0853ee92425"},
        {.fd = -1, .name = "libroothider.dylib", .hash = "5f91ba485be7f150e0f8984ba008030d3ad959e40a429fee5492d74ad0791e30"},
        {.fd = -1, .name = "libxpf.dylib", .hash = "494e007a9c6c152be106a2f78973876939bbbe1c98cd8609fba3124515ba8c29"}
    };
    NSString *error = nil;
    @try {
        details[@"libraryPath"] = canonical;
        details[@"dependencyPolicy"] = @"主库及 libchoma/libroothider/libxpf 按官方散列校验；Apple 系统库及独立安装的可选 ElleKit/CydiaSubstrate 依赖运行环境信任链，不在同源散列证明范围。";
        details[@"pathTrustBoundary"] = @"保留文件/目录描述符，拒绝末级符号链接，前后核对 inode、属性与散列；不是对恶意 root、已被注入的进程或并发祖先目录替换的绝对防护。";
        for (size_t i = 0; i < AbyssSwapFixFileCount; i++) {
            files[i].fd = openat(directoryFD, files[i].name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
            if (files[i].fd < 0 || fstat(files[i].fd, &files[i].identity) != 0 ||
                !AbyssSwapFixTrustedMode(&files[i].identity, NO) ||
                (i == 0 && (files[i].identity.st_size != 605664 ||
                            !AbyssSwapFixSameFile(&original, &files[i].identity)))) {
                return AbyssSwapFixResult(NO, @"probe.files", @"主库或同目录依赖缺失、可被非 root 写入、不是普通单链接文件，或打开期间被替换。", details);
            }
        }
        if (!AbyssSwapFixVerifyPinned(directoryFD, directory, &directoryIdentity, files, &error))
            return AbyssSwapFixResult(NO, @"probe.sha256", error, details);
        details[@"sha256"] = @{
            @"libjailbreak.dylib": [NSString stringWithUTF8String:files[0].hash],
            @"libchoma.dylib": [NSString stringWithUTF8String:files[1].hash],
            @"libroothider.dylib": [NSString stringWithUTF8String:files[2].hash],
            @"libxpf.dylib": [NSString stringWithUTF8String:files[3].hash]};

        // 已加载主库可能指向文件被更新前的映像；本模块不重用这种无法重新证明的状态。
        uint32_t loadedCount = _dyld_image_count();
        for (uint32_t i = 0; i < loadedCount; i++) {
            const char *path = _dyld_get_image_name(i);
            const char *name = path ? strrchr(path, '/') : NULL;
            if (path && strcmp(name ? name + 1 : path, "libjailbreak.dylib") == 0)
                return AbyssSwapFixResult(NO, @"probe.preloaded", @"主库在本次检测前已经加载，不能证明初始化状态；请使用不预加载主库的独立服务。", details);
        }
        dlerror();
        AbyssSwapFixLibraryHandle = dlopen(canonical.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (!AbyssSwapFixLibraryHandle) {
            const char *loaderError = dlerror();
            if (loaderError) details[@"loaderError"] = [NSString stringWithUTF8String:loaderError] ?: @"加载器错误无法解码";
            return AbyssSwapFixResult(NO, @"probe.dlopen", @"动态库加载失败；文件存在不代表签名、依赖或运行环境可用。", details);
        }
        details[@"libraryLoaded"] = @YES;
        void *symbols[3] = {
            dlsym(AbyssSwapFixLibraryHandle, "jbclient_initialize_primitives"),
            dlsym(AbyssSwapFixLibraryHandle, "kreadbuf"),
            dlsym(AbyssSwapFixLibraryHandle, "gSystemInfo")
        };
        if (!AbyssSwapFixVerifyPinned(directoryFD, directory, &directoryIdentity, files, &error) ||
            !AbyssSwapFixLoadedImages(files, symbols, &error))
            return AbyssSwapFixResult(NO, @"probe.loadedIdentity", error, details);
        // dlopen 可能执行构造器，初始化前必须重新核对两种 UID。
        if (getuid() != 0 || geteuid() != 0)
            return AbyssSwapFixResult(NO, @"probe.privilege", @"加载后 UID/EUID 不再同时为 0，未调用初始化。", details);
        AbyssSwapFixInitializeFunction initialize = (AbyssSwapFixInitializeFunction)symbols[0];
        AbyssSwapFixReadFunction readFunction = (AbyssSwapFixReadFunction)symbols[1];
        details[@"initializationAttempted"] = @YES;
        int status = initialize();
        details[@"initializationStatus"] = @(status);
        if (status != 0)
            return AbyssSwapFixResult(NO, @"probe.initialize", @"原语初始化返回非零，已停止。可能涉及服务、信任、沙箱或 RootHide 过滤；不自动重试，库保留至进程结束。", details);

        // gSystemInfo 是结构对象而非指针变量；+0x10 是 SPTM，绝不能拿来作为 kernel base。
        uint64_t prefix[5] = {0};
        memcpy(prefix, symbols[2], sizeof(prefix));
        uint64_t slide = prefix[0], staticBase = prefix[1], base = prefix[4];
        details[@"gSystemInfo"] = @{@"slide": AbyssSwapFixHex(slide),
            @"staticBase": AbyssSwapFixHex(staticBase), @"base": AbyssSwapFixHex(base),
            @"baseFieldOffset": @"0x20", @"objectNotPointer": @YES};
        uint64_t calculatedBase, kc, inner, common, end;
        if ((staticBase != AbyssSwapFixKC && staticBase != AbyssSwapFixInner) ||
            (slide & UINT64_C(0x3fff)) || slide > UINT64_C(0x100000000) ||
            !AbyssSwapFixAdd(staticBase, slide, &calculatedBase) || calculatedBase != base ||
            !AbyssSwapFixAdd(AbyssSwapFixKC, slide, &kc) ||
            !AbyssSwapFixAdd(AbyssSwapFixInner, slide, &inner) ||
            !AbyssSwapFixAdd(AbyssSwapFixCommon, slide, &common) ||
            !AbyssSwapFixAdd(common, AbyssSwapFixCommonSize, &end) ||
            kc < UINT64_C(0xfffffff000000000) || end > UINT64_C(0xfffffff800000000) ||
            inner <= kc || common <= inner || end <= common) {
            return AbyssSwapFixResult(NO, @"probe.addresses", @"gSystemInfo 基址关系、16 KiB 对齐、保守 slide 上限或内核地址范围不符合审计；不进行猜测式读取。", details);
        }
        details[@"baseKind"] = staticBase == AbyssSwapFixKC ? @"kernelCollection" : @"innerKernelHeader";
        details[@"collectionBase"] = AbyssSwapFixHex(kc);
        details[@"innerHeader"] = AbyssSwapFixHex(inner);
        details[@"allowedReadEndExclusive"] = AbyssSwapFixHex(end);
        if (!AbyssSwapFixMach(readFunction, kc, slide, YES, kc, end, details, &error))
            return AbyssSwapFixResult(NO, @"probe.collection", error, details);
        if (!AbyssSwapFixMach(readFunction, inner, slide, NO, kc, end, details, &error))
            return AbyssSwapFixResult(NO, @"probe.kernelUUID", error, details);
        if (memcmp(prefix, symbols[2], sizeof(prefix)) != 0)
            return AbyssSwapFixResult(NO, @"probe.sysinfoChanged", @"验证过程中 gSystemInfo 发生变化，已停止。", details);

        // 先完整核对整个表，再读任何目标参数；每项必须落在已验证的 zerofill 公共区。
        const size_t parameterCount = sizeof(AbyssSwapFixParameters) / sizeof(AbyssSwapFixParameters[0]);
        uint64_t addresses[sizeof(AbyssSwapFixParameters) / sizeof(AbyssSwapFixParameters[0])];
        for (size_t i = 0; i < parameterCount; i++) {
            const AbyssSwapFixParameter *p = &AbyssSwapFixParameters[i];
            if ((p->width != 4 && p->width != 8) || (p->address & (p->width - 1)) ||
                !AbyssSwapFixRange(p->address, p->width, AbyssSwapFixCommon, AbyssSwapFixCommon + AbyssSwapFixCommonSize) ||
                !AbyssSwapFixAdd(p->address, slide, &addresses[i]) ||
                !AbyssSwapFixRange(addresses[i], p->width, common, end)) {
                return AbyssSwapFixResult(NO, @"probe.parameterBounds", @"参数表宽度、对齐、边界或滑动地址非法；未读取参数。", details);
            }
        }
        NSMutableArray *values = [NSMutableArray arrayWithCapacity:parameterCount];
        for (size_t i = 0; i < parameterCount; i++) {
            const AbyssSwapFixParameter *p = &AbyssSwapFixParameters[i];
            uint8_t raw[8] = {0};
            if (!AbyssSwapFixRead(readFunction, addresses[i], raw, p->width, common, end, &error)) {
                details[@"parametersReadBeforeFailure"] = @(i);
                details[@"failedParameter"] = [NSString stringWithUTF8String:p->name];
                return AbyssSwapFixResult(NO, @"probe.parameters", error, details);
            }
            uint64_t value = 0;
            for (uint8_t j = 0; j < p->width; j++) value |= ((uint64_t)raw[j]) << (8 * j);
            // 全部原始整数使用十进制/十六进制字符串，避免 JSON/JavaScript 丢失 64 位精度。
            [values addObject:@{@"name": [NSString stringWithUTF8String:p->name],
                @"staticAddress": AbyssSwapFixHex(p->address), @"address": AbyssSwapFixHex(addresses[i]),
                @"widthBytes": @(p->width), @"rawUnsignedDecimal": AbyssSwapFixDecimal(value),
                @"rawHex": [NSString stringWithFormat:p->width == 4 ? @"0x%08llx" : @"0x%016llx", (unsigned long long)value]}];
        }
        details[@"parameters"] = [values copy];
        details[@"parameterCount"] = @(parameterCount);
        details[@"valueEncoding"] = @"小端原始位模式；无符号十进制及十六进制字符串；不假定值与历史设备截图一致。";
        details[@"snapshotAtomic"] = @NO;
        details[@"kernelReadVerified"] = @YES;
        return AbyssSwapFixResult(YES, @"probe.complete", @"设备、官方库及同源依赖、原语初始化、内外映像和内部 kernel UUID 均通过验证；已读取 10 项参数。仅验证读取，未启用扩容；各项不是同一时刻的原子快照。", details);
    } @finally {
        for (size_t i = 0; i < AbyssSwapFixFileCount; i++) if (files[i].fd >= 0) close(files[i].fd);
        close(directoryFD);
        // 特意不卸载 AbyssSwapFixLibraryHandle，原语函数及映射保留到服务进程退出。
    }
}
