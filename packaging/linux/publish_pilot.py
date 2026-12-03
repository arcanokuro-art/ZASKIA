"""Publish an explicitly non-commercial pilot only after same-revision CI gates.
No model weights, signing keys or arbitrary workspace files are release assets.
"""
import hashlib,io,json,os,pathlib,re,time,urllib.error,urllib.parse,urllib.request,zipfile

class NoCrossHostAuth(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,req,fp,code,msg,headers,newurl):
        redirected=super().redirect_request(req,fp,code,msg,headers,newurl)
        if redirected and urllib.parse.urlparse(newurl).netloc!=urllib.parse.urlparse(req.full_url).netloc:
            redirected.remove_header('Authorization')
        return redirected

class GitHub:
    def __init__(self,repo,token):
        self.repo=repo;self.token=token
        self.base=f'https://api.github.com/repos/{repo}'
        self.opener=urllib.request.build_opener(NoCrossHostAuth())
    def request(self,url,data=None,method=None,raw=False):
        host=urllib.parse.urlparse(url).hostname
        if host not in ['api.github.com','uploads.github.com']:raise ValueError('unexpected API host')
        headers={'Authorization':'Bearer '+self.token,'User-Agent':'ZASKIA-pilot-CI','Accept':'application/vnd.github+json','X-GitHub-Api-Version':'2022-11-28'}
        if data is not None:
            headers['Content-Type']='application/octet-stream' if isinstance(data,bytes) else 'application/json'
            if not isinstance(data,bytes):data=json.dumps(data).encode()
        with self.opener.open(urllib.request.Request(url,data=data,method=method,headers=headers),timeout=120) as r:
            body=r.read()
        return body if raw else json.loads(body) if body else None

def gates(runs,sha):
    selected={}
    for run in runs:
        if run.get('head_sha')==sha and run.get('name') in ['ZASKIA Android APK','Chat Agent audit and tests']:
            selected.setdefault(run['name'],run)
    if len(selected)!=2:return False
    for run in selected.values():
        if run['status']=='completed' and run.get('conclusion')!='success':raise RuntimeError('same-revision CI gate failed')
    return all(r['status']=='completed' and r.get('conclusion')=='success' for r in selected.values())

def apk_from_archive(data,expected):
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        matches=[i for i in archive.infolist() if i.filename==expected]
        if len(matches)!=1 or matches[0].file_size>300*1024*1024:raise ValueError('unexpected APK artifact')
        body=archive.read(matches[0])
        if not body.startswith(b'PK'):raise ValueError('invalid APK container')
        return body

def main():
    repo=os.environ['GITHUB_REPOSITORY'];sha=os.environ['GITHUB_SHA']
    if repo!='arcanokuro-art/ZASKIA' or os.environ['GITHUB_REF']!='refs/heads/codex/chat-agent-integration' or not re.fullmatch('[a-f0-9]{40}',sha):raise ValueError('unexpected release context')
    version=re.search(r'^version: (\d+\.\d+\.\d+)\+\d+$',pathlib.Path('pubspec.yaml').read_text(),re.M).group(1)
    gh=GitHub(repo,os.environ['GH_TOKEN']);deadline=time.monotonic()+900
    while True:
        runs=gh.request(gh.base+'/actions/runs?head_sha='+sha+'&per_page=50')['workflow_runs']
        if gates(runs,sha):break
        if time.monotonic()>deadline:raise TimeoutError('CI gates did not complete')
        time.sleep(10)
    android=next(r for r in runs if r['head_sha']==sha and r['name']=='ZASKIA Android APK' and r.get('conclusion')=='success')
    artifacts=gh.request(gh.base+f'/actions/runs/{android["id"]}/artifacts')['artifacts']
    artifact=next(a for a in artifacts if a['name']=='ZASKIA-APK' and not a['expired'])
    zipped=gh.request(artifact['archive_download_url'],raw=True)
    if artifact.get('digest') and artifact['digest']!='sha256:'+hashlib.sha256(zipped).hexdigest():raise ValueError('artifact checksum mismatch')
    apkname=f'ZASKIA-v{version}.apk';apk=apk_from_archive(zipped,apkname)
    deb=pathlib.Path(f'ZASKIA-{version}-linux-amd64.deb');debbytes=deb.read_bytes()
    expected=pathlib.Path(str(deb)+'.sha256').read_text().split()[0]
    if hashlib.sha256(debbytes).hexdigest()!=expected:raise ValueError('DEB checksum mismatch')
    assets={deb.name:debbytes,apkname:apk}
    checksums=''.join(hashlib.sha256(body).hexdigest()+'  '+name+'\n' for name,body in assets.items())
    assets['SHA256SUMS.txt']=checksums.encode()
    tag=f'v{version}-pilot-{sha[:8]}'
    try:release=gh.request(gh.base+'/releases/tags/'+tag)
    except urllib.error.HTTPError as error:
        if error.code!=404:raise
        release=gh.request(gh.base+'/releases',{'tag_name':tag,'target_commitish':sha,'name':f'ZASKIA {version} — piloto Chat + Agente','draft':True,'prerelease':True,
            'body':'Piloto de pruebas, no publicación comercial. Chat y Agente comparten modelo. Incluye permisos por acción, herramientas de archivos y prueba GGUF real aprobada. Linux Debian amd64 y Android ARM64. No incluye pesos. La terminal requiere aislamiento Linux efectivo; MCP local y automatizaciones en primer plano tienen alcance limitado. Revisión y pendientes: PR #1.'})
    if release.get('target_commitish')!=sha or not release.get('prerelease'):raise ValueError('release revision mismatch')
    if not release.get('draft'):
        if {a['name'] for a in release['assets']}!=set(assets):raise ValueError('published pilot asset mismatch')
        print('Verified existing pilot:',release['html_url']);return
    for name,body in assets.items():
        existing=next((a for a in release.get('assets',[]) if a['name']==name),None)
        if existing:
            if existing.get('digest')!='sha256:'+hashlib.sha256(body).hexdigest():raise ValueError('existing draft asset checksum mismatch')
            continue
        url=release['upload_url'].split('{')[0]+'?name='+urllib.parse.quote(name)
        uploaded=gh.request(url,body)
        if uploaded.get('digest')!='sha256:'+hashlib.sha256(body).hexdigest():raise ValueError('uploaded asset checksum mismatch')
    published=gh.request(gh.base+'/releases/'+str(release['id']),{'draft':False},method='PATCH')
    print('Published validated non-commercial pilot:',published['html_url'])

if __name__=='__main__':main()
