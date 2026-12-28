"""Real file/cache reads plus the platform PDF handoff through production ABI."""
from pathlib import Path
import tempfile
import unittest
from rust_core_client import Core

class DocumentFileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-document-files-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def read(self,path,**values):return self.core.call('documentFiles.read',path=str(path),system='linux',**values)
    def test_text_read_cache_refresh_and_selected_name(self):
        file=self.root/'text';file.write_text('capital de Francia Paris',encoding='utf8')
        sources=self.read(file,name='manual.txt');self.assertEqual(sources[0]['name'],'manual.txt')
        self.assertEqual(self.core.call('documentFiles.inspect',path=str(file),name='manual.txt')['cached'],sources)
        replacement=self.root/'replacement';replacement.write_text('capital de Italia Roma',encoding='utf8');replacement.replace(file)
        self.assertIsNone(self.core.call('documentFiles.inspect',path=str(file),name='manual.txt')['cached'])
        self.assertIn('Roma',self.read(file,name='manual.txt')[0]['text'])
    def test_limits_extensions_empty_and_special_files_are_rejected(self):
        file=self.root/'file.txt';file.write_bytes(b'')
        with self.assertRaisesRegex(RuntimeError,'document_empty'):self.read(file)
        file.write_bytes(b'a'*1_000_001)
        with self.assertRaisesRegex(RuntimeError,'document_text_limit'):self.read(file)
        with file.open('wb') as stream:stream.truncate(10*1024*1024+1)
        with self.assertRaisesRegex(RuntimeError,'document_file_limit'):self.read(file)
        file=self.root/'file.exe';file.write_bytes(b'hello')
        with self.assertRaisesRegex(RuntimeError,'document_extension'):self.read(file)
    def test_pdf_platform_handoff_checks_same_file_and_page_locations(self):
        file=self.root/'file.pdf';file.write_bytes(b'%PDF synthetic platform input')
        inspected=self.core.call('documentFiles.inspect',path=str(file));self.assertTrue(inspected['pdf'])
        result=self.core.call('documentFiles.complete',path=str(file),stamp=inspected['stamp'],pages=['primera pagina','capital Francia Paris'])
        self.assertEqual(result[1]['location'],'Página 2')
        file.write_bytes(b'changed')
        with self.assertRaisesRegex(RuntimeError,'document_changed'):
            self.core.call('documentFiles.complete',path=str(file),stamp=inspected['stamp'],pages=['must not be cached'])
    def test_cache_holds_only_three_files_and_citations_do_not_invent_sources(self):
        files=[]
        for i in range(4):
            file=self.root/f'file{i}.txt';file.write_text(f'documento {i}',encoding='utf8');files.append(file);self.read(file)
        self.assertIsNone(self.core.call('documentFiles.inspect',path=str(files[0]))['cached'])
        sources=[dict(id=1,name='manual',location='Línea 1',text='Paris'),dict(id=2,name='otro',location='Página 2',text='Roma')]
        self.assertEqual(self.core.call('documents.context',sources=sources),'[1] manual · Línea 1\nParis\n\n[2] otro · Página 2\nRoma')
        cited=self.core.call('documents.cited',sources=sources,answer='Paris [1]. False [88] [9999999999999999999999999999] [not a citation].')
        self.assertEqual(cited,[sources[0]])

if __name__=='__main__':unittest.main()
