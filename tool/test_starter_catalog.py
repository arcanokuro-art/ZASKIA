import unittest
from rust_core_client import Core
class StarterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def test_unknown_memory_and_small_budget_use_smallest_model(self):
        models=self.core.call('starter.models');self.assertEqual(len(models),3)
        for available in [None,800000000]:
            hardware=dict(os='linux',usableCores=4,totalMemoryBytes=None,availableMemoryBytes=available)
            self.assertEqual(self.core.call('starter.suggest',hardware=hardware),models[0])
    def test_larger_measured_budget_selects_largest_fitting_model(self):
        models=self.core.call('starter.models')
        value=self.core.call('starter.suggest',hardware=dict(os='linux',usableCores=8,totalMemoryBytes=8*1024**3,availableMemoryBytes=6*1024**3))
        self.assertEqual(value,models[-1])
    def test_network_disabled_prevents_resolution(self):
        with self.assertRaisesRegex(RuntimeError,'network_disabled'):
            self.core.call('starter.resolve',allowNetwork=False,repo='Qwen/model',filename='model.gguf')
if __name__=='__main__':unittest.main()
