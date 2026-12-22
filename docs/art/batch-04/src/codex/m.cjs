const {createCanvas,loadImage}=require('@napi-rs/canvas'), fs=require('fs'),assert=require('assert/strict')
const out='branch/docs/art/batch-04/M0/';fs.mkdirSync(out,{recursive:true})
let ramp={
hair:{ink:'100f1d 171929 242838 383e51 515262',raven:'101523 1c263e 2d4060 475c80 7386a2',frost:'454459 737286 a3a7bb ced2e0 e5ebf4',auburn:'311923 59272b 883f33 b56144 dd9460',chestnut:'28191c 4a302b 755044 a77858 cda175',bamboo:'112026 23363f 385756 557467 839985',violet:'231c30 3c2e44 59465e 8d686f bb9396',dusk_gold:'34242a 66432e 986338 c68d4c e7ba7b'},
skin:{warm_jade:'b7634d e0996b ffb780 ffc488 ffcf97',almond:'a7604e d49376 efb996 fad2af ffe4c6',peach:'ae5655 d68175 f1a28d ffbca4 ffd7be',honey:'8c4232 bf6844 e09460 f4ae74 ffc891',wheat:'773c31 9b5338 bf774e d69464 edb183',terracotta:'682e29 8e443b b05e4a cf7d5b e69871',tea:'542c2b 763c30 96543d b06c4b d19066',deep_brown:'44262a 60342f 804a3d 9e6049 be805b'},
cloth:{moon_white:'80675e b89a81 e7ceb3 fff1db',celadon:'394a4d 627873 92aa99 c5d2b6',turquoise:'293541 405569 637f8b 97adb0',bamboo_green:'393938 5f6546 8b975e b9c28b',amber:'67402c a46938 dc994d f4c67e',cinnabar:'632d31 a84236 d46748 f09a68',lotus:'48394f 71596d a3889a d1b2ba'}}
let names=['墨黑 乌青 霜白 赤褐 栗棕 竹青 黛紫 暮金','暖玉 杏仁 桃白 蜜糖 棕麦 赤陶 茶褐 深褐','月白 青瓷 松石 竹青 琥珀 朱砂 藕紫'].map(x=>x.split(' '))
let rgb=c=>c.slice(1).match(/../g).map(v=>parseInt(v,16)),dist=(c,d)=>Math.hypot(...rgb(c).map((v,i)=>v-rgb(d)[i])),Y=c=>rgb(c).reduce((a,v,i)=>a+v*[.2126,.7152,.0722][i],0)
for(let group of Object.values(ramp))for(let [id,v] of Object.entries(group)){
let a=group[id]=v.split(' ').map(s=>'#'+s)
let min=Math.min(...a.flatMap(c=>['#3fa596','#8ce0c8','#7d4d93','#c49be0','#ffe6a0'].map(d=>dist(c,d))))
assert(min>0);if(['celadon','turquoise','lotus','violet'].includes(id))console.log(id,min)
assert(a.every((c,j)=>j==0||Y(c)>Y(a[j-1])))}
fs.writeFileSync(out+'player_ramps.json',JSON.stringify(ramp,null,2)+'\n')
const ctx=(w,h)=>{let c=createCanvas(w,h).getContext('2d');c.imageSmoothingEnabled=false;return c},save=(g,k)=>fs.writeFileSync(out+k+'.png',g.canvas.toBuffer('image/png'))
async function run(){
let im=await loadImage('attachments/player/char.player.idle.png'),b=ctx(336,56);b.drawImage(im,0,0);let src=b.getImageData(0,0,336,56).data,parts=ctx(336,56),pixels=[]
let labels=['#ff0000','#00ff00','#0000ff','#ffff00','#000000'],groups=Object.keys(ramp)
for(let y=0;y<56;y++)for(let x=0;x<336;x++){
let q=(y*336+x)*4;if(!src[q+3])continue
let c='#'+Buffer.from(src.slice(q,q+3)).toString('hex'),part=-1,level=-1
if(c=='#0c0c18'||['#171928','#171929','#100f1d','#242838','#252837','#383b49','#383e51','#515262'].includes(c)&&y>=39)part=4
else if(['#62202a','#ad3129','#e3502d','#ed9436','#ffd36e','#836040'].includes(c))part=3
else for(let j=0;j<3;j++){let t=Object.values(ramp[groups[j]])[0].indexOf(({'#171928':'#171929','#252837':'#242838','#383b49':'#383e51'})[c]||c);if(t>=0){part=j;level=t;break}}
assert(part>=0,c)
parts.fillStyle=labels[part];parts.fillRect(x,y,1,1);if(x<56)pixels.push([x,y,c,part,level])}
save(parts,'char.player.idle@parts')
let m=ctx(1920,1080);m.drawImage(await loadImage('m.png'),0,0);m.drawImage(im,0,0,56,56,680,138,560,560);save(m,'m0-page')
let g=ctx(1920,1824)
function rect(x,y,w,h,c){g.fillStyle=c;g.fillRect(x,y,w,h)}
function text(t,x,y,size,c='#ede5d0'){g.fillStyle=c;g.font='bold '+size+'px "Microsoft YaHei"';g.fillText(t,x,y)}
rect(0,0,1920,1824,'#101b25');text('红绫    /    待机配色',42,61,34);text('M0     ·     23 色阶组     /     4 ×',1510,58,23,'#ceb18b')
for(let j=0;j<3;j++){
let top=90+j*575
text(['发色','肤色','衣色'][j],44,top+38,26,'#e7be83')
text('上排  亮砂      下排  暗洞',1580,top+36,20,'#adb9bf')
for(let u=0;u<8;u++){
let a=Object.values(ramp[groups[j]])[u],x=39+u*231,title=names[j][u]
let choices=[0,0,0];choices[j]=u
if(!a){choices=[2,7,5];title='极端组合';a=['#ced2e0','#804a3d','#d46748']}
let sprite=ctx(56,56)
for(let [sx,sy,c,k,t] of pixels){sprite.fillStyle=choices[k]?Object.values(ramp[groups[k]])[choices[k]][t]:c;sprite.fillRect(sx,sy,1,1)}
for(let v=0;v<2;v++){let y=top+53+v*230;rect(x,y,224,226,v?'#191621':'#d3b48c');g.drawImage(sprite.canvas,x,y,224,224)}
let by=top+542;text(title,x+2,by,21)
a.forEach((c,i)=>rect(x+222-24*(a.length-i),by-18,23,19,c))
}}
save(g,'m0-colors')
}
run()

