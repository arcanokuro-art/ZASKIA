"""Test-only Python caller for the same C ABI used by Flutter; no model logic."""
import ctypes
import json
import os
from pathlib import Path

class Core:
    def __init__(self, path=None):
        path = path or os.environ.get('ZASKIA_CORE_LIBRARY') or str(Path(__file__).resolve().parents[1] / 'native/search/target/release/libzaskia_search.so')
        self.library = ctypes.CDLL(path)
        self.library.zaskia_core_call.argtypes = [ctypes.c_char_p]
        self.library.zaskia_core_call.restype = ctypes.c_void_p
        self.library.zaskia_storage_call.argtypes = [ctypes.c_char_p]
        self.library.zaskia_storage_call.restype = ctypes.c_void_p
        self.library.zaskia_core_free.argtypes = [ctypes.c_void_p]
        self.library.zaskia_core_free.restype = None
    def envelope(self, request, storage=False):
        method = self.library.zaskia_storage_call if storage else self.library.zaskia_core_call
        result = method(json.dumps(request, ensure_ascii=False).encode())
        try:
            return json.loads(ctypes.string_at(result))
        finally:
            self.library.zaskia_core_free(result)
    def call(self, op, **values):
        data = self.envelope(dict(op=op, **values), storage=op in {'projects.save','catalog.save','catalog.probe','downloads.save','backups.export','backups.project','downloadQueue.plan','downloadQueue.restore','modelStorage.deletePlan','appFiles.writeText','appFiles.writeBytes','conversation.parse','conversation.markdown'})
        if not data['ok']:
            raise RuntimeError(data['error'])
        return data['data']
