// 写能力只封装在固定4字节 App-swap 策略事务内；无地址/值输入接口，不修改容量布局和 freezer。
#include <sys/time.h>
#include <sys/file.h>
typedef int (*AbyssSwapFixWriteFunction)(uint64_t,const void *,size_t);
#if ABYSS_SWAPFIX_POLICY_TEST
static AbyssSwapFixWriteFunction AbyssSwapFixPolicyTestWriter;
#endif
static AbyssSwapFixWriteFunction AbyssSwapFixPolicyWriter(AbyssSwapFixReadFunction read) {
#if ABYSS_SWAPFIX_POLICY_TEST
    (void)read;return AbyssSwapFixPolicyTestWriter;
#else
    AbyssSwapFixWriteFunction writer=(AbyssSwapFixWriteFunction)dlsym(AbyssSwapFixLibraryHandle,"kwritebuf");
    Dl_info a={0},b={0};
    return writer && dladdr((void *)writer,&a) && dladdr((void *)read,&b) && a.dli_fbase==b.dli_fbase ? writer : NULL;
#endif
}
static BOOL AbyssSwapFixPolicyRead(AbyssSwapFixReadFunction read, uint64_t slide, uint64_t va, uint8_t width, uint64_t *value) {
    uint64_t address=0; *value=0;
    if(!AbyssSwapFixRange(va,width,AbyssSwapFixCommon,AbyssSwapFixCommon+AbyssSwapFixCommonSize) || !AbyssSwapFixAdd(va,slide,&address))return NO;
    return read(address,value,width)==0;
}
static NSString *AbyssSwapFixBootIdentity(void) {
    struct timeval boot={0};size_t length=sizeof(boot);
    if(sysctlbyname("kern.boottime",&boot,&length,NULL,0)!=0 || length!=sizeof(boot) || boot.tv_sec<=0)return nil;
    return [NSString stringWithFormat:@"%lld.%06d",(long long)boot.tv_sec,(int)boot.tv_usec];
}
static NSDictionary *AbyssSwapFixJournalRead(int dir, BOOL *missing) {
    *missing=NO; int fd=openat(dir,".AbyssSwapFix-policy.json",O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    if(fd<0){*missing=errno==ENOENT;return nil;}
    struct stat before,after;NSMutableData *data=nil;
    if(fstat(fd,&before)==0 && S_ISREG(before.st_mode) && before.st_uid==0 && before.st_nlink==1 && (before.st_mode&07777)==0600 && before.st_size>0 && before.st_size<=16384) {
        data=[NSMutableData dataWithLength:(NSUInteger)before.st_size]; size_t off=0;
        while(off<data.length){ssize_t n=pread(fd,(uint8_t *)data.mutableBytes+off,data.length-off,off);if(n<0&&errno==EINTR)continue;if(n<=0){data=nil;break;}off+=(size_t)n;}
        if(fstat(fd,&after)!=0 || !AbyssSwapFixSameFile(&before,&after))data=nil;
    }
    close(fd);if(!data)return nil;
    id value=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class]?value:nil;
}
static BOOL AbyssSwapFixJournalWrite(int dir, NSDictionary *journal) {
    NSData *data=[NSJSONSerialization dataWithJSONObject:journal options:NSJSONWritingSortedKeys error:nil];if(!data || data.length>16384)return NO;
    NSString *temp=[@".AbyssSwapFix-policy-" stringByAppendingString:NSUUID.UUID.UUIDString];
    int fd=openat(dir,temp.UTF8String,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);if(fd<0)return NO;
    BOOL ok=YES;size_t off=0;
    while(off<data.length){ssize_t n=write(fd,(const uint8_t *)data.bytes+off,data.length-off);if(n<0&&errno==EINTR)continue;if(n<=0){ok=NO;break;}off+=(size_t)n;}
    if(fsync(fd)!=0)ok=NO;close(fd);
    if(ok && renameat(dir,temp.UTF8String,dir,".AbyssSwapFix-policy.json")!=0)ok=NO;
    if(ok && fsync(dir)!=0)ok=NO;
    if(!ok)unlinkat(dir,temp.UTF8String,0);return ok;
}
static BOOL AbyssSwapFixJournalValue(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value)!=CFBooleanGetTypeID() && ([value isEqual:@0] || [value isEqual:@1]);
}
static NSDictionary *AbyssSwapFixPolicyLocked(NSString *action, int dir, AbyssSwapFixReadFunction read, uint64_t slide, uint64_t low, uint64_t high, NSMutableDictionary *details) {
    if(getuid()!=0 || geteuid()!=0)return AbyssSwapFixResult(NO,@"policy.privilege",@"策略操作必须保持真实及有效root身份，未写入。",details);
    (void)low;(void)high;
    details[@"expansionEnabled"]=@NO;details[@"capacityExpanded"]=@NO;details[@"policyApplied"]=@NO;
    details[@"scope"]=@"仅在现有启动预留内切换 App swap 策略；不增加文件数，不更改freezer/Jetsam/预算/reclaim，不保证新增可用容量。";
    NSString *boot=AbyssSwapFixBootIdentity();if(!boot)return AbyssSwapFixResult(NO,@"policy.boot",@"无法取得本次启动身份，拒绝写入。",details);
    uint64_t flag=0; const uint64_t target=UINT64_C(0xfffffff02a5eeb48);
    if(!AbyssSwapFixPolicyRead(read,slide,target,4,&flag) || flag>1)return AbyssSwapFixResult(NO,@"policy.read",@"策略原值读取失败或超出布尔范围。",details);
    BOOL missing=NO;NSDictionary *old=AbyssSwapFixJournalRead(dir,&missing);
    if(!old&&!missing)return AbyssSwapFixResult(NO,@"policy.journal",@"root事务日志不安全或损坏，拒绝写入。",details);
    BOOL sameBoot=old && [old[@"boot"] isEqual:boot] && [old[@"uuid"] isEqual:AbyssSwapFixKernelUUID] && [old[@"slide"] isEqual:AbyssSwapFixHex(slide)];
    if([action isEqual:@"restore"]) {
        if(!sameBoot || !AbyssSwapFixJournalValue(old[@"original"]) || ![old[@"applied"] isEqual:@1])return AbyssSwapFixResult(NO,@"policy.restore.identity",@"无属于本boot、UUID和slide的有效原值日志；不猜测恢复值。",details);
        if(![@[@"prepared",@"applied",@"recovery_required",@"restored"] containsObject:old[@"state"]])return AbyssSwapFixResult(NO,@"policy.restore.state",@"日志状态无效。",details);
        uint32_t original=[old[@"original"] unsignedIntValue];
        if(flag!=1 && flag!=original)return AbyssSwapFixResult(NO,@"policy.restore.conflict",@"策略已被外部修改，停止恢复。",details);
        AbyssSwapFixWriteFunction writer=AbyssSwapFixPolicyWriter(read);
        if(!writer)return AbyssSwapFixResult(NO,@"policy.write.symbol",@"写原语不属于已验证主库。",details);
        uint64_t address=target+slide,verify=0;
        if(flag!=original && (writer(address,&original,4)!=0 || !AbyssSwapFixPolicyRead(read,slide,target,4,&verify) || verify!=original))return AbyssSwapFixResult(NO,@"policy.restore.failed",@"恢复写入或回读失败，保留日志；未关闭freezer或终止App。",details);
        NSMutableDictionary *journal=[old mutableCopy];journal[@"state"]=@"restored";
        if(!AbyssSwapFixJournalWrite(dir,journal))return AbyssSwapFixResult(NO,@"policy.restore.journal",@"原值已恢复，但日志落盘失败；请保留此报告。",details);
        details[@"restored"]=@YES;return AbyssSwapFixResult(YES,@"policy.complete",@"App swap策略原值已回读恢复；已发生的换页不会被撤销，不调用freezer禁用。",details);
    }
    if(sameBoot && ![old[@"state"] isEqual:@"restored"])return AbyssSwapFixResult(NO,@"policy.pending",@"本boot已有事务，先恢复原值；不覆盖原始快照。",details);
    // 只读固定字段全部落在已验证common；保留系统已分配的数组、VA与文件上限。
    const uint64_t vas[]={0xfffffff02a5ee564,0xfffffff02a5ee9c8,0xfffffff02a5aabb0,0xfffffff02a5aaa94,0xfffffff02a5d5b30,0xfffffff02a5aaba8,0xfffffff02a5d5b28,0xfffffff02a5af190,0xfffffff02a5f4e60,0xfffffff02a5eec58};
    const uint8_t widths[]={4,4,4,4,8,8,8,4,4,4};uint64_t v[10]={0};
    for(size_t i=0;i<10;i++)if(!AbyssSwapFixPolicyRead(read,slide,vas[i],widths[i],&v[i]))return AbyssSwapFixResult(NO,@"policy.capacity.read",@"启动资源或子系统前提读取失败，未写入。",details);
    details[@"capacityPreflight"]=@{@"bufferBytes":@(v[0]),@"allocationBytes":@(v[1]),@"segmentLimit":@(v[2]),@"incoreLimit":@(v[3]),@"bufferVABytes":@(v[4]),@"fileLimit":@(v[7]),@"freezerSwapActive":@(v[8]),@"freezerEnabled":@(v[9])};
    BOOL pointers=v[5]>=UINT64_C(0xfffffff000000000) && v[5]<UINT64_C(0xfffffff800000000) && !(v[5]&0x3fff) && v[6]>=UINT64_C(0xfffffff000000000) && v[6]<UINT64_C(0xfffffff800000000) && !(v[6]&0x3fff);
    BOOL shape=(v[0]==65536 || v[0]==262144) && v[1]==v[0]+16384 && v[3]>0 && v[2]>v[3] && v[2]<=0x3ffffe && v[4]>=v[2]*v[1] && v[4]-v[2]*v[1]<16384;
    uint64_t reserved=shape?((v[2]-v[3])*v[1]+v[1]-1)/(128*1024*1024):0;
    details[@"reservedFileUpperBound"]=@(reserved);
    if(!pointers || !shape || !reserved || reserved>32 || !v[7] || v[7]>reserved || v[8]!=1 || v[9]!=1)return AbyssSwapFixResult(NO,@"policy.capacity.blocked",@"当前启动资源、文件上限或已启用的freezer-swap前提不能证明安全；不扩大预留、不强开子系统，未写入。",details);
    if(flag==1)return AbyssSwapFixResult(NO,@"policy.already",@"App swap策略原本已开启，本插件未产生配置变化，不冒称启用成功。",details);
    AbyssSwapFixWriteFunction writer=AbyssSwapFixPolicyWriter(read);
    if(!writer)return AbyssSwapFixResult(NO,@"policy.write.symbol",@"写原语不属于已验证主库，未写入。",details);
    NSMutableDictionary *journal=[@{@"schema":@1,@"boot":boot,@"uuid":AbyssSwapFixKernelUUID,@"slide":AbyssSwapFixHex(slide),@"original":@(flag),@"applied":@1,@"state":@"prepared",@"preflight":details[@"capacityPreflight"]} mutableCopy];
    if(!AbyssSwapFixJournalWrite(dir,journal))return AbyssSwapFixResult(NO,@"policy.snapshot",@"原值快照未可靠落盘，未写入。",details);
    uint64_t current=0;
    if(!AbyssSwapFixPolicyRead(read,slide,target,4,&current) || current!=flag)return AbyssSwapFixResult(NO,@"policy.conflict",@"写前原值已变化或读取失败，停止；保留快照。",details);
    for(size_t i=0;i<10;i++) {uint64_t fresh=0;if(!AbyssSwapFixPolicyRead(read,slide,vas[i],widths[i],&fresh) || fresh!=v[i])return AbyssSwapFixResult(NO,@"policy.preflight.changed",@"写前资源或模式已变化，停止并保留原值日志。",details);}
    if(![boot isEqual:AbyssSwapFixBootIdentity()])return AbyssSwapFixResult(NO,@"policy.boot.changed",@"启动身份变化，拒绝写入。",details);
    uint32_t applied=1;uint64_t verify=0;
    BOOL ok=writer(target+slide,&applied,4)==0 && AbyssSwapFixPolicyRead(read,slide,target,4,&verify) && verify==1;
    if(ok){journal[@"state"]=@"applied";ok=AbyssSwapFixJournalWrite(dir,journal);}
    if(!ok) {
        uint32_t original=(uint32_t)flag;uint64_t observed=0;
        BOOL canRestore=AbyssSwapFixPolicyRead(read,slide,target,4,&observed) && (observed==flag || observed==1);
        BOOL restored=canRestore && writer(target+slide,&original,4)==0 && AbyssSwapFixPolicyRead(read,slide,target,4,&observed) && observed==flag;
        journal[@"state"]=restored?@"restored":@"recovery_required";BOOL recorded=AbyssSwapFixJournalWrite(dir,journal);
        details[@"rollbackVerified"]=@(restored);details[@"rollbackJournalSaved"]=@(recorded);
        return AbyssSwapFixResult(NO,@"policy.apply.failed",@"策略应用或事务落盘失败；已尝试原值恢复，结果见rollback字段。未改freezer/Jetsam。",details);
    }
    details[@"policyApplied"]=@YES;
    return AbyssSwapFixResult(YES,@"policy.complete",@"App swap策略已写入并回读；保留原启动资源和文件上限。未证明容量扩展或后台效果，不能称4GB已可用。",details);
}

// 多个误启动服务也不能并行覆盖同一root原值日志；锁文件不包含授权值。
static NSDictionary *AbyssSwapFixPolicy(NSString *action, int dir, AbyssSwapFixReadFunction read, uint64_t slide, uint64_t low, uint64_t high, NSMutableDictionary *details) {
    int fd=openat(dir,".AbyssSwapFix-policy.lock",O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK,0600);
    struct stat s;
    if(fd<0)return AbyssSwapFixResult(NO,@"policy.lock",@"无法建立root事务互斥，未写入。",details);
    BOOL safe=fstat(fd,&s)==0 && S_ISREG(s.st_mode) && s.st_uid==0 && s.st_nlink==1 && (s.st_mode&07777)==0600;
    if(!safe || flock(fd,LOCK_EX|LOCK_NB)!=0){close(fd);return AbyssSwapFixResult(NO,@"policy.lock",@"事务锁不安全或另一个操作尚未结束，未写入。",details);}
    @try {return AbyssSwapFixPolicyLocked(action,dir,read,slide,low,high,details);}
    @finally {flock(fd,LOCK_UN);close(fd);}
}
