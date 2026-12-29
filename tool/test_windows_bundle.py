import struct,tempfile,unittest
from pathlib import Path
from audit.windows_bundle import inspect,pe_info,REQUIRED

def image(imports=(),machine=0x8664):
    data=bytearray(2048);data[:2]=b'MZ';struct.pack_into('<I',data,60,128);data[128:132]=b'PE\0\0'
    struct.pack_into('<HH',data,132,machine,1);struct.pack_into('<H',data,148,240)
    optional=152;struct.pack_into('<H',data,optional,0x20b);struct.pack_into('<I',data,optional+108,16)
    if imports:struct.pack_into('<II',data,optional+120,0x1000,(len(imports)+1)*20)
    struct.pack_into('<IIII',data,optional+240+8,1536,0x1000,1536,512)
    cursor=768
    for index,name in enumerate(imports):
        struct.pack_into('<I',data,512+20*index+12,0x1000+cursor-512)
        raw=name.encode()+b'\0';data[cursor:cursor+len(raw)]=raw;cursor+=len(raw)
    return bytes(data)
class WindowsBundleTests(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory();self.addCleanup(temp.cleanup);self.root=Path(temp.name)
        for name in REQUIRED:(self.root/name).write_bytes(image())
    def test_real_import_layout_and_os_dependencies(self):
        (self.root/'zaskia.exe').write_bytes(image(['KERNEL32.dll','MSVCP140.dll','VCRUNTIME140_1.dll']))
        report=inspect(self.root);self.assertEqual(report['architecture'],'x86-64')
        self.assertEqual(pe_info((self.root/'zaskia.exe').read_bytes())[1],['KERNEL32.dll','MSVCP140.dll','VCRUNTIME140_1.dll'])
    def test_missing_runtime_fails_even_when_host_might_provide_it(self):
        (self.root/'vcruntime140_1.dll').unlink()
        with self.assertRaisesRegex(ValueError,'missing app-local'):inspect(self.root)
    def test_transitive_runtime_dependency_must_be_local(self):
        (self.root/'msvcp140.dll').write_bytes(image(['MSVCP140_2.dll']))
        with self.assertRaisesRegex(ValueError,'missing Visual C'):inspect(self.root)
        (self.root/'msvcp140_2.dll').write_bytes(image());inspect(self.root)
    def test_wrong_architecture_is_rejected(self):
        (self.root/'msvcp140.dll').write_bytes(image(machine=0xaa64))
        with self.assertRaisesRegex(ValueError,'not x64'):inspect(self.root)
    def test_truncated_or_unmapped_imports_fail(self):
        with self.assertRaises(ValueError):pe_info(image()[:100])
        data=bytearray(image(['MSVCP140.dll']));struct.pack_into('<I',data,512+12,0xfffffff0)
        with self.assertRaisesRegex(ValueError,'outside file'):pe_info(data)
if __name__=='__main__':unittest.main()
