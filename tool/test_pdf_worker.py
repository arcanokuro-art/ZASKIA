"""Real PDF extraction through the production Rust ABI and owned decoder process."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zlib
from rust_core_client import Core

def pdf(pages, compressed=False):
    objects=[b'<< /Type /Catalog /Pages 2 0 R >>',b'']
    ids=[]
    for text in pages:
        page=len(objects)+1;ids.append(page)
        content=text if isinstance(text,bytes) else b'BT /F1 14 Tf 40 700 Td ('+text.encode('cp1252')+b') Tj ET'
        if compressed:content=zlib.compress(content)
        objects += [f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F1 {page+1} 0 R >> >> /Contents {page+2} 0 R >>'.encode(),
          b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
          b'<< /Length '+str(len(content)).encode()+(b' /Filter /FlateDecode' if compressed else b'')+b' >>\nstream\n'+content+b'\nendstream']
    objects[1]=b'<< /Type /Pages /Kids ['+b' '.join(f'{p} 0 R'.encode() for p in ids)+b'] /Count '+str(len(ids)).encode()+b' >>'
    data=b'%PDF-1.4\n';offsets=[]
    for i,obj in enumerate(objects):offsets.append(len(data));data+=f'{i+1} 0 obj\n'.encode()+obj+b'\nendobj\n'
    xref=len(data);data+=f'xref\n0 {len(objects)+1}\n0000000000 65535 f \n'.encode()
    data+=b''.join(f'{n:010d} 00000 n \n'.encode() for n in offsets)
    return data+f'trailer\n<< /Size {len(objects)+1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF'.encode()

worker=Path(sys.argv[1]).resolve()
core=Core()
with tempfile.TemporaryDirectory(prefix='zaskia-pdf-') as folder:
    root=Path(folder)
    source=root/'manual español.pdf';source.write_bytes(pdf(['Introduccion general.','La capital de Francia es Paris. España.','Otros temas.']))
    def read(path):return core.call('documents.pdf',worker=str(worker),path=str(path))
    pages=read(source)
    assert len(pages)==3 and 'Paris' in pages[1] and 'España' in pages[1],pages
    chunks=core.call('documents.chunk',name=source.name,pages=pages)
    answer=core.call('documents.retrieve',question='Francia capital',sources=chunks,budget=1000,limit=1)
    assert answer[0]['location']=='Página 2' and 'Paris' in answer[0]['text'],answer
    original=hashlib.sha256(source.read_bytes()).hexdigest()
    def reject(path):
        try:read(path)
        except RuntimeError:return
        raise AssertionError('Decoder accepted '+path.name)
    invalid=root/'invalid.pdf';invalid.write_text('invalid',encoding='utf-8');reject(invalid)
    huge=root/'huge.pdf'
    with huge.open('wb') as f:f.truncate(10*1024*1024+1)
    reject(huge)
    bomb=root/'compressed.pdf';bomb.write_bytes(pdf([b' '*(12*1024*1024)],compressed=True));reject(bomb)
    owned=subprocess.Popen([str(worker),'--owned',str(source)],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    owned.stdin.close()
    owned.wait(timeout=5)
    assert owned.returncode!=0
    assert original==hashlib.sha256(source.read_bytes()).hexdigest()
    report={'realPdf':True,'transport':'Rust ABI / owned Rust worker','pages':3,'citationPage':2,'unicodeText':True,
      'invalidRejected':True,'oversizeRejected':True,'compressedExpansionRejected':True,'closedOwnerRejected':True,
      'sourceUnchanged':True,'configuredWorkerMemoryBytes':256*1024*1024,'workerSha256':hashlib.sha256(worker.read_bytes()).hexdigest(),
      'platform':sys.platform}
    Path('build/audit').mkdir(parents=True,exist_ok=True)
    Path('build/audit/pdf-worker.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(report,ensure_ascii=True))
