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
# Bind the existing modular Flutter frame to native NSWindow operations.
p=Path('macos/Runner/MainFlutterWindow.swift')
s=p.read_text()
anchor='RegisterGeneratedPlugins(registry: flutterViewController)'
assert anchor in s,'Unsupported Flutter macOS runner'
s=s.replace('class MainFlutterWindow: NSWindow {','class MainFlutterWindow: NSWindow {\n  private var zaskiaChannel: FlutterMethodChannel?')
s=s.replace(anchor,anchor+'''
    zaskiaChannel = FlutterMethodChannel(name: "zaskia/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    zaskiaChannel?.setMethodCallHandler { [weak self] call, result in
      guard let window = self else { result(FlutterError(code: "window_closed", message: nil, details: nil)); return }
      switch call.method {
      case "initialize":
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        result(true)
        return
      case "minimize": window.miniaturize(nil)
      case "maximize": window.zoom(nil)
      case "close": window.performClose(nil)
      case "fullscreen": window.toggleFullScreen(nil)
      case "drag":
        if let event = NSApp.currentEvent { window.performDrag(with: event) }
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      result(nil)
    }
''')
p.write_text(s)
# Keep the PDFKit decoder in a shared source used by the real extraction test.
s=p.read_text().replace('import Cocoa', 'import Cocoa\nimport PDFKit')
s=s.replace('private var zaskiaChannel: FlutterMethodChannel?', 'private var zaskiaChannel: FlutterMethodChannel?\n  private var documentsChannel: FlutterMethodChannel?')
s=s.replace(anchor, anchor+'''
    documentsChannel = FlutterMethodChannel(name: "com.zaskarstartup.zaskia/documents", binaryMessenger: flutterViewController.engine.binaryMessenger)
    documentsChannel?.setMethodCallHandler { call, result in
      guard call.method == "extractPdf" else { result(FlutterMethodNotImplemented); return }
      guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
        result(FlutterError(code: "pdf_path", message: nil, details: nil)); return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let pages = try ZaskiaPdfText.extract(path: path)
          DispatchQueue.main.async { result(pages) }
        } catch {
          DispatchQueue.main.async { result(FlutterError(code: "pdf_read", message: "No se pudo leer el PDF.", details: nil)) }
        }
      }
    }
''')
s += '\n' + Path('native/macos/PdfText.swift').read_text()
p.write_text(s)
