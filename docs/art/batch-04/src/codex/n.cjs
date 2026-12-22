const {createCanvas,loadImage}=require('@napi-rs/canvas'),fs=require('fs'),assert=require('assert/strict'),out='branch/docs/art/batch-04/N0/'
const ctx=(w,h)=>{let c=createCanvas(w,h).getContext('2d');c.imageSmoothingEnabled=false;return c},save=(g,k)=>fs.writeFileSync(k+'.png',g.canvas.toBuffer('image/png'))
const lines=fs.readFileSync('han.txt','utf8').trim().split(/\r?\n/),st={}
for(let a of lines){let [k,...v]=a.trim().split(/ +/);if(!k)continue;st[k]=v}
let titleMap={};for(let t of fs.readFileSync('titles.txt','utf8').trim().split(/\r?\n/)){let [k,...v]=t.trim().split(/ +/);titleMap[k]=v}
function glyph(ch,n){
let b=ctx(n,n),map=x=>n==12?x:n==16?Math.round(x*1.4):x*2
b.fillStyle='#fff'
let custom=n==24&&titleMap[ch];for(let token of custom||st[ch]){
if(token.length%2)console.log(ch,token)
let v=[...token].map(x=>custom?parseInt(x,24):map(parseInt(x,16)))
for(let i=2;i<v.length;i+=2){
let [x,y,u,w]=v.slice(i-2,i+2),dx=u-x,dy=w-y,l=Math.max(1,Math.abs(dx),Math.abs(dy)),a=n==24?Math.abs(dy)>13&&dx==0?3:2:1,h=n==24?2:1
for(let j=0;j<=l;j++){let X=Math.round(x+j*dx/l),Y=Math.round(y+j*dy/l);b.fillRect(X,Y,a,h);if(n==24&&j==0&&x<u&&dy==0&&dx>=9&&x>1)b.fillRect(X-1,Y+1,1,1)}
}}
return b.canvas}
function proof(){
let keys=Object.keys(st),g=ctx(960,Math.ceil(keys.length/10)*93);g.fillStyle='#172a37';g.fillRect(0,0,960,g.canvas.height)
keys.forEach((k,i)=>{let x=i%10*96,y=Math.floor(i/10)*93
g.drawImage(glyph(k,12),x+4,y+6,84,84);g.fillStyle='#395261';g.fillRect(x,y,1,93)})
save(g,'proof')}
proof()
const digits={
'0':'1001153643413010','1':'012026 0646','2':'01103041422304160646','3':'001030414233 23334445361605','4':'333036 3044040330','5':'400003334445361605','6':'30100205163644433303','7':'0040412316','8':'10100102133342413010 1304051636454433','9':'43330301103041443516','.':'1616','/':'4006','%':'0001111000 4006 3545463635','+':'2125 0343','-':'0343','，':'232415','。':'1323241413','·':'2323','‹':'310335','›':'114315','→':'0343 214325','×':'0145 4105'}
Object.assign(digits,{'0':'100105163645413010','2':'011030414223050646','4':'3036 30400444','6':'30100205163645443303','8':'100102133342413010 1304051636454433','9':'4333130201103041442616'})
digits['4']='3036 30030444'
digits['9']='4333130201103041442616'
let groups={title:24,body12:12,body16:16,digit:8},store={},widths={}
for(let k of Object.keys(groups)){store[k]={};widths[k]={};fs.mkdirSync(out+k,{recursive:true})}
function make(k,ch){
if(store[k][ch])return store[k][ch]
let n=groups[k],d=k=='digit',b=ctx(d?6:n,n),w=d?6:n
if(st[ch]){b.drawImage(glyph(ch,n),0,0)}
else if(digits[ch]){
let dw=d?4:n==24?11:n==16?7:5,dh=d?6:n==24?17:n==16?11:8,y0=d?0:n==24?1:1,wt=n==24?2:1
if(ch=='→')dw=n-4
if(ch=='。'||ch=='，'||ch=='.')dw=d?4:n==24?8:4
w=d?6:dw+wt+(n>=16?3:1);if(ch=='→')w=n
b.fillStyle='#fff'
for(let token of digits[ch].split(' ')){
let v=[...token].map((u,i)=>i%2?Math.round(+u*dh/6)+y0:Math.round(+u*dw/4))
if('，。'.includes(ch))v=v.map((a,i)=>i%2?a+Math.round(dh/3)-(ch=='，'&&n==12?1:0):a)
for(let i=2;i<v.length;i+=2){let [x,y,X,Y]=v.slice(i-2,i+2),len=Math.max(1,Math.abs(X-x),Math.abs(Y-y))
for(let z=0;z<=len;z++)b.fillRect(Math.round(x+(X-x)*z/len),Math.round(y+(Y-y)*z/len),wt,wt)}
}
}else throw Error(ch)
if(ch=='。'){b.clearRect(0,0,n,n);let y=n-5;b.fillRect(1,y,3,3);b.clearRect(2,y+1,1,1);w=6}
store[k][ch]=b.canvas;widths[k][ch]=w
save(b,out+k+'/U+'+ch.codePointAt(0).toString(16).padStart(4,'0').toUpperCase());return b.canvas}
function text(g,k,s,x,y,c='#ede5d0',align=0,gap=0){
let n=groups[k],z=k=='body16'?1:2,a=[...s].map(ch=>ch==' '||ch=='　'?[null,Math.floor(n/2)]:[make(k,ch),widths[k][ch]])
let w=a.reduce((v,[_,u])=>v+u*z+gap,0)-gap,b=ctx(w+4,n*z);let dx=0
for(let [v,u] of a){if(v)b.drawImage(v,dx,0,v.width*z,n*z);dx+=u*z+gap}
b.globalCompositeOperation='source-in';b.fillStyle=c;b.fillRect(0,0,w+4,n*z);g.drawImage(b.canvas,Math.round(x-w*align),y)}
function rect(g,x,y,w,h,c){g.fillStyle=c;g.fillRect(x,y,w,h)}
async function main(){
const gold='#edc58c',sand='#ffe1a9',paper='#ede5d0',dim='#a0b8bb',blue='#172a37'
let g=ctx(1920,1080);rect(g,0,0,1920,1080,blue)
let cut=(y)=>{for(let x of [76,1844])for(let a=-5;a<=5;a++)rect(g,x-5+Math.abs(a),y+a,11-2*Math.abs(a),1,gold);rect(g,91,y,1738,1,'#64716b')}
function heading(x,y,s){text(g,'title',s,x,y,sand,0,5)}
heading(100,65,'混沌七天');heading(840,65,'创建角色');heading(1420,65,'突破 · 蜕凡中期');cut(166)
let ring=await loadImage('attachments/ui.realm_ring.png'),bar=await loadImage('attachments/ui.bar_frame.png')
for(let i=0;i<3;i++){
let x=[100,1010,1470][i];g.drawImage(ring,x,216,96,96);text(g,'title','蜕凝至'[i],x+49,241,sand,.5)
text(g,'body12',['蜕凡初期    蜕凡中期    蜕凡后期','凝真','至人'][i],x+132,253,paper,0,2)}
cut(363)
text(g,'title','0123456789',98,421,paper,0,6);text(g,'title','600 → 1800',98,506,sand,0,4)
text(g,'body12','转化率 89.99%',737,425);text(g,'body16','转化率 89.99%',737,520)
for(let i=0;i<3;i++){
let y=404+i*66
text(g,'body12',['护体','体魄','灵机'][i],1378,y,paper)
g.drawImage(bar,1460,y,224,20)
rect(g,1468,y+6,[208,208,84][i],8,['#34506b','#7a3f2a','#2c6f6a'][i])
text(g,'digit',['80 / 80','100 / 100','240 / 600'][i],1573,y+3,'#fff1db',.5)}
cut(607)
let para=['荒星之上，灵机稀薄。','无名散修独行于赤脊之间，拾灵石，纳灵机，一日一寸。','转化率已至九成，可入蜕凡中期。','灵石收入随身包，包满则留原块。']
rect(g,960,664,1,337,'#546367')
for(let i=0;i<2;i++){
let x=102+i*924,k=i?'body16':'body12'
text(g,'body12',i?'乙   16 × 16    /    1 ×':'甲   12 × 12    /    2 ×',x,676,gold)
para.forEach((s,j)=>text(g,k,s,x,750+j*52+(i?4:0),paper,0,i?1:2))
text(g,k,'0123456789  +  -  /  .  %',x,978,dim)}
for(let c of '0123456789./%+-')make('digit',c)
for(let c of fs.readFileSync('attachments/font/charset-sample.txt','utf8').replace(/\s/g,''))for(let k of ['body12','body16'])make(k,c)
save(g,out+'n0-sample')
let b=ctx(1920,1080);b.drawImage(await loadImage('n.png'),0,0)
function put(s,x,y,c=paper,k='body12',gap=0,a=.5){text(b,k,s,x,y-(k=='title'?22:11),c,a,gap)}
put('创建角色',960,98,sand,'title',16)
put('形貌',237,257,sand,'title',6);put('天赋',1410,257,sand,'title',6)
put('随机外观',547,258,'#b4d8d1');put('剩余点数',1597,258,dim);put('6 / 6',1729,258,'#a6e6db')
for(let [x,y,s] of [[166,332,'姓名'],[166,445,'衣装'],[166,592,'发色'],[166,697,'肤色'],[166,802,'衣色'],[1338,332,'资质'],[1338,445,'禀赋与缺点'],[1338,626,'过往']]){put('◆',x-17,y,gold);put(s,x,y,gold,'body12',0,0)}
put('无名散修',214,382,dim);put('红绫',274,510);put('月白',511,510)
for(let [i,y] of [592,697,802].entries())put(['墨黑','暖玉','月白'][i],582,y,dim)
for(let [i,s] of ['平常 0','澄明 +3','迟悟 -2','灵觉 +2','厚生 +2','敏行 +2'].entries())put(s,1388+i%3*158,i<3?382:494,i==0?'#c2f9df':paper)
for(let [i,s] of ['迟滞 -1','薄身 -1','无名 0','筑者 +1','行脚 +1','习剑 +1'].entries())put(s,1427+i%2*238,[563,677,746][i>>1],i==2?'#c2f9df':paper)
put('轻装入世，不额外携带物品。',1316,825,'#c1d4d6','body12',0,0)
put('无名散修',960,784,'#100f1d','title',5);put('无名散修',960,780,sand,'title',5)
put('蜕凡初期    ·    50.00%',960,832,'#bbdad5','body12',2)
put('‹   返回',228,982);put('默认散修',1351,982);put('选择世界   ›',1645,982,'#fff0c7')
put('◆  角色',820,982,gold);put('世界',973,982,dim);put('启程',1122,982,dim)
save(b,out+'n0-page');fs.writeFileSync('widths.json',JSON.stringify(widths,null,2))
}
main().catch(e=>{console.log(e.message,e.stack.slice(0,250));process.exitCode=1})




