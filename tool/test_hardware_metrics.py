"""Hardware, backend measurements, benchmark reports and private log ABI tests."""
import json
from pathlib import Path
import tempfile
import unittest
from rust_core_client import Core
GIB=1024**3
class HardwareMetricsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-hardware-metrics-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def parse(self,**extra):
        args=dict(system='linux',abi='linux_x64',cores=16,files={});args.update(extra)
        return self.core.call('hardware.parse',**args)
    def test_architecture_and_support_do_not_guess_from_brand(self):
        for abi,expected in [('linux_x64','x86-64'),('macos_arm64e','ARM64'),('android_arm','ARM (32-bit)'),('windows_ia32','x86 (32-bit)'),('Ryzen','unknown')]:
            self.assertEqual(self.core.call('hardware.architecture',abi=abi),expected)
        self.assertTrue(self.core.call('hardware.supported',system='windows',abi='windows_x64'))
        self.assertFalse(self.core.call('hardware.supported',system='linux',abi='linux_arm64'))
    def test_cgroup_resources_override_host_without_inventing_missing_usage(self):
        files={'/proc/meminfo':'MemTotal: 16777216 kB\nMemAvailable: 12582912 kB\n','/proc/cpuinfo':'model name : Test\nflags : avx avx2 made_up\n',
               '/sys/fs/cgroup/memory.max':str(2*GIB),'/sys/fs/cgroup/memory.current':str(GIB),'/sys/fs/cgroup/cpu.max':'150000 100000'}
        value=self.parse(files=files)
        self.assertEqual((value['totalMemoryBytes'],value['availableMemoryBytes'],value['usableCores']),(2*GIB,GIB,2))
        self.assertEqual(value['cpuFeatures'],['avx','avx2']);self.assertTrue(value['memoryLimited'])
        del files['/sys/fs/cgroup/memory.current']
        self.assertIsNone(self.parse(files=files)['availableMemoryBytes'])
    def test_unknown_android_resources_and_conservative_model_budget(self):
        missing=self.parse(system='android',abi='android_arm64',cores=8)
        self.assertIsNone(missing['totalMemoryBytes']);self.assertIsNone(missing['availableMemoryBytes'])
        advice=self.core.call('hardware.advice',hardware=missing)
        self.assertEqual((advice['context'],advice['threads']),(1024,4));self.assertFalse(advice['memoryKnown'])
        measured=dict(missing,availableMemoryBytes=6*GIB,totalMemoryBytes=8*GIB,usableCores=8,os='linux')
        advice=self.core.call('hardware.advice',hardware=measured,modelBytes=4*GIB)
        self.assertTrue(advice['modelMayExceedBudget']);self.assertEqual(advice['context'],512);self.assertLess(advice['weightBudgetBytes'],6*GIB)
    def test_metrics_use_backend_tokens_and_time_not_fragment_count(self):
        metrics=self.core.call('metrics.normalize',metrics=None)
        for event,elapsed in [({'zaskia_load_ms':1000},1000),({'message':{'content':''}},1100),({'message':{'content':'Hola'}},1500),({'message':{'content':' mundo'}},1700)]:
            metrics=self.core.call('metrics.observe',metrics=metrics,event=event,elapsedMs=elapsed)
        self.assertIsNone(self.core.call('metrics.rate',metrics=metrics));self.assertEqual(metrics['firstTokenMs'],1500)
        metrics=self.core.call('metrics.observe',metrics=metrics,event=dict(eval_count=10,eval_duration=2000000000),elapsedMs=3500)
        self.assertEqual(self.core.call('metrics.rate',metrics=metrics),5)
        self.assertEqual(self.core.call('metrics.normalize',metrics=metrics),metrics)
    def benchmark(self,tokens=True):
        state=self.core.call('benchmark.initial')
        for event in [{'message':{'content':'Hola '}},{'message':{'content':'😀'}},{'done':True,**(dict(eval_count=7,eval_duration=70000000) if tokens else {})}]:
            state=self.core.call('benchmark.observe',state=state,event=event,elapsedMicros=10000)
        return self.core.call('benchmark.finish',state=state,metadata={'engine':{'model':'test'}},elapsedMicros=1000000,id='id',createdAt='2026-12-27T00:00:00Z')
    def test_benchmark_counts_unicode_characters_and_keeps_no_generated_text(self):
        result=self.benchmark();self.assertEqual(result['generatedCharacters'],6);self.assertEqual(result['completionTokens'],7);self.assertEqual(result['backendTokensPerSecond'],100)
        self.assertNotIn('Hola',json.dumps(result));self.assertEqual(result['endToEndTokensPerSecond'],7)
        missing=self.benchmark(False);self.assertIsNone(missing['completionTokens']);self.assertIsNone(missing['backendTokensPerSecond'])
    def test_incomplete_and_oversized_benchmarks_cannot_become_reports(self):
        state=self.core.call('benchmark.initial')
        with self.assertRaisesRegex(RuntimeError,'benchmark_incomplete'):self.core.call('benchmark.finish',state=state,metadata={},elapsedMicros=10,id='id',createdAt='now')
        with self.assertRaisesRegex(RuntimeError,'benchmark_output_limit'):self.core.call('benchmark.observe',state=state,event={'message':{'content':'x'*262145}},elapsedMicros=1)
    def test_reports_keep_fifty_and_export_preserves_neighbor(self):
        path=self.root/'reports.json';result=self.benchmark()
        for i in range(52):self.core.call('benchmarks.save',path=str(path),result=dict(result,id=str(i)))
        rows=self.core.call('benchmarks.list',path=str(path));self.assertEqual(len(rows),50);self.assertEqual((rows[0]['id'],rows[-1]['id']),('51','2'))
        exported=self.root/'export.json';neighbor=self.root/'export.json.tmp';neighbor.write_bytes(b'keep')
        self.core.call('benchmarks.export',path=str(exported),results=rows)
        self.assertEqual(json.loads(exported.read_text())['format'],'ZASKIA-benchmarks-1');self.assertEqual(neighbor.read_bytes(),b'keep');self.assertFalse(list(self.root.glob('.zaskia-record-*')))
    def test_log_rotates_and_does_not_accept_content_or_line_injection(self):
        path=self.root/'diagnostics.log';path.write_text('x'*30000,encoding='utf8')
        self.core.call('diagnostics.record',path=str(path),event='generation',kind='StateError',time='2026-12-27T00:00:00')
        text=self.core.call('diagnostics.read',path=str(path));self.assertTrue(text.startswith('x'*24000+'2026-'));self.assertTrue(text.endswith('generation StateError\n'));self.assertLess(len(text),24500)
        for fields in [dict(event='unsafe\nsecret',kind='Error'),dict(event='safe',kind='Error /private/path')]:
            with self.assertRaisesRegex(RuntimeError,'diagnostics_'):self.core.call('diagnostics.record',path=str(path),time='2026-12-27T00:00:00',**fields)
        self.assertEqual(path.read_text(),text)

if __name__=='__main__':unittest.main()
