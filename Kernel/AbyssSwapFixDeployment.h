// 官方部署仅允许首个 __TEXT section 的名称终止符后 8 字节根身份及对应页0摘要改变。
// 逐页验证部署签名，再还原这两个精确字段并验证完整官方文件 SHA；不忽略头或签名。
static uint32_t AbyssSwapFixBE32(const uint8_t *p) { return ((uint32_t)p[0]<<24)|((uint32_t)p[1]<<16)|((uint32_t)p[2]<<8)|p[3]; }
static uint32_t AbyssSwapFixLE32(const uint8_t *p) { uint32_t v; memcpy(&v,p,4); return v; }
static BOOL AbyssSwapFixOfficialDeployment(int fd, size_t length, const char *expected, uint64_t rootID) {
    if (!rootID || length < 48 || length > 32*1024*1024) return NO;
    NSMutableData *data=[NSMutableData dataWithLength:length]; uint8_t *b=data.mutableBytes;
    size_t got=0;
    while(got<length) { ssize_t n=pread(fd,b+got,length-got,(off_t)got); if(n<0 && errno==EINTR)continue; if(n<=0)return NO; got+=(size_t)n; }
    if(AbyssSwapFixBE32(b)!=0xcafebabe || AbyssSwapFixBE32(b+4)!=2)return NO;
    size_t previousEnd=48; BOOL changed=NO;
    for(size_t a=0;a<2;a++) {
        const uint8_t *arch=b+8+a*20; uint32_t cpu=AbyssSwapFixBE32(arch),sub=AbyssSwapFixBE32(arch+4);
        size_t start=AbyssSwapFixBE32(arch+8),size=AbyssSwapFixBE32(arch+12);
        if(cpu!=0x100000c || (a==0?sub!=0:sub!=0x80000002) || start<previousEnd || start>length || size>length-start || size<32)return NO;
        previousEnd=start+size; uint8_t *s=b+start;
        if(AbyssSwapFixLE32(s)!=0xfeedfacf || AbyssSwapFixLE32(s+4)!=cpu || AbyssSwapFixLE32(s+8)!=sub)return NO;
        uint32_t nc=AbyssSwapFixLE32(s+16),cs=AbyssSwapFixLE32(s+20); if(!nc || nc>512 || cs>size-32)return NO;
        size_t q=32,padding=0,sig=0,sigsize=0;
        for(uint32_t c=0;c<nc;c++) {
            if(q>32+cs || 32+cs-q<8)return NO;
            uint32_t cmd=AbyssSwapFixLE32(s+q),n=AbyssSwapFixLE32(s+q+4);
            if(n<8 || n>32+cs-q)return NO;
            if(cmd==LC_SEGMENT_64) {
                if(n<72)return NO; uint32_t ns=AbyssSwapFixLE32(s+q+64);
                if(ns>(n-72)/80)return NO;
                if(!memcmp(s+q+8,"__TEXT\0",7) && ns) {
                    if(padding || n<152 || memcmp(s+q+72+16,"__TEXT\0",7) || s[q+72+23]!=0)return NO;
                    padding=q+72+24;
                }
            }
            if(cmd==LC_CODE_SIGNATURE) { if(sig || n!=16)return NO; sig=AbyssSwapFixLE32(s+q+8);sigsize=AbyssSwapFixLE32(s+q+12); }
            q+=n;
        }
        if(q!=32+cs || !padding || padding+8>4096 || sig<32+cs || sig>size || sigsize>size-sig || sigsize<20)return NO;
        uint64_t identity=0;memcpy(&identity,s+padding,8);
        if(a==0 ? identity!=0 : identity!=rootID)return NO;
        uint8_t *super=s+sig;
        if(AbyssSwapFixBE32(super)!=0xfade0cc0 || AbyssSwapFixBE32(super+4)>sigsize || AbyssSwapFixBE32(super+12)!=0)return NO;
        uint32_t count=AbyssSwapFixBE32(super+8); if(!count || count>16 || 12+count*8>sigsize)return NO;
        for(uint32_t i=0;i<count;i++) { size_t bo=AbyssSwapFixBE32(super+16+i*8); if(bo<12+count*8 || bo>sigsize || sigsize-bo<8)return NO; size_t bl=AbyssSwapFixBE32(super+bo+4); if(bl<8 || bl>sigsize-bo)return NO; if(i && AbyssSwapFixBE32(super+bo)==0xfade0c02)return NO; }
        size_t co=AbyssSwapFixBE32(super+16); if(co<20 || co>sigsize || sigsize-co<44)return NO;
        uint8_t *cd=super+co; size_t clen=AbyssSwapFixBE32(cd+4),ho=AbyssSwapFixBE32(cd+16),slots=AbyssSwapFixBE32(cd+28),limit=AbyssSwapFixBE32(cd+32);
        if(AbyssSwapFixBE32(cd)!=0xfade0c02 || clen<44 || clen>sigsize-co || cd[36]!=32 || cd[37]!=2 || cd[39]!=12 || limit!=sig || slots!=(limit+4095)/4096 || ho>clen || slots>(clen-ho)/32)return NO;
        for(size_t i=0;i<slots;i++) { uint8_t digest[32]; size_t off=i*4096; CC_SHA256(s+off,(CC_LONG)MIN((size_t)4096,limit-off),digest); if(memcmp(digest,cd+ho+i*32,32))return NO; }
        if(a==1) { memset(s+padding,0,8);uint8_t digest[32];CC_SHA256(s,(CC_LONG)MIN((size_t)4096,limit),digest);memcpy(cd+ho,digest,32);changed=YES; }
    }
    uint8_t digest[32];CC_SHA256(b,(CC_LONG)length,digest);char hex[65]; const char *digits="0123456789abcdef";
    for(size_t i=0;i<32;i++){hex[i*2]=digits[digest[i]>>4];hex[i*2+1]=digits[digest[i]&15];}hex[64]=0;
    return changed && !strcmp(hex,expected);
}
