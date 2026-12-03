"""Inventory exact resolved Dart packages; does not infer unverified license IDs."""
import hashlib,json,pathlib,re,urllib.parse
root=pathlib.Path(__file__).resolve().parents[2]
config=root/'.dart_tool/package_config.json'
deps=json.loads((root/'build/audit/dependencies.json').read_text())
versions={p['name']:p for p in deps['packages']}
components=[]
out=root/'build/audit';out.mkdir(parents=True,exist_ok=True)
license_dir=out/'licenses';license_dir.mkdir(exist_ok=True)
for p in json.loads(config.read_text())['packages']:
    if p['name']=='zaskia':continue
    uri=urllib.parse.urljoin(config.as_uri(),p['rootUri'])
    folder=pathlib.Path(urllib.parse.unquote(urllib.parse.urlparse(uri).path))
    found=[f for f in folder.iterdir() if f.is_file() and (f.name.upper().startswith('LICENSE') or f.name.upper().startswith('NOTICE'))]
    evidence=[]
    for f in found:
        content=f.read_bytes();dest=license_dir/(p['name']+'-'+f.name);dest.write_bytes(content)
        evidence.append({'file':dest.name,'sha256':hashlib.sha256(content).hexdigest()})
    v=versions.get(p['name'],{})
    components.append({'type':'library','bom-ref':p['name'],'name':p['name'],'version':v.get('version','sdk'),
      'properties':[{'name':'zaskia:source','value':v.get('source','sdk')},{'name':'zaskia:license-evidence','value':json.dumps(evidence)},
      {'name':'zaskia:license-review','value':'evidence-collected' if evidence else 'REVIEW_REQUIRED'}]})
sbom={'bomFormat':'CycloneDX','specVersion':'1.5','version':1,'metadata':{'component':{'type':'application','name':'ZASKIA','bom-ref':'zaskia','version':re.search(r'^version: ([^+\n]+)',(root/'pubspec.yaml').read_text(),re.M).group(1)}},'components':components,
 'dependencies':[{'ref':p['name'],'dependsOn':p.get('dependencies',[])} for p in deps['packages']]}
(out/'sbom.cdx.json').write_text(json.dumps(sbom,indent=2)+'\n')
print(f'{len(components)} resolved package records; license evidence copied without guessing SPDX IDs')
