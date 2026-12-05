#!/usr/bin/env python3
"""仅在远端CI执行：检查实际DEB、Mach-O、签名、UI证据及本次SHA。"""
import argparse, hashlib, io, json, os, plistlib, re, shutil, struct, subprocess, tarfile, tempfile
from pathlib import Path, PurePosixPath
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
PANEL = 'Library/PreferenceBundles/AbyssSwapFixPrefs.bundle/'
DAEMON = 'usr/libexec/AbyssSwapFixDaemon'
ENTRY = 'Library/PreferenceLoader/Preferences/AbyssSwapFixPrefs.plist'
LAUNCH = 'Library/LaunchDaemons/com.abyss.swapfix.daemon.plist'

def need(ok, message):
    if not ok: raise ValueError(message)

def run(*args):
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=240)
    need(p.returncode == 0, f'{args[0]} failed: {p.stderr.decode(errors="replace")}')
    return p.stdout

def digest(p): return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p, data): Path(p).write_text(json.dumps(data, ensure_ascii=False, indent=2)+'\n')
def fields(s):
    result={}
    for line in s.splitlines():
        if not line: continue
        need(':' in line and not line[0].isspace(), 'unsupported control field')
        k,v=line.split(':',1); need(k not in result, 'duplicate control field'); result[k]=v.strip()
    return result

def version(tag=''):
    v=fields((ROOT/'control').read_text())['Version']
    need(re.fullmatch(r'[1-9]\d*\.[0-9]\.[0-9]',v), 'invalid formal version')
    need(not tag or tag=='v'+v, 'tag/version mismatch')
    info=plistlib.loads((ROOT/'Prefs/Resources/Info.plist').read_bytes())
    need(info['CFBundleVersion']==info['CFBundleShortVersionString']==v, 'panel version mismatch')
    return v

def tar_read(data):
    out={}; attrs={}
    with tarfile.open(fileobj=io.BytesIO(data),mode='r:') as t:
        for x in t:
            p=PurePosixPath(x.name)
            need(not p.is_absolute() and '..' not in p.parts, 'unsafe tar path')
            if x.isdir(): continue
            need(x.isfile(), 'links/devices forbidden: '+str(p))
            n=p.as_posix(); need(n not in out,'duplicate path'); out[n]=t.extractfile(x).read(); attrs[n]=x
    return out,attrs

def macho(data, types):
    # 检查实际fat table及每个slice；不能以Debian Architecture替代。
    fat={b'\xca\xfe\xba\xbe':('>','IIIII'),b'\xbe\xba\xfe\xca':('<','IIIII'),b'\xca\xfe\xba\xbf':('>','IIQQII'),b'\xbf\xba\xfe\xca':('<','IIQQII')}
    slices=[]
    if data[:4] in fat:
        e,f=fat[data[:4]]; count=struct.unpack_from(e+'I',data,4)[0]
        need(1<=count<=8,'invalid fat count')
        for i in range(count):
            rec=struct.unpack_from(e+f,data,8+i*struct.calcsize(e+f)); slices.append((rec[2],rec[3]))
    else: slices=[(0,len(data))]
    result=[]
    for off,size in slices:
        need(size>=32 and off+size<=len(data),'truncated Mach-O')
        need(data[off:off+4]==b'\xcf\xfa\xed\xfe','expected ARM64 Mach-O')
        cpu,sub,typ=struct.unpack_from('<III',data,off+4)
        need(cpu==0x100000c and typ in types,'wrong Mach-O cpu/type')
        result.append(sub & 0xffffff)
    need(sorted(result)==[0,2], 'expected actual arm64 + arm64e slices')
    return result

