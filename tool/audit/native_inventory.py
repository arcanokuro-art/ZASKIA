"""Exact artifact hashes and native metadata; scope is explicit, never a license guess."""
import argparse,hashlib,json,pathlib,subprocess,zipfile
p=argparse.ArgumentParser();p.add_argument('--linux-root');p.add_argument('--apk');p.add_argument('--out',required=True);args=p.parse_args()
report={'schema':1,'components':[],'scope':[],'exclusions':['Model weights','Optional user-installed Ollama/ComfyUI environments','Hardware certification']}
if args.linux_root:
    root=pathlib.Path(args.linux_root)
    report['scope'].append('Installed application native files and Debian build/install environment; not a claim that all system packages are bundled')
    for f in sorted(root.rglob('*')):
        if f.is_file() and not f.is_symlink() and f.read_bytes()[:4]==b'\x7fELF':
            report['components'].append({'file':str(f.relative_to(root)),'bytes':f.stat().st_size,'sha256':hashlib.sha256(f.read_bytes()).hexdigest()})
    report['llama.cpp']={'revision':'b1b770d90d94cad9e9ea5b993bdbc383a522fb28','license':'MIT','notices':'/usr/share/doc/zaskia/third-party-licenses'}
    rows=subprocess.check_output(['dpkg-query','-W','-f=${Package}\t${Version}\n'],text=True).splitlines()
    report['debianEnvironment']=[{'name':row.split('\t')[0],'version':row.split('\t')[1]} for row in rows if '\t' in row]
if args.apk:
    report['scope'].append('APK shared libraries and packaged META-INF license/notice entries; Gradle resolution graph collected separately')
    with zipfile.ZipFile(args.apk) as z:
        for name in z.namelist():
            if name.startswith('lib/') and name.endswith('.so') or name.startswith('META-INF/') and any(k in name.upper() for k in ['LICENSE','NOTICE']):
                data=z.read(name);report['components'].append({'file':name,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()})
    report['apkSha256']=hashlib.sha256(pathlib.Path(args.apk).read_bytes()).hexdigest()
target=pathlib.Path(args.out);target.parent.mkdir(parents=True,exist_ok=True);target.write_text(json.dumps(report,indent=2)+'\n')
print(f'{len(report["components"])} exact artifact records')
