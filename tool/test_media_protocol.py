"""Protocol fixtures only: no model, generated audio or protected material."""
import unittest
from rust_core_client import Core
class MediaProtocolTests(unittest.TestCase):
    def setUp(self): self.core=Core()
    def call(self,op,**values):return self.core.call('mediaProtocol.'+op,**values)
    def test_image_workflow_preserves_connections_and_numeric_values(self):
        values=dict(checkpoint='local.safetensors',prompt='landscape',negative='',seed=42,width=512,height=768,steps=20,cfg=7.0,denoise=.7)
        text=self.call('imageWorkflow',**values)
        self.assertEqual(text['4'],{'class_type':'EmptyLatentImage','inputs':{'width':512,'height':768,'batch_size':1}})
        self.assertEqual(text['5']['inputs']['seed'],42);self.assertEqual(text['5']['inputs']['denoise'],1.0)
        self.assertEqual(text['6']['inputs'],{'samples':['5',0],'vae':['1',2]})
        image=self.call('imageWorkflow',image='input.png',**values)
        self.assertEqual(image['8']['inputs']['image'],'input.png')
        self.assertEqual(image['4']['inputs'],{'pixels':['8',0],'vae':['1',2]})
        self.assertEqual(image['5']['inputs']['denoise'],.7)
    def test_missing_nodes_and_submit_rejection_are_explicit(self):
        self.assertEqual(self.call('validateNodes',workflow={'1':{'class_type':'A'},'2':{'class_type':'A'},'3':{'class_type':'B'}},nodes={'B':{}}),['A'])
        self.assertEqual(self.call('submitted',response={'prompt_id':'ours'}),'ours')
        for response in ({'error':'bad','prompt_id':'ours'},{'prompt_id':None},{'prompt_id':''}):
            with self.assertRaisesRegex(RuntimeError,'comfy_rejected'):self.call('submitted',response=response)
    def test_history_selects_only_own_job_and_reports_failures(self):
        self.assertEqual(self.call('history',id='ours',response={'other':{'status':{'completed':True}}}),{'done':False})
        with self.assertRaisesRegex(RuntimeError,'comfy_failed'):self.call('history',id='ours',response={'ours':{'status':{'status_str':'error'}}})
        with self.assertRaisesRegex(RuntimeError,'comfy_no_files'):self.call('history',id='ours',response={'ours':{'status':{'completed':True}}})
    def test_history_filters_unsupported_files_and_keeps_paths_in_query(self):
        state=self.call('history',id='ours',response={'ours':{'status':{'completed':True},'outputs':{'1':{'images':[{'filename':'photo.PNG','subfolder':'nested'}],'videos':[{'filename':'clip.webm'}],'audio':[{'filename':'notes.txt'}]}}}})
        self.assertTrue(state['done']);self.assertEqual([f['extension'] for f in state['files']],['png','webm'])
        self.assertEqual(state['files'][0]['query'],{'filename':'photo.PNG','subfolder':'nested','type':'output'})
    def test_workflow_prepare_seed_and_input_policy_are_native(self):
        args=dict(kind='image',checkpoint='local',prompt='fixture',negative='',seed='42',width=512,height=512,steps=20,cfg=7,denoise=.7,input=None,workflow=None)
        result=self.core.call('workflow.prepare',**args);self.assertEqual(result['seed'],42);self.assertEqual(result['workflow']['5']['inputs']['seed'],42)
        random=self.core.call('workflow.prepare',**{**args,'seed':'-1'});self.assertTrue(0<=random['seed']<2**32)
        template={'1':{'class_type':'Fixture','inputs':{'seed':'{{seed}}','image':'{{input_image}}'}}}
        with self.assertRaisesRegex(RuntimeError,'workflow_input'):self.core.call('workflow.prepare',**{**args,'workflow':template})
        result=self.core.call('workflow.prepare',**{**args,'workflow':template,'input':'input.png'});self.assertEqual(result['workflow']['1']['inputs'],{'seed':42,'image':'input.png'})
        submission=self.call('submission',workflow=result['workflow']);self.assertTrue(submission['client_id'].startswith('zaskia-'));self.assertEqual(submission['prompt'],result['workflow'])
    def test_cancel_never_uses_global_interrupt(self):
        self.assertEqual(self.call('cancelPlan',id='ours'),{'path':'/queue','body':{'delete':['ours']}})
    def test_voice_fields_and_response_validation(self):
        self.assertEqual(self.call('speech',text='hola',model='local',voice='speaker'),{'input':'hola','model':'local','voice':'speaker','response_format':'wav'})
        self.assertEqual(self.call('transcriptionFields',model='local'),{'model':'local','response_format':'json'})
        self.assertEqual(self.call('transcription',response={'text':'hola'}),'hola')
        with self.assertRaisesRegex(RuntimeError,'voice_input'):self.call('speech',text=' ',model='local',voice='speaker')
        with self.assertRaisesRegex(RuntimeError,'voice_transcription'):self.call('transcription',response={'text':1})
    def test_model_and_upload_responses_are_typed(self):
        self.assertEqual(self.call('voiceModels',response={'data':[{'id':'one'},{'id':'two'}]}),['one','two'])
        self.assertEqual(self.call('checkpoints',response=['one']),['one'])
        self.assertEqual(self.call('upload',response={'name':'input.png','subfolder':'nested'}),'nested/input.png')
        with self.assertRaisesRegex(RuntimeError,'voice_response'):self.call('voiceModels',response={'data':[{'id':1}]})
        with self.assertRaisesRegex(RuntimeError,'media_protocol_list'):self.call('checkpoints',response=[1])
if __name__=='__main__':unittest.main()
