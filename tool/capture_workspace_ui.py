"""Capture the installed, native application with isolated offline preferences."""
import json, os, pathlib, subprocess, tempfile, time
out = pathlib.Path('build/audit/ui').resolve()
out.mkdir(parents=True, exist_ok=True)
records = []
for theme, width, height in [('light',1366,768), ('dark',1366,768), ('light',800,900)]:
    with tempfile.TemporaryDirectory(prefix='zaskia-ui-') as private:
        data = pathlib.Path(private)/'data'
        settings = data/'zaskia/settings.json'
        settings.parent.mkdir(parents=True)
        settings.write_text(json.dumps({'language':'es','theme':theme,'textScale':1.0,
            'allowNetwork':False,'autoLoad':False,'startup':'new','context':1024,'threads':2}))
        env = {**os.environ,'XDG_DATA_HOME':str(data),
            'XDG_CONFIG_HOME':private+'/config','LIBGL_ALWAYS_SOFTWARE':'1'}
        name = f'workspace-{theme}-{width}'
        with (out/(name+'.log')).open('w') as log:
            app = subprocess.Popen(['/usr/bin/zaskia'], env=env, stdout=log, stderr=log)
            try:
                ids = []
                deadline = time.monotonic()+30
                while time.monotonic()<deadline:
                    if app.poll() is not None:
                        raise RuntimeError('application exited before capture')
                    ids = subprocess.run(['xdotool','search','--pid',str(app.pid)],
                        capture_output=True,text=True,timeout=5).stdout.split()
                    if ids: break
                    time.sleep(.2)
                if not ids: raise RuntimeError('no application window')
                def area(w):
                    values = dict(line.split('=',1) for line in subprocess.check_output(
                        ['xdotool','getwindowgeometry','--shell',w],text=True,timeout=5).splitlines() if '=' in line)
                    return int(values['WIDTH'])*int(values['HEIGHT'])
                window = max(ids,key=area)
                subprocess.run(['xdotool','windowsize',window,str(width),str(height),
                    'windowmove',window,'0','0','windowfocus',window],check=True,timeout=10)
                time.sleep(6)
                subprocess.run(['xdotool','mousemove','--window',window,'600','20'],check=True,timeout=10)
                subprocess.run(['import','-window',window,str(out/(name+'.png'))],check=True,timeout=15)
                if width >= 900:
                    # Coordinates target the rail, relative to the application window.
                    subprocess.run(['xdotool','mousemove','--window',window,'30','182','click','1'],check=True,timeout=10)
                    time.sleep(2)
                    subprocess.run(['import','-window',window,str(out/(name+'-agent.png'))],check=True,timeout=15)
                records.append({'theme':theme,'size':[width,height],'app':'installed Debian package',
                    'revision':os.environ.get('GITHUB_SHA'),'isolatedUserData':True,'networkEnabled':False})
            finally:
                app.terminate()
                try: app.wait(timeout=5)
                except subprocess.TimeoutExpired: app.kill(); app.wait(timeout=5)
(out/'workspace-capture.json').write_text(json.dumps(records,indent=2)+'\n')
