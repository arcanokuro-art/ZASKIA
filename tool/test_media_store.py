"""Gallery persistence through the production ABI, without generating media."""
from pathlib import Path
import os
import tempfile
import unittest
from rust_core_client import Core
class MediaStoreTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-gallery-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def create(self):return Path(self.core.call('mediaStore.create',path=str(self.root),kind='image',prompt='fixture metadata'))
    def test_create_reload_and_atomic_record_preserves_neighbor(self):
        job=self.create();record=self.core.call('mediaStore.read',path=str(job));self.assertEqual(record['kind'],'image')
        neighbor=job/'job.json.tmp';neighbor.write_bytes(b'keep')
        record.update(status='Guardado',files=['result.png'])
        self.core.call('mediaStore.record',path=str(job),data=record)
        rows=self.core.call('mediaStore.list',path=str(self.root));self.assertEqual(rows[0]['files'],['result.png']);self.assertEqual(neighbor.read_bytes(),b'keep')
        self.assertFalse(list(job.glob('.zaskia-record-*')))
    def test_invalid_record_preserves_previous_and_corrupt_entries_are_skipped(self):
        job=self.create();before=(job/'job.json').read_bytes()
        with self.assertRaisesRegex(RuntimeError,'media_record'):self.core.call('mediaStore.record',path=str(job),data={'kind':'image'})
        self.assertEqual((job/'job.json').read_bytes(),before)
        bad=self.root/'broken';bad.mkdir();(bad/'job.json').write_text('{broken')
        self.assertEqual(len(self.core.call('mediaStore.list',path=str(self.root))),1)
    @unittest.skipIf(os.name=='nt','POSIX links')
    def test_linked_job_is_not_read_or_listed(self):
        outside=self.root/'outside';outside.mkdir();gallery=self.root/'gallery';gallery.mkdir()
        job=self.core.call('mediaStore.create',path=str(outside),kind='image',prompt='outside')
        link=gallery/'linked';link.symlink_to(job,target_is_directory=True)
        self.assertEqual(self.core.call('mediaStore.list',path=str(gallery)),[])
        with self.assertRaisesRegex(RuntimeError,'media_directory'):self.core.call('mediaStore.read',path=str(link))
if __name__=='__main__':unittest.main()
