# render.py NAME "d0,d1,..." 'txtjson' -> out/NAME.mp4 (video only), one encoded file per scene, joined with -c copy
import sys, os, json, subprocess, urllib.parse
from playwright.sync_api import sync_playwright
name, dur, txt = sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else '{}'
D=[float(x) for x in dur.split(',')]; FPS=30
os.makedirs('out/parts', exist_ok=True)
url='file:///home/claude/pitch/story.html?dur='+dur+'&txt='+urllib.parse.quote(txt)
parts=[]
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome',args=['--no-sandbox'])
    pg=b.new_page(viewport={'width':1080,'height':1920}); pg.goto(url); pg.wait_for_timeout(400)
    t0=0
    for i,d in enumerate(D):
        n=round(d*FPS); tmp=f'out/parts/{name}_{i}.tmp.mp4'; fin=f'out/parts/{name}_{i}.mp4'
        ff=subprocess.Popen(['ffmpeg','-loglevel','error','-y','-f','image2pipe','-framerate',str(FPS),'-c:v','mjpeg','-i','-',
            '-c:v','libx264','-preset','veryfast','-crf','20','-pix_fmt','yuv420p','-r',str(FPS),tmp],stdin=subprocess.PIPE)
        for k in range(n):
            pg.evaluate(f'setT({t0 + k/FPS})'); ff.stdin.write(pg.screenshot(type='jpeg',quality=92))
        ff.stdin.close(); assert ff.wait()==0; os.replace(tmp,fin); parts.append(fin); t0+=d
    b.close()
open(f'out/parts/{name}.txt','w').write(''.join(f"file '{os.path.basename(x)}'\n" for x in parts))
subprocess.run(['ffmpeg','-loglevel','error','-y','-f','concat','-safe','0','-i',f'out/parts/{name}.txt','-c','copy',f'out/{name}_video.mp4'],check=True)
print('ok', name, sum(D))
