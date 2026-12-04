"""Capture the installed app in an isolated Xvfb desktop, for visual review.
This is visual evidence, not a replacement for widget or real inference tests.
"""
import json,os,pathlib,subprocess,tempfile,time

out=pathlib.Path('build/audit/ui').resolve();out.mkdir(parents=True,exist_ok=True)
def command(*args):
    return subprocess.check_output(args,text=True,timeout=15).strip()
def click(x,y):
    subprocess.run(['xdotool','mousemove',str(x),str(y),'click','1'],check=True,timeout=10)
    time.sleep(1)
def capture(name):
    subprocess.run(['import','-window','root',str(out/(name+'.png'))],check=True,timeout=15)

with tempfile.TemporaryDirectory(prefix='zaskia-ui-') as private:
    data=pathlib.Path(private)/'data';settings=data/'zaskia/settings.json';settings.parent.mkdir(parents=True)
    settings.write_text(json.dumps({'language':'es','theme':'light','textScale':1.0,'allowNetwork':False,'autoLoad':False,'startup':'new','context':1024,'threads':2}))
    env={**os.environ,'XDG_DATA_HOME':str(data),'XDG_CONFIG_HOME':str(pathlib.Path(private)/'config'),'LIBGL_ALWAYS_SOFTWARE':'1'}
    with (out/'startup.log').open('w') as log:
        app=subprocess.Popen(['/usr/bin/zaskia'],env=env,stdout=log,stderr=log)
        try:
            deadline=time.monotonic()+30;ids=[]
            while time.monotonic()<deadline:
                if app.poll() is not None:raise RuntimeError('application exited before capture')
                result=subprocess.run(['xdotool','search','--pid',str(app.pid)],capture_output=True,text=True,timeout=5)
                ids=result.stdout.split()
                if ids:break
                time.sleep(.2)
            if not ids:raise RuntimeError('no native application window')
            def area(window_id):
                info=dict(line.split('=',1) for line in command('xdotool','getwindowgeometry','--shell',window_id).splitlines() if '=' in line)
                return int(info['WIDTH'])*int(info['HEIGHT'])
            window=max(ids,key=area)
            subprocess.run(['xdotool','windowsize',window,'1366','900','windowmove',window,'0','0'],check=True,timeout=10)
            subprocess.run(['xdotool','windowfocus',window],check=True,timeout=10)
            time.sleep(8);capture('home')
            click(34,860);capture('settings-general')
            click(120,230);capture('settings-appearance')
            click(95,870);capture('settings-help')
            subprocess.run(['xdotool','key','Escape'],check=True,timeout=5)
            click(120,422);capture('settings-engines-category')
            click(560,210);capture('engine-manager')
            (out/'capture.json').write_text(json.dumps({'revision':os.environ.get('GITHUB_SHA'),'app':'installed Debian package','size':[1366,900],'theme':'light','textScale':1.0,'isolatedUserData':True,'networkEnabled':False,'purpose':'visual review; coordinate navigation, not semantic assertions'},indent=2)+'\n')
        finally:
            app.terminate()
            try:app.wait(timeout=5)
            except subprocess.TimeoutExpired:app.kill();app.wait(timeout=5)
