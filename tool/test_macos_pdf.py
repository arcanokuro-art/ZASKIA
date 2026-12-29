"""Exercise the exact PDFKit helper injected into the production app, with a real PDF."""
import json, subprocess, tempfile
from pathlib import Path
with tempfile.TemporaryDirectory(prefix='zaskia-pdf-') as folder:
    root=Path(folder)
    content=b'BT /F1 14 Tf 40 700 Td (La capital de Francia es Paris.) Tj ET'
    objects=[b'<< /Type /Catalog /Pages 2 0 R >>',b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
      b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',b'<< /Length '+str(len(content)).encode()+b' >>\nstream\n'+content+b'\nendstream']
    pdf=b'%PDF-1.4\n';offsets=[]
    for i,obj in enumerate(objects):
        offsets.append(len(pdf));pdf+=str(i+1).encode()+b' 0 obj\n'+obj+b'\nendobj\n'
    xref=len(pdf);pdf+=b'xref\n0 6\n0000000000 65535 f \n'
    pdf+=b''.join(f'{n:010d} 00000 n \n'.encode() for n in offsets)
    pdf+=f'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF'.encode()
    source=root/'sample.pdf';source.write_bytes(pdf)
    main=root/'main.swift'
    main.write_text('''import Foundation
do {
  let pages = try ZaskiaPdfText.extract(path: CommandLine.arguments[1])
  let data = try JSONSerialization.data(withJSONObject: pages)
  print(String(data: data, encoding: .utf8)!)
} catch { exit(2) }
''')
    executable=root/'pdf-test'
    subprocess.run(['swiftc','native/macos/PdfText.swift',str(main),'-framework','PDFKit','-o',str(executable)],check=True)
    def extract(path):return subprocess.run([str(executable),str(path)],capture_output=True,text=True,timeout=30)
    success=extract(source);assert success.returncode==0,success.stderr
    pages=json.loads(success.stdout);assert len(pages)==1 and 'Paris' in pages[0],pages
    invalid=root/'invalid.pdf';invalid.write_text('Not a PDF')
    assert extract(invalid).returncode!=0
    huge=root/'huge.pdf'
    with huge.open('wb') as f:f.truncate(10*1024*1024+1)
    assert extract(huge).returncode!=0
    result={'decoder':'PDFKit','actualPdf':True,'pages':len(pages),'textFound':True,'invalidRejected':True,'oversizeRejected':True}
    Path('build/audit').mkdir(parents=True,exist_ok=True)
    Path('build/audit/pdfkit.json').write_text(json.dumps(result,indent=2))
    print(json.dumps(result))
