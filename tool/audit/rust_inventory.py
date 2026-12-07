"""Inventory the resolved Rust graph and preserve upstream license notices.
Includes build dependencies; this is not a legal certification of the product.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

root=Path(__file__).resolve().parents[2]
out=root/'build/audit/rust-licenses'
out.mkdir(parents=True,exist_ok=True)
metadata=json.loads(subprocess.check_output([os.environ.get('CARGO','cargo'),'metadata','--locked','--format-version','1','--manifest-path',str(root/'native/search/Cargo.toml')],text=True))
components=[]
for p in metadata['packages']:
    if p.get('source') is None:continue
    manifest=Path(p['manifest_path']).parent
    target=out/(p['name']+'-'+p['version'])
    target.mkdir(exist_ok=True)
    notices=[]
    for path in sorted(manifest.iterdir()):
        if path.is_file() and path.name.upper().startswith(('LICENSE','LICENCE','COPYING','NOTICE','UNLICENSE')):
            destination=target/path.name;shutil.copyfile(path,destination)
            notices.append({'file':str(destination.relative_to(out)),'sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
    if not notices:raise RuntimeError('Missing Rust license evidence for '+p['name'])
    components.append({'name':p['name'],'version':p['version'],'source':p['source'],'declaredLicense':p.get('license'),'notices':notices})
compiler=os.environ.get('RUSTC','rustc')
sysroot=Path(subprocess.check_output([compiler,'--print','sysroot'],text=True).strip())
compiler_version=subprocess.check_output([compiler,'-vV'],text=True)
compiler_target=out/'rust-toolchain'
compiler_target.mkdir(exist_ok=True)
compiler_notices=[]
for name in ['LICENSE-MIT','LICENSE-APACHE','COPYRIGHT']:
    source=sysroot/'share/doc/rust'/name
    if not source.is_file():raise RuntimeError('Missing Rust toolchain notice: '+name)
    destination=compiler_target/name;shutil.copyfile(source,destination)
    compiler_notices.append({'file':str(destination.relative_to(out)),'sha256':hashlib.sha256(source.read_bytes()).hexdigest()})
(out/'inventory.json').write_text(json.dumps({'components':components,'toolchain':{'compiler':compiler_version,'notices':compiler_notices}},ensure_ascii=False,indent=2)+'\n')
print('Recorded Rust license evidence:',len(components),'resolved crates')
