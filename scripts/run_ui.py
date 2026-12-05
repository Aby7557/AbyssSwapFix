#!/usr/bin/env python3
"""macOS远端执行：将真实生产面板编入原生UIKit App；不是HTML/静态截图。"""
import json, os, platform, plistlib, shutil, subprocess, time, uuid
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
BUILD=ROOT/'ui-build'; OUTPUT=ROOT/'artifacts/ui'
BUILD.mkdir(exist_ok=True); OUTPUT.mkdir(parents=True,exist_ok=True)
LOG=BUILD/'simulator.log'

def run(*args, env=None, timeout=180):
    with LOG.open('ab') as log:
        log.write(('COMMAND '+repr(args)+'\n').encode())
        p=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=timeout,env=env)
        log.write(p.stdout); log.write(p.stderr)
    if p.returncode: raise RuntimeError(f'{args[0]} exit={p.returncode}: '+p.stderr.decode(errors='replace'))
    return p.stdout.decode().strip()

bundle_version=plistlib.loads((ROOT/'Prefs/Resources/Info.plist').read_bytes())['CFBundleShortVersionString']
commit=run('git','-C',str(ROOT),'rev-parse','HEAD')
if commit!=os.environ['GITHUB_SHA']: raise RuntimeError('UI source SHA mismatch')
sdk=run('xcrun','--sdk','iphonesimulator','--show-sdk-path')
arch='arm64' if platform.machine()=='arm64' else 'x86_64'
app=BUILD/'AbyssSwapFixUI.app'; app.mkdir(exist_ok=True)
run('xcrun','--sdk','iphonesimulator','clang','-target',arch+'-apple-ios16.0-simulator','-isysroot',sdk,'-fobjc-arc','-g','-O0','-DABYSS_SWAPFIX_UI_TEST=1','-I'+str(ROOT/'Shared'),'-framework','UIKit','-framework','Foundation','-framework','CoreFoundation','-framework','CoreGraphics',str(ROOT/'Prefs/AbyssSwapFixPrefs.m'),str(ROOT/'scripts/ui/AbyssSwapFixHarness.m'),'-o',str(app/'AbyssSwapFixUI'))
listing=json.loads(run('xcrun','simctl','list','--json'))
sdk_version=tuple(int(x) for x in run('xcrun','--sdk','iphonesimulator','--show-sdk-version').split('.'))
runtimes=[r for r in listing['runtimes'] if r.get('isAvailable') and 'iOS' in r['name'] and tuple(int(x) for x in r['version'].split('.'))[:2]==sdk_version[:2]]
runtimes.sort(key=lambda r:tuple(int(x) for x in r['version'].split('.')),reverse=True)
if not runtimes: raise RuntimeError('No available iOS runtime')
types=[d for d in listing['devicetypes'] if d['name']=='iPhone SE (3rd generation)']
if not types: raise RuntimeError('Required 375x667 iPhone SE (3rd generation) unavailable')
identifier='com.abyss.swapfix.uiacceptance'
scenarios=['small','landscape','large-type']; errors=[]; records={}
for scenario in scenarios:
    device=None
    try:
        orientation='UIInterfaceOrientationLandscapeLeft' if scenario=='landscape' else 'UIInterfaceOrientationPortrait'
        info={'CFBundleExecutable':'AbyssSwapFixUI','CFBundleIdentifier':identifier,'CFBundleName':'SwapFix UI 验收','CFBundlePackageType':'APPL','CFBundleVersion':bundle_version,'CFBundleShortVersionString':bundle_version,'MinimumOSVersion':'16.0','LSRequiresIPhoneOS':True,'UIDeviceFamily':[1],'UILaunchScreen':{},'UIRequiresFullScreen':True,'UIInterfaceOrientation':orientation,'UISupportedInterfaceOrientations':[orientation]}
        (app/'Info.plist').write_bytes(plistlib.dumps(info))
        run('codesign','--force','--sign','-',str(app))
        device=run('xcrun','simctl','create','AbyssSwapFix-'+scenario+'-'+uuid.uuid4().hex[:8],types[0]['identifier'],runtimes[0]['identifier'])
        run('xcrun','simctl','boot',device)
        run('xcrun','simctl','bootstatus',device,'-b',timeout=240)
        run('xcrun','simctl','status_bar',device,'override','--time','9:41','--batteryState','charged','--batteryLevel','100')
        run('xcrun','simctl','install',device,str(app))
        env=os.environ.copy(); env['SIMCTL_CHILD_ABYSS_SCENARIO']=scenario
        run('xcrun','simctl','launch','--terminate-running-process',device,identifier,env=env)
        container=Path(run('xcrun','simctl','get_app_container',device,identifier,'data'))
        report=container/'Documents'/(scenario+'.json')
        deadline=time.monotonic()+90
        while time.monotonic()<deadline and not report.exists(): time.sleep(0.25)
        # 无结果/崩溃/超时均失败，不把启动命令成功当作UI通过。
        for f in (container/'Documents').glob(scenario+'*'):
            if f.is_file(): shutil.copyfile(f,OUTPUT/f.name)
        run('xcrun','simctl','io',device,'screenshot',str(OUTPUT/(scenario+'.png')))
        if not report.exists(): raise RuntimeError('harness crashed/timed out without report')
        detail=json.loads(report.read_text()); records[scenario]=detail
        if detail.get('passed') is not True or detail.get('assertions',0)<1: raise RuntimeError('UIKit assertion failures: '+repr(detail.get('failures')))
    except Exception as error:
        errors.append(scenario+': '+str(error))
    finally:
        if device:
            try: run('xcrun','simctl','shutdown',device)
            except Exception: pass
            try: run('xcrun','simctl','delete',device)
            except Exception: pass
result={'schema':1,'passed':not errors and len(records)==3,'source_commit':commit,'scenarios':scenarios,'runtime':runtimes[0],'device_type':types[0],'xcode':run('xcodebuild','-version'),'command':'python3 scripts/run_ui.py','errors':errors,'scope':'真实UIKit页面、导航、表格、状态注入和确认弹窗；不验证PreferenceLoader进程或真机权限','records':records}
(OUTPUT/'results.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
if errors: raise SystemExit('\n'.join(errors))
print('UIKit acceptance passed for '+commit)
