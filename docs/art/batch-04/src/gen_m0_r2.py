# M0 修订样张：gen_m0_r2.py <预览标签用的中文字体>。只读红绫原图，输出到 M0-r2
import json,sys
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
REPO=Path(__file__).resolve().parents[4];OLD=REPO/'docs/art/batch-04/M0';OUT=REPO/'docs/art/batch-04/M0-r2';OUT.mkdir(exist_ok=True)
art=Image.open(REPO/'assets/source/char.player.idle.png').convert('RGBA')
parts=Image.open(OLD/'char.player.idle@parts.png').convert('RGBA');A=art.load();P=parts.load()
HAIR,SKIN,FIX=(255,0,0,255),(0,255,0,255),(0,0,0,255)
moved=[]
for f in range(6):
  sk={(x,y) for x in range(56*f,56*f+56) for y in range(28) if P[x,y]==SKIN}
  sk={p for p in sk if p[1]<21}                       # 只看脸
  right={y:max(x for x,yy in sk if yy==y) for y in {p[1] for p in sk}};bottom=max(right);left=min(x for x,y in sk if y==bottom)
  for x in range(56*f,56*f+56):
    for y in range(28):
      if P[x,y]!=HAIR or A[x,y][:3]!=(0x10,0x0f,0x1d):continue
      if (y in right and x>right[y]) or (y==bottom+1 and x>=left): P[x,y]=FIX;moved.append((f,x-56*f,y))
print('改归固定',len(moved),moved[:9])
parts.save(OUT/'char.player.idle@parts.png')
old=json.loads((OLD/'player_ramps.json').read_text())
ren={'raven':'dark_blue','frost':'frost_white','deep_brown':'umber','bamboo_green':'bamboo'}
r={g:{ren.get(k,k):v for k,v in d.items()} for g,d in old.items()}
r['cloth']['cinnabar']=['#3f2230','#7a3a44','#b8555a','#e08a80']
c=r['cloth'];r['cloth']={k:(c[k] if k!='frost_blue' else ['#49648f','#7d9bc4','#b4cbe8','#e4eefb']) for k in ['moon_white','frost_blue','celadon','turquoise','bamboo','amber','cinnabar','lotus']}
(OUT/'player_ramps.json').write_text(json.dumps(r,ensure_ascii=False,indent=2)+'\n')
base={'hair':{'100f1d':0,'171928':1,'171929':1,'242838':2,'252837':2,'383b49':3,'383e51':3,'515262':4},'skin':{},'cloth':{}}
for g,k in(('skin','warm_jade'),('cloth','moon_white')):base[g]={v[1:]:i for i,v in enumerate(r[g][k])}
KEY={HAIR:'hair',SKIN:'skin',(0,0,255,255):'cloth'}
def recolor(hair='ink',skin='warm_jade',cloth='moon_white'):
  o=art.copy();O=o.load();ch=dict(hair=hair,skin=skin,cloth=cloth);d=dict(hair='ink',skin='warm_jade',cloth='moon_white')
  for y in range(56):
    for x in range(336):
      g=KEY.get(P[x,y])
      if g and ch[g]!=d[g]:
        O[x,y]=(*bytes.fromhex(r[g][ch[g]][base[g]['%02x%02x%02x'%A[x,y][:3]]][1:]),255)
  return o
assert recolor().tobytes()==art.tobytes()
hx=lambda s:tuple(bytes.fromhex(s[1:]));D=lambda a,b:sum((p-q)**2 for p,q in zip(hx(a),hx(b)))**.5
S=['#3fa596','#8ce0c8','#7d4d93','#c49be0','#ffe6a0']
for k in('celadon','turquoise'):assert min(D(a,b) for a in r['cloth'][k] for b in S)>=40
print('朱砂与腰带最近',[(b,round(min(D(a,b) for a in r['cloth']['cinnabar']))) for b in('#62202a','#ad3129','#e3502d')])
names={'hair':'墨黑 乌青 霜白 赤褐 栗棕 竹青 黛紫 暮金','skin':'暖玉 杏仁 桃白 蜜糖 棕麦 赤陶 茶褐 深褐','cloth':'素白 霜蓝 青瓷 松石 竹青 琥珀 朱砂 藕紫'}
F=lambda n:ImageFont.truetype(sys.argv[1],n)
o=Image.new('RGB',(1920,2400),(16,27,37));d=ImageDraw.Draw(o)
d.text((42,24),'红绫  /  待机配色  修订版',font=F(36),fill='#ede5d0')
def cell(im,x,y):
  for v,bg in enumerate(('#d3b48c','#191621')):
    d.rectangle((x,y+v*230,x+223,y+v*230+225),fill=bg);q=im.crop((0,0,56,56)).resize((224,224),0);o.paste(q,(x,y+v*230),q)
for j,g in enumerate(('hair','skin','cloth')):
  t=90+j*575;d.text((44,t+8),('发色','肤色','衣色')[j],font=F(24),fill='#e7be83')
  for u,(k,n) in enumerate(zip(r[g],names[g].split())):
    x=39+u*231;cell(recolor(**{g:k}),x,t+53);d.text((x+2,t+520),n,font=F(24),fill='#ede5d0')
    for i,a in enumerate(r[g][k]):q=x+222-24*(len(r[g][k])-i);d.rectangle((q,t+524,q+22,t+542),fill=a)
t=90+3*575;d.text((44,t+8),'组合检查',font=F(24),fill='#e7be83')
combo=[('霜白 深褐 朱砂','frost_white','umber','cinnabar'),('暮金 杏仁 霜蓝','dusk_gold','almond','frost_blue'),('乌青 桃白 藕紫','dark_blue','peach','lotus'),('赤褐 蜜糖 青瓷','auburn','honey','celadon'),('栗棕 棕麦 松石','chestnut','wheat','turquoise'),('竹青 茶褐 琥珀','bamboo','tea','amber'),('黛紫 赤陶 竹青','violet','terracotta','bamboo'),('霜白 暖玉 素白','frost_white','warm_jade','moon_white')]
for u,(n,*c3) in enumerate(combo):
  cell(recolor(*c3),39+u*231,t+53);d.text((41+u*231,t+520),n,font=F(22),fill='#ede5d0')
o.save(OUT/'m0-colors.png')
