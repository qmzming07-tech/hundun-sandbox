from pathlib import Path as P
from PIL import Image
import json,zipfile,hashlib
from collections import Counter
z=zipfile.ZipFile('../codex-batch-04.zip')
for f in z.namelist():
 if not f.endswith('/'): assert z.read(f)==P(f).read_bytes(),f
root=P('branch/docs/art/batch-04')
m=root/'M0'
n=root/'N0'
src=P('attachments/player/char.player.idle.png')
print(hashlib.sha256(src.read_bytes()).hexdigest())
s=Image.open(src).convert('RGBA')
p=Image.open(m/'char.player.idle@parts.png').convert('RGBA')
assert s.size==p.size==(336,56) and s.getchannel('A').tobytes()==p.getchannel('A').tobytes()
def col(a):return '#'+bytes(a[:3]).hex()
r=json.loads((m/'player_ramps.json').read_text())
assert list(map(len,r.values()))==[8,8,7]
for g,l in zip(r.values(),[5,5,4]):
 for v in g.values():
  assert len(v)==l
  y=[sum(i*j for i,j in zip(bytes.fromhex(c[1:]),[.2126,.7152,.0722])) for c in v]
  assert all(a<b for a,b in zip(y,y[1:]))
  if v!=next(iter(g.values())): assert not set(v)&set(next(iter(g.values())))
for i in range(6):
 a=Counter(col(t) for t in p.crop((56*i,0,56*i+56,56)).getdata() if t[3])
 assert set(a)==set('#ff0000 #00ff00 #0000ff #ffff00 #000000'.split())
for t,u in zip(s.getdata(),p.getdata()):
 if t[3] and col(t)=='#0c0c18':assert col(u)=='#000000'
bg=Image.open('m.png').convert('RGBA')
actor=s.crop((0,0,56,56)).resize((560,560),Image.Resampling.NEAREST)
bg.alpha_composite(actor,(680,138))
assert bg.tobytes()==Image.open(m/'m0-page.png').convert('RGBA').tobytes()
for f in [m/'m0-page.png',n/'n0-page.png',n/'n0-sample.png',m/'m0-colors.png']:
 im=Image.open(f)
 assert im.size==((1920,1824) if 'colors' in f.name else (1920,1080))
 im.thumbnail((860,820));im.save('view'+f.name)
chars=set(''.join(next(P('attachments').rglob('charset-sample.txt')).read_text(encoding='utf-8-sig').split()))
assert len(chars)==64
for k,v in json.loads(P('widths.json').read_text()).items():
 if k.startswith('body'):assert chars<=set(v)
 d={'body12':12,'body16':16,'title':24,'digit':8}[k]
 assert {f.name for f in (n/k).glob('*.png')}=={f'U+{ord(c):04X}.png' for c in v},k
 seen=set()
 for c in v:
  im=Image.open(n/k/f'U+{ord(c):04X}.png').convert('RGBA')
  assert im.size==(6 if k=='digit' else d,d)
  assert set(im.getdata())=={(0,0,0,0),(255,255,255,255)},c
  x,y,w,h=im.getbbox()
  if w>=im.width or h>=d:print('margin',k,c,w,h)
  assert im.tobytes() not in seen,(k,c)
  seen.add(im.tobytes())
 print(k,len(v))
print('ok')
