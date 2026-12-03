import importlib.util,io,pathlib,unittest,urllib.request,zipfile
path=pathlib.Path(__file__).parents[1]/'packaging/linux/publish_pilot.py'
spec=importlib.util.spec_from_file_location('publish_pilot',path)
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class PilotPublishTest(unittest.TestCase):
    def test_gates_require_successful_same_revision_checks(self):
        sha='a'*40
        runs=[{'name':name,'head_sha':sha,'status':'completed','conclusion':'success'} for name in ['ZASKIA Android APK','Chat Agent audit and tests']]
        self.assertTrue(m.gates(runs,sha));self.assertFalse(m.gates(runs,'b'*40))
        runs[0]['conclusion']='failure'
        with self.assertRaises(RuntimeError):m.gates(runs,sha)
    def test_archive_selects_exact_apk_name_not_arbitrary_paths(self):
        out=io.BytesIO()
        with zipfile.ZipFile(out,'w') as z:z.writestr('../ZASKIA.apk',b'PKbad')
        with self.assertRaises(ValueError):m.apk_from_archive(out.getvalue(),'ZASKIA.apk')
    def test_cross_host_redirect_drops_authorization(self):
        req=urllib.request.Request('https://api.github.com/file',headers={'Authorization':'Bearer secret'})
        redirected=m.NoCrossHostAuth().redirect_request(req,None,302,'Found',{},'https://example.blob.core.windows.net/file')
        self.assertIsNone(redirected.get_header('Authorization'))
