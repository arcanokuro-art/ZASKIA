"""Pure workflow data conversion; no models or media generation."""
import unittest
from rust_core_client import Core
class WorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def test_api_workflow_preserves_numeric_placeholders(self):
        workflow=self.core.call('workflow.parse',text='{"prompt":{"1":{"class_type":"Test","inputs":{"seed":"{{seed}}","text":"say {{prompt}}"}}}}')
        result=self.core.call('workflow.substitute',value=workflow,variables={'seed':42,'prompt':'hola "mundo"'})
        self.assertEqual(result['1']['inputs'],{'seed':42,'text':'say hola "mundo"'})
    def test_visual_or_malformed_workflow_is_rejected(self):
        for text in ['{"nodes":[]}','{}','[]','{"1":{"class_type":"Test"}}','{bad']:
            with self.assertRaises(RuntimeError):self.core.call('workflow.parse',text=text)
if __name__=='__main__':unittest.main()
