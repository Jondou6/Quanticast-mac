# Makes the three web editions from one source: out/QuantiClip.html (one file), out/site (for a web server), out/extension (for Chrome).
import base64,io,os,re,shutil,urllib.parse
from fontTools import subset
from fontTools.ttLib import TTFont
from PIL import Image
css=''
for f,w in(('Regular',400),('SemiBold',600)):
    t=TTFont(f'Inter-{f}.ttf'); o=subset.Options(); o.layout_features=['kern','tnum','calt']; s=subset.Subsetter(o); s.populate(unicodes=list(range(32,127))+list(range(160,384))+[0x2013,0x2014,0x2018,0x2019,0x201c,0x201d,0x2022,0x2026,0x2190,0x2191,0x2192,0x2193,0xd7]); s.subset(t); t.flavor='woff2'; b=io.BytesIO(); t.save(b); css+="@font-face{font-family:Inter;font-weight:%d;src:url(data:font/woff2;base64,%s)}\n"%(w,base64.b64encode(b.getvalue()).decode())
logo=open('logo.svg').read().strip(); s=open('src.html').read(); m=open('mp4.js').read()
for a,b in(('/*LOGO*/',logo),('/*ICON*/',urllib.parse.quote(logo))): assert s.count(a)==1; s=s.replace(a,b)
shutil.rmtree('out',ignore_errors=True); os.makedirs('out/site'); open('out/QuantiClip.html','w').write(s.replace('/*FONTS*/',css).replace('/*MP4*/',m))
style=re.search(r'<style>\n(.*?)</style>',s,re.S); app=re.search(r"<script>\n(\{\n'use strict'.*?)</script></body>",s,re.S).group(1)
page=s.replace(style.group(0),'<link rel="stylesheet" href="style.css">'); page=page[:page.index('<script>\n')]+'<script src="mp4.js"></script>\n<script src="app.js"></script></body></html>\n'; page=re.sub(r'<meta http-equiv="Content-Security-Policy"[^>]*>\n','',page)
assert '<style' not in page and not re.search(r'<script>',page)
def put(d,icon):
    open(d+'/style.css','w').write(style.group(1).replace('/*FONTS*/',css)); open(d+'/app.js','w').write(app); open(d+'/mp4.js','w').write(m); open(d+'/'+icon[0],'w').write(icon[1])
put('out/site',('index.html',page)); open('out/site/icon.svg','w').write(logo)
site=re.sub(r'<link rel="icon"[^>]*>','<link rel="icon" href="icon.svg">',page); open('out/site/index.html','w').write(site)
shutil.copytree('ext','out/extension'); art=Image.open('icon.png').crop((88,88,936,936)); os.makedirs('out/extension/icons',exist_ok=True)
for n in(16,32,48,128): art.resize((n,n),Image.LANCZOS).save(f'out/extension/icons/{n}.png')
put('out/extension',('app.html',re.sub(r'<link rel="icon"[^>]*>','<link rel="icon" href="icons/32.png">',page)))
# Edge and Safari are the same extension with their own names in the wording.
import json
def edition(d,name,words,change):
    shutil.copytree('out/extension',d)
    for f in('app.js','app.html','popup.js','popup.html','sw.js','content.js','ripple.js'):
        t=open(f'{d}/{f}').read()
        for a,b in words: t=t.replace(a,b)
        assert 'Chrome' not in t,f; open(f'{d}/{f}','w').write(t)
    m=json.load(open(d+'/manifest.json')); change(m); json.dump(m,open(d+'/manifest.json','w'),indent=2)
edition('out/edge','Edge',[("Chrome\\'s own pages and its Web Store","Edge\\'s own pages and extension stores"),('a Chrome','an Edge'),('Chrome','Edge')],lambda m:None)
def safari(m):
    m['permissions']=['activeTab','scripting','storage','nativeMessaging']; del m['minimum_chrome_version']; m['browser_specific_settings']={'safari':{'strict_min_version':'17.5'}}; m['icons']={'48':'icons/48.png','128':'icons/128.png','512':'icons/512.png'}
edition('out/safari','Safari',[("Chrome\\'s own pages and its Web Store","Safari\\'s own pages"),('Chrome','Safari')],safari); art.resize((512,512),Image.LANCZOS).save('out/safari/icons/512.png')
for d in('out/site','out/extension','out/edge','out/safari'): shutil.copy('Inter-LICENSE.txt',d)
print('built')
