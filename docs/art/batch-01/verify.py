"""在仓库根目录运行 python docs/art/batch-01/verify.py。只读，不导入。"""
import hashlib,json
from pathlib import Path
from PIL import Image,ImageChops
here=Path(__file__).resolve().parent
root=here.parents[2]
files=json.loads((here/'manifest.json').read_text(encoding='utf8'))
assert len(files)==35
face=Image.open(here.parent/'mockups/08/face-base.png').convert('RGBA')
def has_face(a):
 for y in range(24):
  for x in range(17,43):
   if a.getpixel((x,y))==face.getpixel((0,0)) and all(a.getpixel((x+i,y+j))==face.getpixel((i,j)) for i in range(14) for j in range(10) if face.getpixel((i,j))[3]):return True
 return False
def eq(a,b):return a.tobytes()==b.tobytes()
total=0
for name,m in files.items():
 path=root/m['file']
 assert hashlib.sha256(path.read_bytes()).hexdigest()==m['sha256'],name
 a=Image.open(path)
 w,h=a.size
 assert a.mode=='RGBA' and a.format=='PNG' and [w,h]==m['size'],name
 assert not sum(a.getchannel('A').histogram()[1:255]),name
 colors={'#%02x%02x%02x'%px[:3] for count,px in a.getcolors(65536) if px[3]}
 assert colors==set(m['colors']),name
 x,y=m['frame'];n=m['count'];c=m['cols']
 assert x*c==w and h*c==y*n,name
 fs=[a.crop((i%c*x,i//c*y,i%c*x+x,i//c*y+y)) for i in range(n)]
 assert all(f.getbbox() is not None for f in fs)
 if name.startswith('tile.'):
  wall=name.endswith('@wall')
  assert (x,y,c,n)==(16,16,4,16 if wall else 24)
  if not wall:assert len({f.tobytes() for f in fs[15:]})==9,name
  if not ('lingshi' in name or 'dimai' in name):assert not colors.intersection({'#3fa596','#8ce0c8','#7d4d93','#c49be0','#ffe6a0'})
  for i,f in enumerate(fs):
   if 'lingshi' in name:assert 1<=sum(cnt for cnt,px in f.getcolors() if px==(140,224,200,255))<=3
   for j,g in enumerate(fs):
    left,right=min(i,15),min(j,15)
    if left&2 and right&8:
     assert eq(f.crop((15,3,16,13)),g.crop((0,3,1,13))),(name,i,j,'x')
    if left&4 and right&1:
     assert eq(f.crop((3,15,13,16)),g.crop((3,0,13,1))),(name,i,j,'y')
    if i>=15 and j>=15:
     assert eq(f.crop((15,0,16,16)),g.crop((0,0,1,16))) and eq(f.crop((0,15,16,16)),g.crop((0,0,16,1))),name
 if name.startswith('char.'):
  assert (x,y)==(56,56) and len({f.tobytes() for f in fs})==n
  for i,f in enumerate(fs):
   assert has_face(f),(name,i,'face')
   if name.endswith(('idle','run','cast','lift')):assert f.getbbox()[3]==56,(name,i)
  total+=n
 if name.startswith('bg.') and name!='bg.sky_body':
  assert eq(a.crop((0,0,1,h)),a.crop((w-1,0,w,h))),name
  if m['note']=='XY':assert eq(a.crop((0,0,w,1)),a.crop((0,h-1,w,h))),name
  if name in ['bg.far_peaks','bg.mid_mesa','bg.near_ridge']:
   assert a.crop((0,h//2,w,h)).getchannel('A').getextrema()==(255,255)
 if name.startswith(('fx.','ui.')):assert len({f.tobytes() for f in fs})==n
 if name=='fx.force_field':assert all(not f.crop((16,16,32,32)).getbbox() for f in fs)
 if name=='ui.tile_select':assert all(not f.crop((1,1,15,15)).getbbox() for f in fs)
 if name=='fx.dust_dissolve':
  assert colors=={'#6e5e55','#8a786b','#a8978a','#c9bba9'}
  sizes=[f.getchannel('A').histogram()[255] for f in fs]
  assert sizes[0]==256 and sizes[-1]<4 and all(i>j for i,j in zip(sizes,sizes[1:]))
 if name.startswith('fx.shockwave'):
  radius=[f.getbbox()[2]-f.getbbox()[0] for f in fs]
  assert all(i<=j for i,j in zip(radius,radius[1:])),radius
 print('OK',name,w,h,n)
assert total==32
print('PASS | 35 PNG | 32 character frames | atlas, face, repeat, alpha, FX, hash')

