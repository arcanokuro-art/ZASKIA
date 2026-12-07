"""Child used to verify OS cleanup after the Rust host exits without unloading."""
import json
import sys
from pathlib import Path
from rust_core_client import Core
core=Core()
status=core.call('native.load',executable=str(Path(sys.argv[1]).resolve()),path=str(Path(sys.argv[2]).resolve()),threads=2,context=512)
assert status['loaded']
print(json.dumps({'ready':True,'pid':status['pid']}),flush=True)
sys.stdin.read()  # Parent terminates this host deliberately, without calling unload.
