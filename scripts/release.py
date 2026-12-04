#!/usr/bin/env python3
"""发布门控：只能创建新Release，不覆盖旧Release/不同提交的标签。"""
import json, os, subprocess, urllib.request, urllib.error
from pathlib import Path
repo=os.environ['GITHUB_REPOSITORY']; sha=os.environ['GITHUB_SHA']; version=os.environ['PACKAGE_VERSION']; tag='v'+version
base='https://api.github.com/repos/'+repo

def api(path, data=None, missing=False):
    request=urllib.request.Request(base+path,data=None if data is None else json.dumps(data).encode(),headers={'Authorization':'Bearer '+os.environ['GH_TOKEN'],'Accept':'application/vnd.github+json','X-GitHub-Api-Version':'2022-11-28','Content-Type':'application/json'})
    try:
        with urllib.request.urlopen(request,timeout=60) as response: return json.load(response)
    except urllib.error.HTTPError as e:
        if missing and e.code==404:return None
        raise RuntimeError('GitHub API error '+str(e.code)) from None

if api('/releases/tags/'+tag,missing=True) is not None: raise SystemExit('拒绝覆盖已存在Release；修正正式发布必须升版')
ref=api('/git/ref/tags/'+tag,missing=True)
if ref:
    obj=ref['object']
    while obj['type']=='tag': obj=api('/git/tags/'+obj['sha'])['object']
    if obj['type']!='commit' or obj['sha']!=sha: raise SystemExit('拒绝移动旧标签到不同提交')
else:
    # refs API 创建具备冲突保护；竞争创建不会force移动标签。
    api('/git/refs',{'ref':'refs/tags/'+tag,'sha':sha})
assets=sorted(str(p) for p in Path('release-assets').iterdir() if p.is_file())
subprocess.run(['gh','release','create',tag,'--repo',repo,'--verify-tag','--target',sha,'--title','SwapFix 适配版 '+version+' · 运行验证版','--notes-file','CHANGELOG.md',*assets],check=True)
