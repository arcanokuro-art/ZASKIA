"""Inventory the resolved Rust graph and preserve upstream license notices.
Includes build dependencies; this is not a legal certification of the product.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

root=Path(__file__).resolve().parents[2]
parser=argparse.ArgumentParser()
parser.add_argument('--manifest',default='native/search/Cargo.toml')
parser.add_argument('--output',default='build/audit/rust-licenses')
parser.add_argument('--target')
args=parser.parse_args()
out=root/args.output
out.mkdir(parents=True,exist_ok=True)
metadata_command=[os.environ.get('CARGO','cargo'),'metadata','--locked','--format-version','1','--manifest-path',str(root/args.manifest)]
if args.target:metadata_command+=['--filter-platform',args.target]
metadata=json.loads(subprocess.check_output(metadata_command,text=True))
included=None
if args.target:
    nodes={node['id']:node for node in metadata['resolve']['nodes']}
    pending=[metadata['resolve']['root']];included=set()
    while pending:
        identity=pending.pop()
        if identity in included:continue
        included.add(identity)
        pending.extend(dep['pkg'] for dep in nodes[identity]['deps'])
overrides=json.loads((root/'licenses/rust-overrides/manifest.json').read_text(encoding='utf-8'))
components=[]
for p in metadata['packages']:
    if p.get('source') is None or included is not None and p['id'] not in included:continue
    manifest=Path(p['manifest_path']).parent
    target=out/(p['name']+'-'+p['version'])
    target.mkdir(exist_ok=True)
    notices=[]
    for path in sorted(manifest.iterdir()):
        if path.is_file() and path.name.upper().startswith(('LICENSE','LICENCE','COPYING','NOTICE','UNLICENSE')):
            destination=target/path.name;shutil.copyfile(path,destination)
            notices.append({'file':str(destination.relative_to(out)),'sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
    if not notices:
        override=overrides.get(p['name']+'@'+p['version'])
        if not override:raise RuntimeError('Missing Rust license evidence for '+p['name'])
        vcs=json.loads((manifest/'.cargo_vcs_info.json').read_text(encoding='utf-8'))
        if p.get('repository')!=override['repository'] or vcs['git']['sha1']!=override['git']:
            raise RuntimeError('Rust notice provenance mismatch for '+p['name'])
        source=root/override['file'];digest=hashlib.sha256(source.read_bytes()).hexdigest()
        if digest!=override['sha256']:raise RuntimeError('Rust notice hash mismatch for '+p['name'])
        destination=target/'LICENSE-UPSTREAM';shutil.copyfile(source,destination)
        notices.append({'file':str(destination.relative_to(out)),'sha256':digest,'upstream':override['upstream'],'crateGit':override['git']})
    components.append({'name':p['name'],'version':p['version'],'source':p['source'],'declaredLicense':p.get('license'),'notices':notices})
compiler=os.environ.get('RUSTC','rustc')
sysroot=Path(subprocess.check_output([compiler,'--print','sysroot'],text=True).strip())
compiler_version=subprocess.check_output([compiler,'-vV'],text=True)
compiler_target=out/'rust-toolchain'
compiler_target.mkdir(exist_ok=True)
compiler_notices=[]
rust_docs=sysroot/'share/doc/rust'
legacy=[rust_docs/name for name in ['LICENSE-MIT','LICENSE-APACHE','COPYRIGHT']]
if all(path.is_file() for path in legacy):
    toolchain_files=legacy
else:
    required=[rust_docs/'COPYRIGHT.html',rust_docs/'COPYRIGHT-library.html',
        rust_docs/'licenses/MIT.txt',rust_docs/'licenses/Apache-2.0.txt']
    for source in required:
        if not source.is_file():raise RuntimeError('Missing Rust toolchain notice: '+str(source))
    toolchain_files=required[:2]+sorted(p for p in (rust_docs/'licenses').rglob('*') if p.is_file())
for source in toolchain_files:
    destination=compiler_target/source.relative_to(rust_docs)
    destination.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(source,destination)
    compiler_notices.append({'file':str(destination.relative_to(out)),'sha256':hashlib.sha256(source.read_bytes()).hexdigest()})
(out/'inventory.json').write_text(json.dumps({'components':components,'target':args.target,'scope':'Resolved target/build closure' if args.target else 'All resolved packages','toolchain':{'compiler':compiler_version,'notices':compiler_notices}},ensure_ascii=False,indent=2)+'\n')
print('Recorded Rust license evidence:',len(components),'resolved crates')