def inspect(deb):
    original=fields((ROOT/'control').read_text()); actual=fields(run('dpkg-deb','--field',str(deb)).decode())
    for k in ('Package','Version','Architecture','Author','Maintainer','Depends'):
        need(actual.get(k)==original[k], 'control mismatch: '+k)
    need(actual['Architecture']=='iphoneos-arm64e','only RootHide allowed')
    files,attrs=tar_read(run('dpkg-deb','--fsys-tarfile',str(deb)))
    controls,_=tar_read(run('dpkg-deb','--ctrl-tarfile',str(deb)))
    need(not any(k in controls for k in ('preinst','postinst','prerm','postrm')), 'install scripts forbidden: no auto probe/restart')
    allowed={DAEMON, ENTRY, LAUNCH, PANEL+'Info.plist', PANEL+'AbyssSwapFixPrefs', PANEL+'icon.png', PANEL+'icon@2x.png', PANEL+'icon@3x.png'}
    need(set(files)==allowed,'unexpected/missing payload paths: '+str(set(files)^allowed))
    for name,x in attrs.items():
        need(x.uid==0 and x.gid==0,'payload not root-owned: '+name)
        need(not x.mode & 0o022,'writable package payload: '+name)
    need(attrs[DAEMON].mode & 0o111, 'daemon is not executable')
    info=plistlib.loads(files[PANEL+'Info.plist']); expected=plistlib.loads((ROOT/'Prefs/Resources/Info.plist').read_bytes())
    for k,v in expected.items(): need(info.get(k)==v, 'Info mismatch: '+k)
    entry=plistlib.loads(files[ENTRY]); need(entry==plistlib.loads((ROOT/'layout'/ENTRY).read_bytes()),'entry mismatch')
    e=entry['entry']; need(e['detail']==info['NSPrincipalClass']=='AbyssSwapFixPrefsController' and e['bundle']=='AbyssSwapFixPrefs' and e['icon']=='icon.png' and e['isController'] is True,'entry linkage mismatch')
    launch=plistlib.loads(files[LAUNCH]); need(launch==plistlib.loads((ROOT/'layout'/LAUNCH).read_bytes()),'launchd mismatch')
    need(launch['ProgramArguments']==['/'+DAEMON] and launch['UserName']=='root' and launch['GroupName']=='wheel' and launch['KeepAlive'] is False and launch['RunAtLoad'] is True,'launchd must remain passive root service')
    for name,size in [('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)]:
        data=files[PANEL+name]; need(data==(ROOT/'Prefs/Resources'/name).read_bytes(),'icon differs')
        need(data[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',data[16:24])==(size,size),'icon size mismatch')
    binaries={}; forbidden=re.compile(rb'kwrite(?!buf(?:\x00|$|\s))|kcall|memorystatus_control|MSHook|fishhook',re.I)
    with tempfile.TemporaryDirectory() as tmp:
        for name,types in [(DAEMON,(2,)),(PANEL+'AbyssSwapFixPrefs',(6,8))]:
            data=files[name]; slices=macho(data,types); need(not forbidden.search(data),'forbidden write/hook symbol/string in '+name)
            need(b'PolicyTestWriter' not in data, 'test primitive injection leaked into production')
            if name==DAEMON: need(data.count(b'kwritebuf\0')==2, 'expected only the fixed writer name in each daemon slice')
            else: need(b'kwrite' not in data.lower(), 'preference panel must never have kernel write primitives')
            path=Path(tmp)/Path(name).name; path.write_bytes(data)
            symbols=run('xcrun','nm','-a',str(path)).decode(errors='replace')
            need(not forbidden.search(symbols.encode()),'forbidden symbol table entry')
            loads=run('xcrun','otool','-L',str(path)).decode()
            need('libroothide' in loads,'missing RootHide dynamic linkage')
            need('MobileSubstrate' not in loads and 'libsubstrate' not in loads,'injection linkage forbidden')
            entitlements={}
            for arch in ('arm64','arm64e'):
                thin=Path(tmp)/(Path(name).name+'-'+arch)
                run('xcrun','lipo',str(path),'-thin',arch,'-output',str(thin))
                signature=run('ldid','-e',str(thin))
                if name==DAEMON:
                    ent=plistlib.loads(signature); wanted=plistlib.loads((ROOT/'entitlements.plist').read_bytes())
                    need(all(ent.get(k)==v for k,v in wanted.items()),'daemon entitlements missing: '+arch)
                    entitlements[arch]=ent
            binaries[name]={'arm64_subtypes':slices,'sha256':hashlib.sha256(data).hexdigest(),'load_commands':loads,'symbols':symbols,'entitlements_by_arch':entitlements}
    return {'schema':1,'passed':True,'package':actual,'paths':sorted(files),'binaries':binaries,'launchd':launch,'no_injection':True,'kernel_write_scope':'kwritebuf only, fixed 4-byte App-swap policy transaction; no arbitrary IPC address/value','installation_tested':False}

def checksums(folder):
    files=sorted(p for p in folder.iterdir() if p.is_file() and p.name!='SHA256SUMS')
    (folder/'SHA256SUMS').write_text(''.join(f'{digest(p)}  {p.name}\n' for p in files))

def verify(output):
    output=Path(output); need(not output.exists(),'artifact folder already exists')
    debs=list((ROOT/'packages/roothide').glob('*.deb')); need(len(debs)==1,'expected exactly one freshly built deb')
    report=inspect(debs[0]); v=version(); meta=json.loads((ROOT/'tweak.json').read_text())
    commit=run('git','-C',str(ROOT),'rev-parse','HEAD').decode().strip()
    need(commit==os.environ['GITHUB_SHA'],'checkout differs from this run')
    theos=Path(os.environ['THEOS']); sdk=Path(os.environ['SDK_SOURCE'])
    for path,key in [(theos,'theos_revision'),(sdk,'sdk_revision')]:
        need(run('git','-C',str(path),'rev-parse','HEAD').decode().strip()==meta['toolchain'][key], 'toolchain revision mismatch')
    settings='iPhoneOS16.5.sdk/SDKSettings.plist'
    need(digest(theos/'sdks'/settings)==digest(sdk/settings),'SDK differs from fixed source')
    submodules=run('git','-C',str(theos),'submodule','status','--recursive').decode()
    need(all(not line or line[0]==' ' for line in submodules.splitlines()),'dirty/uninitialized toolchain submodules')
    ui=ROOT/'artifacts/ui'; results=json.loads((ui/'results.json').read_text())
    need(results['passed'] is True and results['source_commit']==commit,'UI not passed for current commit')
    need(set(results['scenarios'])=={'small','landscape','large-type'},'missing UI scenarios')
    for name in results['scenarios']:
        detail=json.loads((ui/(name+'.json')).read_text())
        need(detail['passed'] is True and detail['assertions']>0,'UI assertions missing')
        need((ui/(name+'.png')).stat().st_size>1000,'UI screenshot missing')
    output.mkdir(parents=True)
    shutil.copyfile(debs[0],output/f'com.abyss.swapfix_{v}_iphoneos-arm64e-roothide.deb')
    source=output/f'AbyssSwapFix-{v}-source.zip'
    source.write_bytes(run('git','-C',str(ROOT),'archive','--format=zip','--prefix=AbyssSwapFix/','HEAD'))
    ui_zip=output/f'AbyssSwapFix-{v}-UIKit.zip'
    import zipfile
    with zipfile.ZipFile(ui_zip,'w',zipfile.ZIP_DEFLATED) as z:
        for f in sorted(ui.iterdir()):
            if f.is_file(): z.write(f,f.name)
    provenance={'schema':1,'source_commit':commit,'version':v,'scheme':'roothide','toolchain':meta['toolchain'],'theos_submodules':submodules,'sdk_settings_sha256':digest(sdk/settings),'sdk_tree':run('git','-C',str(sdk),'rev-parse','HEAD:iPhoneOS16.5.sdk').decode().strip(),'xcode':run('xcodebuild','-version').decode(),'clang':run('xcrun','clang','--version').decode(),'brew':run('brew','list','--versions','ldid','dpkg','xz').decode(),'runner_image':os.environ.get('ImageVersion'),'run_id':os.environ['GITHUB_RUN_ID'],'repository':os.environ['GITHUB_REPOSITORY'],'recorded_at':datetime.now(timezone.utc).isoformat(),'ui':results}
    report.update({'source_commit':commit,'ui_passed':True,'source_archive_sha256':digest(source)})
    save(output/'verification.json',report); save(output/'provenance.json',provenance); checksums(output)

def stage(incoming,output,commit):
    src=Path(incoming)/'packages-roothide'; out=Path(output)
    need(src.is_dir() and not out.exists(),'invalid release folders')
    entries={}
    for line in (src/'SHA256SUMS').read_text().splitlines():
        sha,name=line.split('  ',1)
        need(PurePosixPath(name).name==name and name not in entries,'unsafe/duplicate checksum entry')
        need(digest(src/name)==sha,'artifact checksum mismatch'); entries[name]=sha
    need(set(entries)=={p.name for p in src.iterdir() if p.is_file() and p.name!='SHA256SUMS'},'checksum inventory mismatch')
    v=version(); provenance=json.loads((src/'provenance.json').read_text()); report=json.loads((src/'verification.json').read_text())
    need(provenance['source_commit']==report['source_commit']==commit,'release source SHA mismatch')
    need(provenance['version']==v and report['package']['Version']==v and report['package']['Architecture']=='iphoneos-arm64e','release identity mismatch')
    need(report['passed'] is True and report['ui_passed'] is True and provenance['ui']['passed'] is True,'release verification not passed')
    need(provenance['toolchain']==json.loads((ROOT/'tweak.json').read_text())['toolchain'],'release toolchain mismatch')
    required={f'com.abyss.swapfix_{v}_iphoneos-arm64e-roothide.deb',f'AbyssSwapFix-{v}-source.zip',f'AbyssSwapFix-{v}-UIKit.zip','verification.json','provenance.json'}
    need(set(entries)==required,'release inventory is not exact')
    shutil.copytree(src,out)

def main():
    p=argparse.ArgumentParser(); sub=p.add_subparsers(dest='action',required=True)
    q=sub.add_parser('version');q.add_argument('--tag',default='')
    q=sub.add_parser('inspect');q.add_argument('--package',required=True)
    q=sub.add_parser('verify');q.add_argument('--output',required=True)
    q=sub.add_parser('stage');q.add_argument('--incoming',required=True);q.add_argument('--output',required=True);q.add_argument('--commit',required=True)
    a=p.parse_args()
    if a.action=='version': print(version(a.tag))
    elif a.action=='inspect': print(json.dumps(inspect(Path(a.package)),ensure_ascii=False,indent=2))
    elif a.action=='verify': verify(a.output)
    else: stage(a.incoming,a.output,a.commit)
if __name__=='__main__': main()
