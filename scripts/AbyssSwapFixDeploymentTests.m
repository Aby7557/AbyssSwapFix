#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#include <mach-o/loader.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#import "../Kernel/AbyssSwapFixDeployment.h"
static void AbyssSwapFixPutBE(uint8_t *p,uint32_t n){p[0]=n>>24;p[1]=n>>16;p[2]=n>>8;p[3]=n;}
static void AbyssSwapFixPutLE(uint8_t *p,uint32_t n){memcpy(p,&n,4);}
static NSString *AbyssSwapFixDigest(NSData *d){uint8_t h[32];CC_SHA256(d.bytes,(CC_LONG)d.length,h);NSMutableString *s=[NSMutableString string];for(int i=0;i<32;i++)[s appendFormat:@"%02x",h[i]];return s;}
static void AbyssSwapFixSign(uint8_t *s){CC_SHA256(s,4096,s+4096+20+44);}
static void AbyssSwapFixDeployCheck(BOOL yes){if(!yes)abort();}
int main(void){@autoreleasepool{
    NSMutableData *data=[NSMutableData dataWithLength:24576];uint8_t *b=data.mutableBytes;
    AbyssSwapFixPutBE(b,0xcafebabe);AbyssSwapFixPutBE(b+4,2);
    for(int i=0;i<2;i++){
        size_t off=i?16384:4096;uint32_t sub=i?0x80000002:0;uint8_t *a=b+8+i*20;
        AbyssSwapFixPutBE(a,0x100000c);AbyssSwapFixPutBE(a+4,sub);AbyssSwapFixPutBE(a+8,(uint32_t)off);AbyssSwapFixPutBE(a+12,8192);AbyssSwapFixPutBE(a+16,12);
        uint8_t *s=b+off;AbyssSwapFixPutLE(s,0xfeedfacf);AbyssSwapFixPutLE(s+4,0x100000c);AbyssSwapFixPutLE(s+8,sub);AbyssSwapFixPutLE(s+16,2);AbyssSwapFixPutLE(s+20,168);
        AbyssSwapFixPutLE(s+32,LC_SEGMENT_64);AbyssSwapFixPutLE(s+36,152);memcpy(s+40,"__TEXT",6);AbyssSwapFixPutLE(s+96,1);memcpy(s+104,"__text",6);memcpy(s+120,"__TEXT",6);
        AbyssSwapFixPutLE(s+184,LC_CODE_SIGNATURE);AbyssSwapFixPutLE(s+188,16);AbyssSwapFixPutLE(s+192,4096);AbyssSwapFixPutLE(s+196,96);
        uint8_t *super=s+4096;AbyssSwapFixPutBE(super,0xfade0cc0);AbyssSwapFixPutBE(super+4,96);AbyssSwapFixPutBE(super+8,1);AbyssSwapFixPutBE(super+16,20);
        uint8_t *cd=super+20;AbyssSwapFixPutBE(cd,0xfade0c02);AbyssSwapFixPutBE(cd+4,76);AbyssSwapFixPutBE(cd+16,44);AbyssSwapFixPutBE(cd+28,1);AbyssSwapFixPutBE(cd+32,4096);cd[36]=32;cd[37]=2;cd[39]=12;AbyssSwapFixSign(s);
    }
    NSString *expected=AbyssSwapFixDigest(data);uint64_t root=0x4F6DFBFDC41CF10DULL;
    memcpy(b+16384+128,&root,8);AbyssSwapFixSign(b+16384);
    char path[]="/tmp/AbyssSwapFix-deployment-XXXXXX";int fd=mkstemp(path);AbyssSwapFixDeployCheck(fd>=0);
    AbyssSwapFixDeployCheck(write(fd,b,data.length)==(ssize_t)data.length);
    AbyssSwapFixDeployCheck(AbyssSwapFixOfficialDeployment(fd,data.length,expected.UTF8String,root));
    AbyssSwapFixDeployCheck(!AbyssSwapFixOfficialDeployment(fd,data.length,expected.UTF8String,root+1));
    // 重新签署额外代码变更仍不得通过：还原后的全文件摘要必须精确相同。
    b[16384+2048]^=1;AbyssSwapFixSign(b+16384);AbyssSwapFixDeployCheck(pwrite(fd,b,data.length,0)==(ssize_t)data.length);
    AbyssSwapFixDeployCheck(!AbyssSwapFixOfficialDeployment(fd,data.length,expected.UTF8String,root));
    b[16384+2048]^=1;AbyssSwapFixSign(b+16384);b[16384+4096+64]^=1;
    AbyssSwapFixDeployCheck(pwrite(fd,b,data.length,0)==(ssize_t)data.length);
    AbyssSwapFixDeployCheck(!AbyssSwapFixOfficialDeployment(fd,data.length,expected.UTF8String,root));
    close(fd);unlink(path);puts("strict deployment: exact normalization, root mismatch, re-signed code mutation, page-table mutation passed");
}}
