"""Configure generated Flutter macOS scaffold; preserve App Sandbox."""
from pathlib import Path
import plistlib
p=Path('macos/Runner/Configs/AppInfo.xcconfig')
s=p.read_text().replace('PRODUCT_NAME = zaskia','PRODUCT_NAME = ZASKIA')
p.write_text(s)
for name in ['DebugProfile.entitlements','Release.entitlements']:
 p=Path('macos/Runner')/name
 d=plistlib.loads(p.read_bytes())
 assert d.get('com.apple.security.app-sandbox') is True
 d['com.apple.security.network.client']=True
 d['com.apple.security.network.server']=True
 d['com.apple.security.files.user-selected.read-write']=True
 p.write_bytes(plistlib.dumps(d))
# Generate app icons exclusively from the user's existing official launcher.
import json, subprocess
icons=Path('macos/Runner/Assets.xcassets/AppIcon.appiconset')
for item in json.loads((icons/'Contents.json').read_text())['images']:
 if 'filename' in item:
  pixels=int(float(item['size'].split('x')[0])*float(item['scale'][:-1]))
  subprocess.run(['sips','-z',str(pixels),str(pixels),'assets/brand/launcher.png','--out',str(icons/item['filename'])],check=True,stdout=subprocess.DEVNULL)
