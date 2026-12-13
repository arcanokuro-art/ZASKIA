"""Exercise the installed GTK app through a real X11 window manager.
These are native pointer/key interactions, not mocked method-channel assertions.
"""
import json, os, pathlib, subprocess, tempfile, time
out = pathlib.Path('build/audit/ui').resolve()
out.mkdir(parents=True, exist_ok=True)
def run(*args):
    return subprocess.check_output(args, text=True, timeout=15).strip()
def wait_for(predicate, description):
    deadline = time.monotonic()+10
    while time.monotonic()<deadline:
        if predicate(): return
        time.sleep(.1)
    raise AssertionError(description)
def geometry(window):
    return {k:int(v) for k,v in (line.split('=',1) for line in run('xdotool','getwindowgeometry','--shell',window).splitlines()) if k in ['X','Y','WIDTH','HEIGHT']}
def click(window,x,y):
    run('xdotool','mousemove','--window',window,str(x),str(y),'click','1')
    time.sleep(.3)
wm = subprocess.Popen(['openbox'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
results=[]
try:
    wait_for(lambda: 'window id #' in run('xprop','-root','_NET_SUPPORTING_WM_CHECK'), 'window manager did not start')
    with tempfile.TemporaryDirectory(prefix='zaskia-window-') as private:
        data=pathlib.Path(private)/'data'; settings=data/'zaskia/settings.json';settings.parent.mkdir(parents=True)
        settings.write_text(json.dumps({'language':'es','theme':'dark','textScale':1.0,'allowNetwork':False,'autoLoad':False,'startup':'new'}))
        with (out/'window-interactions.log').open('w') as log:
            app=subprocess.Popen(['/usr/bin/zaskia'],env={**os.environ,'XDG_DATA_HOME':str(data),'XDG_CONFIG_HOME':private+'/config','LIBGL_ALWAYS_SOFTWARE':'1'},stdout=log,stderr=log)
            try:
                def windows(): return subprocess.run(['xdotool','search','--pid',str(app.pid)],capture_output=True,text=True,timeout=5).stdout.split()
                wait_for(lambda: bool(windows()),'application did not open')
                window=max(windows(),key=lambda w:geometry(w)['WIDTH']*geometry(w)['HEIGHT'])
                run('xdotool','windowsize',window,'1200','760','windowmove',window,'40','40','windowactivate','--sync',window)
                time.sleep(6)
                def state(): return run('xprop','-id',window,'_NET_WM_STATE')
                original=geometry(window)
                run('xdotool','mousemove','--window',window,str(original['WIDTH']-104),'19')
                time.sleep(1)  # Exercise tooltip hover before clicking, like the reported video.
                click(window,original['WIDTH']-104,19)
                wait_for(lambda: 'Iconic' in run('xprop','-id',window,'WM_STATE'),'minimize button did not iconify the window')
                results.append('minimize: native WM_STATE Iconic')
                run('xdotool','windowmap',window,'windowactivate','--sync',window)
                wait_for(lambda: 'Normal' in run('xprop','-id',window,'WM_STATE'),'window did not restore')
                click(window,geometry(window)['WIDTH']-64,19)
                wait_for(lambda: 'MAXIMIZED_VERT' in state(),'maximize button did not maximize')
                click(window,geometry(window)['WIDTH']-64,19)
                wait_for(lambda: 'MAXIMIZED_VERT' not in state(),'restore button did not restore')
                results.append('maximize/restore: native EWMH state')
                run('xdotool','mousemove','--window',window,'600','19','mousedown','1','mousemove_relative','--sync','15','0')
                time.sleep(.4)
                run('xdotool','mousemove_relative','--sync','40','25')
                time.sleep(.3)
                run('xdotool','mouseup','1')
                wait_for(lambda: geometry(window)['X']!=original['X'] or geometry(window)['Y']!=original['Y'],'title drag did not move the window')
                results.append('drag: native position changed')
                run('xdotool','key','--clearmodifiers','F11')
                wait_for(lambda:'FULLSCREEN' in state(),'F11 did not enter fullscreen')
                run('xdotool','key','--clearmodifiers','F11')
                wait_for(lambda:'FULLSCREEN' not in state(),'F11 did not exit fullscreen')
                results.append('F11: native fullscreen on/off')
                run('xdotool','windowsize',window,'1100','700')
                wait_for(lambda:geometry(window)['WIDTH']==1100,'window did not resize')
                results.append('resize: 1100x700')
                run('xdotool','windowactivate','--sync',window)
                time.sleep(.5)
                count=lambda:len([p for p in data.rglob('project.json') if p.parent.parent.name=='projects'])
                before=count()
                assert before >= 1, 'initial project fixture was not found in the private data tree'
                run('xdotool','mousemove','--window',window,'76','19','mousedown','1')
                time.sleep(.2)
                run('xdotool','mouseup','1')
                time.sleep(1)
                run('import','-window','root',str(out/'desktop-file-menu.png'))
                # Click the first menu entry. This must reach the real store;
                # a decorative menu cannot satisfy it.
                click(window,100,66)
                wait_for(lambda:count()>before,'File > New chat did not persist a new conversation')
                results.append('File > New chat: project JSON created by the real menu')
                before=count()
                run('xdotool','key','--clearmodifiers','ctrl+n')
                wait_for(lambda:count()>before,'Ctrl+N did not persist a new conversation')
                results.append('Ctrl+N: project JSON created by keyboard shortcut')
                click(window,geometry(window)['WIDTH']-24,19)
                app.wait(timeout=10)
                if app.returncode != 0: raise AssertionError(f'close exit code {app.returncode}')
                results.append('close: native process exited normally')
                log.flush()
                text=(out/'window-interactions.log').read_text()
                assert 'No Overlay widget found' not in text, 'window hover or menu has no overlay'
                assert 'Another exception was thrown' not in text, 'Flutter raised an exception during interaction'
            except Exception:
                run('import','-window',window,str(out/'window-failure.png'))
                raise
            finally:
                if app.poll() is None:
                    app.terminate()
                    try:app.wait(timeout=5)
                    except subprocess.TimeoutExpired:app.kill();app.wait(timeout=5)
    (out/'window-interactions.json').write_text(json.dumps({'revision':os.environ.get('GITHUB_SHA'),'backend':'X11 + Openbox','checks':results,'waylandTested':False},indent=2)+'\n')
finally:
    wm.terminate()
    try:wm.wait(timeout=5)
    except subprocess.TimeoutExpired:wm.kill();wm.wait(timeout=5)
