// 仅远端macOS执行生产事务函数；替身仅替代目标原语，不加载越狱库。
#define ABYSS_SWAPFIX_POLICY_TEST 1
#import "../Kernel/AbyssSwapFixKernel.m"
#include <stdio.h>
static uint32_t AbyssSwapFixFixtureFlag;
static int AbyssSwapFixFixtureWrites,AbyssSwapFixFixtureFailure;
static BOOL AbyssSwapFixFixtureNoReserve,AbyssSwapFixFixtureReadFail;
static int AbyssSwapFixFixtureRead(uint64_t va,void *out,size_t width) {
    if(AbyssSwapFixFixtureReadFail)return -1;
    uint64_t value=0;
    switch(va) {
      case 0xfffffff02a5eeb48:value=AbyssSwapFixFixtureFlag;break;
      case 0xfffffff02a5ee564:value=65536;break;
      case 0xfffffff02a5ee9c8:value=81920;break;
      case 0xfffffff02a5aabb0:value=AbyssSwapFixFixtureNoReserve?10000:18192;break;
      case 0xfffffff02a5aaa94:value=10000;break;
      case 0xfffffff02a5d5b30:value=18192ULL*81920;break;
      case 0xfffffff02a5aaba8:value=0xfffffff030000000;break;
      case 0xfffffff02a5d5b28:value=0xfffffff040000000;break;
      case 0xfffffff02a5af190:value=5;break;
      case 0xfffffff02a5f4e60:case 0xfffffff02a5eec58:value=1;break;
      default:return -1;
    }
    memcpy(out,&value,width);return 0;
}
static int AbyssSwapFixFixtureWrite(uint64_t va,const void *data,size_t width) {
    if(va!=0xfffffff02a5eeb48 || width!=4)abort();
    AbyssSwapFixFixtureWrites++;memcpy(&AbyssSwapFixFixtureFlag,data,4);
    if(AbyssSwapFixFixtureFailure && AbyssSwapFixFixtureWrites==1)return -1;
    return 0;
}
static void AbyssSwapFixCheckPolicy(BOOL condition,const char *reason){if(!condition){fprintf(stderr,"%s\n",reason);exit(1);}}
int main(void) {@autoreleasepool {
    AbyssSwapFixCheckPolicy(getuid()==0,"root fixture required");
    char path[]="/tmp/AbyssSwapFix-policy-XXXXXX";AbyssSwapFixCheckPolicy(mkdtemp(path)!=NULL,"mkdtemp");
    int dir=open(path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW);AbyssSwapFixCheckPolicy(dir>=0,"directory");
    AbyssSwapFixPolicyTestWriter=AbyssSwapFixFixtureWrite;
    NSMutableDictionary *(^details)(void)=^{return [@{@"kernelReadVerified":@YES} mutableCopy];};
    NSDictionary *(^perform)(NSString *)=^NSDictionary *(NSString *action){return AbyssSwapFixPolicy(action,dir,AbyssSwapFixFixtureRead,0,AbyssSwapFixCommon,AbyssSwapFixCommon+AbyssSwapFixCommonSize,details());};
    AbyssSwapFixFixtureNoReserve=YES;
    AbyssSwapFixCheckPolicy(![perform(@"apply")[@"ok"] boolValue] && AbyssSwapFixFixtureWrites==0,"missing reserve must not write");
    AbyssSwapFixFixtureNoReserve=NO;AbyssSwapFixFixtureReadFail=YES;
    AbyssSwapFixCheckPolicy(![perform(@"apply")[@"ok"] boolValue] && AbyssSwapFixFixtureWrites==0,"read failure must not write");
    AbyssSwapFixFixtureReadFail=NO;
    NSDictionary *applied=perform(@"apply");
    AbyssSwapFixCheckPolicy([applied[@"ok"] boolValue] && [applied[@"details"][@"policyApplied"] boolValue] && ![applied[@"details"][@"expansionEnabled"] boolValue] && AbyssSwapFixFixtureFlag==1,"real fixed-field apply");
    BOOL missing=NO;NSDictionary *journal=AbyssSwapFixJournalRead(dir,&missing);
    AbyssSwapFixCheckPolicy([journal[@"original"] isEqual:@0] && [journal[@"state"] isEqual:@"applied"],"durable original snapshot");
    int previous=AbyssSwapFixFixtureWrites;
    AbyssSwapFixCheckPolicy(![perform(@"apply")[@"ok"] boolValue] && AbyssSwapFixFixtureWrites==previous,"cannot overwrite original journal");
    NSMutableDictionary *bad=[journal mutableCopy];bad[@"boot"]=@"other-boot";
    AbyssSwapFixCheckPolicy(AbyssSwapFixJournalWrite(dir,bad),"stale journal setup");
    AbyssSwapFixCheckPolicy(![perform(@"restore")[@"ok"] boolValue] && AbyssSwapFixFixtureWrites==previous,"cross boot restore must not write");
    AbyssSwapFixCheckPolicy(AbyssSwapFixJournalWrite(dir,journal),"restore journal setup");
    AbyssSwapFixCheckPolicy([perform(@"restore")[@"ok"] boolValue] && AbyssSwapFixFixtureFlag==0,"same-boot explicit restore");
    AbyssSwapFixFixtureWrites=0;AbyssSwapFixFixtureFailure=1;
    NSDictionary *failed=perform(@"apply");
    AbyssSwapFixCheckPolicy(![failed[@"ok"] boolValue] && [failed[@"details"][@"rollbackVerified"] boolValue] && AbyssSwapFixFixtureFlag==0 && AbyssSwapFixFixtureWrites==2,"partial write error must rollback and verify");
    unlinkat(dir,".AbyssSwapFix-policy.json",0);unlinkat(dir,".AbyssSwapFix-policy.lock",0);close(dir);rmdir(path);
    puts("production policy: reserve/read failures, apply, durable journal, no overwrite, boot binding, restore, partial-write rollback passed");
}}
