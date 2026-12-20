const $=s=>document.querySelector(s), all=s=>[...document.querySelectorAll(s)], img={};
function fit(){$('main').style.transform='translate(-50%,-50%) scale('+Math.min(innerWidth/1536,innerHeight/864)+')'}
onresize=fit;fit()
let seed=357
const rand=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296),pick=n=>Math.floor(Math.random()*n)
function ctx(c){let g=c.getContext('2d');g.imageSmoothingEnabled=false;return g}
function landscape(){
 const g=ctx($('#sky')),box=(x,y,w,h,c)=>{g.fillStyle=c;g.fillRect(Math.floor(x),Math.floor(y),w,h)}, draw=(n,...a)=>g.drawImage(img[n],...a)
 draw('sky',0,0,768,505)
 for(let i=0;i<3;i++)draw('stars',i*256,0)
 const glow=(x,y,r,c)=>{let d=g.createRadialGradient(x,y,0,x,y,r);d.addColorStop(0,c);d.addColorStop(1,'transparent');box(x-r,y-r,r*2,r*2,d)}
 glow(384,192,166,'#ff9d5f94');glow(470,83,78,'#ffc27070')
 draw('moon',0,0,48,48,445,58,50,50);draw('moon',48,16,32,32,278,107,19,19)
 for(let i=0;i<43;i++){let x=rand()*768,y=135+rand()*60;box(x,y,10+~~(rand()*70),1,'#ffd19942');box(x-7,y+2,~~(rand()*40),1,'#ffcccc40')}
 for(let [n,y,off] of [['far',170,184],['mid',207,28],['near',244,104]])for(let x=-off;x<768;x+=img[n].width)draw(n,x,y)
 for(let x of [279,478,502,319]){
 let h=20+~~(rand()*26),c=x===319?'#443949':'#342e40',y=266-h
 box(x,y,8,h,c);box(x-2,y-1,12,3,c);box(x,y-3,5,2,c);box(x+2,y-6,3,3,c);box(x+1,y+4,1,h-5,'#73606a78')
 }
 const ridge=x=>Math.round(304+Math.sin(x*.047)*7+8*Math.sin(x*.02)-Math.max(0,140-Math.abs(x-384))*.16)
 for(let x=0;x<768;x++){let y=ridge(x)+~~(rand()*3);box(x,y,1,432-y,'#231f2e');box(x,y,1,2,'#8c5e4d')}
 for(let i=0;i<240;i++){let x=~~(rand()*768),y=ridge(x)+~~(rand()*60);box(x,y,~~(rand()*13)+1,2,'#55405175')}
 for(let row=0;row<10;row++)for(let j=-6;j<=6;j++){
 let x=376+j*16,y=286+row*16+Math.max(0,Math.abs(j)-3)*5
 draw(row<1?'brick':row<3?'sand':'rock',16*((j+20)%4),row===0?0:64,16,16,x,y,16,16)
 box(x,y,16,16,'rgba(14,15,33,'+Math.min(.94,.22+row*.15)+')')
 }
 for(let i=0;i<3;i++){let x=308+i*8,y=288-i*5,w=768-2*x;box(x-2,y-1,w+4,7,'#171827');box(x,y,w,4,'#785445');box(x,y,w,1,'#efb674');box(x+2,y+1,w-4,1,'#ae7960');for(let j=0;j<12;j++)box(x+~~(rand()*w),y+1,~~(rand()*6),1,'#422f3b')}
 for(let i=0;i<9;i++){let x=331+i*12;box(x,293,7,4,'#211f2c');box(x+1,293,5,1,'#ad8560');box(x+5,294,1,2,'#987153')}
 for(let x of [294,467]){let y=279;box(x,y,7,15,'#2f2631');box(x,y,1,13,'#c88c56');box(x-2,y-3,11,4,'#201f2d');box(x-1,y-8,9,5,'#a77250');box(x,y-8,7,4,'#ffcf70');box(x-3,y-10,13,2,'#231e2a');box(x,y-12,7,2,'#68403a');box(x+3,y-14,1,2,'#ffebac');glow(x+3,y-6,22,'#ff8a3469')}
 let grad=g.createLinearGradient(0,275,0,432);grad.addColorStop(0,'#0b111d00');grad.addColorStop(.4,'#080f1f99');grad.addColorStop(1,'#080e1a');box(0,275,768,160,grad)
 for(let i=0;i<32;i++){let x=rand()*768,y=rand()*130;box(x-1,y,3,1,'#ffe1b4');box(x,y-1,1,3,'#ffe1b4')}
}
const patterns={person:['.....aaa.....','....abbba....','....abbba....','.....aba.....','..aaa...aaa..','.abbaa.abbaa.','aabbbbabbbbaa','..abbbbbba...','..abbbabba...','..abbaabba...','.abbbaabbba..','aaaaa..aaaaaa'],star:['......a......','.....aba.....','.....aba.....','..a.ababa.a..','...abababa...','.aabba.abbaa.','abbb.....bbba','.aabba.abbaa.','...abababa...','..a.ababa.a..','.....aba.....','.....aba.....','......a......'],dice:['..aaaaaaaaa..','.abbbbbbbbba.','.abb..bb..ba.','.abb..bb..ba.','.abbbbbbbbba.','.abbb..bbbba.','.abbb..bbbba.','.abbbbbbbbba.','.abb..bb..ba.','.abb..bb..ba.','.abbbbbbbbba.','..aaaaaaaaa..']}
for(let c of all('[data-icon]')){c.width=c.height=13;c.style.width='26px';let g=ctx(c);patterns[c.dataset.icon].forEach((s,y)=>[...s].forEach((v,x)=>{if(v!=='.'){g.fillStyle=v==='a'?'#fee3a6':'#cd965d';g.fillRect(x,y,1,1)}}))}
for(let el of all('.frame'))el.insertAdjacentHTML('afterbegin','<i></i>'.repeat(4))
const tones=[
 ['发色','墨黑 乌青 霜白 赤褐 栗棕 竹青 黛紫 暮金','242333 293956 d2d4df 803e37 744e42 306061 5f466e b28254'],
 ['肤色','暖玉 杏仁 桃白 蜜糖 棕麦 赤陶 茶褐 深褐','ffba81 f8cfad f5b6a1 e59e6b c38256 ad6552 885142 663f39'],
 ['衣色','月白 霜蓝 青瓷 松石 竹青 琥珀 朱砂 藕紫','ffe4bd badbfd 86ccb5 4b93a0 788c57 e4a759 cb6155 a78ac1']]
let state,sel,hover='',spark=0
const sets=[
 [['平常',0,'修行速度如常。'],['澄明',3,'日常修行速度提高 15%。'],['迟悟',-2,'日常修行速度降低 10%，返还 2 点。']],
 [['灵觉',2,'感知矿脉的范围扩大 3 格。'],['厚生',2,'体魄上限提高 20%，与薄身互斥。'],['敏行',2,'高速飞行起步更快，与迟滞互斥。'],['迟滞',-1,'高速起步较慢，与敏行互斥。'],['薄身',-1,'体魄上限降低 15%，与厚生互斥。']],
 [['无名',0,'轻装入世，不额外携带物品。'],['筑者',1,'启程时已掌握石拱桥蓝图。'],['行脚',1,'启程时随身带一盏引灵灯。'],['习剑',1,'预留飞剑预设，剑器需另备。']]]
const left=()=>6-sets[0][state.apt][1]-sets[2][state.past][1]-[...sel].reduce((n,i)=>n+sets[1][i][1],0)
function defaults(){state={apt:0,past:0,robe:0,t:[0,0,0]};sel=new Set;$('#name').value='无名散修';hover='';update()}
function tip(){let t=$('#explain'),l=left();t.classList.toggle('bad',l<0);t.textContent=l<0?'超出 '+(-l)+' 点，请调整选择。':hover||sets[2][state.past][2]}
for(let [k,id] of ['apt','traits','past'].entries())sets[k].forEach(([name,price,info],i)=>{
 let b=document.createElement('button');b.innerHTML=name+' <small>'+(price>0?'+':'')+price+'</small>';$('#'+id).append(b);
 b.onmouseenter=b.onfocus=()=>{hover=info;tip()};b.onmouseleave=b.onblur=()=>{hover='';tip()}
 b.onclick=()=>{if(k===1){if(!sel.delete(i)){sel.delete([-1,4,3,2,1][i]);sel.add(i)}}else state[id]=i;spark=performance.now();update()}
})
tones.forEach(([title,names,list],j)=>{
 let lab=document.createElement('div');lab.className='sub tone';lab.innerHTML=title+'<small></small>';let p=document.createElement('div');p.className='palette';$('#colors').append(lab,p)
 list.split(' ').forEach((color,i)=>{let b=document.createElement('button');b.title=names.split(' ')[i];b.setAttribute('aria-label',title+b.title);b.style.setProperty('--tone','#'+color);b.onclick=()=>{state.t[j]=i;update()};p.append(b)})
})
function sync(parent,fn){all(parent+' button').forEach((b,i)=>{b.classList.toggle('on',fn(i));b.setAttribute('aria-pressed',!!fn(i))})}
let sprite=document.createElement('canvas');sprite.width=sprite.height=56
function update(){
 for(let k of ['apt','past'])sync('#'+k,i=>state[k]===i)
 sync('#traits',i=>sel.has(i));sync('#robes',i=>state.robe===i)
 all('.palette').forEach((p,j)=>{let i=state.t[j];[...p.children].forEach((b,n)=>{b.classList.toggle('on',i===n);b.setAttribute('aria-pressed',i===n)});p.previousSibling.querySelector('small').textContent=p.children[i].title})
 $('#points').textContent=left();$('#points').classList.toggle('bad',left()<0);$('#next').disabled=left()<0;tip()
 $('#who b').textContent=$('#name').value.trim()||'无名散修'
 const g=ctx(sprite);g.clearRect(0,0,56,56);g.drawImage(img['role'+state.robe],0,0)
 const p=g.getImageData(0,0,56,56),d=p.data
 for(let j=0;j<d.length;j+=4){
  if(!d[j+3])continue
  let x=j/4%56,y=Math.floor(j/224),r=d[j],v=d[j+1],b=d[j+2],l=Math.max(r,v,b)
  let type=y<20&&x>28&&r>b+45&&v>90?1:y<22&&b>=r&&b<112&&!(x>30&&y>9&&y<18)?0:y>=16&&l>100&&((state.robe===0&&v>r*.66)||(state.robe===1&&b>=r))?2:-1
  if(type<0||state.t[type]===[0,0,state.robe][type])continue
  let c=parseInt(tones[type][2].split(' ')[state.t[type]],16),a=type===0?Math.max(0,(l-13)/85):l/245
  d[j]=a*(c>>16);d[j+1]=a*(c>>8&255);d[j+2]=a*(c&255)
 }
 g.putImageData(p,0,0)
}
$('#name').oninput=update;$('#reset').onclick=defaults
$('#dice').onclick=()=>{$('#name').value='沈顾云林陆苏白谢'[pick(8)]+['惊鸿','照夜','归尘','知远','听澜','长风','映雪','望舒'][pick(8)];update()}
$('#shuffle').onclick=()=>{state.robe=pick(2);state.t=[pick(8),pick(8),pick(8)];update()}

const modal=$('dialog')
let step=0
function show(i){step=i;$('#dtitle').textContent=['返回主菜单','选择世界','启程确认'][i]
 let name=$('#who b').textContent
 $('dialog p').textContent=i===0?'离开创角预览，打开荒星主菜单原型。':i===1?name+'　·　蜕凡初期\n选择此行的世界大小。':name+'　·　'+['红绫','月白'][state.robe]+'　·　'+sets[0][state.apt][0]+'\n'+[...sel].map(i=>sets[1][i][0]).concat(sets[2][state.past][0]).join('、')+'\n荒星　·　'+$('#size').selectedOptions[0].text+'\n\n本页为交互样张，不会写入游戏存档。'
 $('#size').hidden=i!==1;$('#finish').textContent=['返回主菜单','查看组合','完成预览'][i];$('#close').textContent=i===2?'返回世界':'返回修改';if(!modal.open)modal.showModal()}
modal.querySelector('p').insertAdjacentHTML('afterend','<select id="size" aria-label="世界大小" style="width:100%;font:inherit;color:#f1ddb7;background:#253a48;padding:12px;margin-bottom:28px"><option>中型　2400 × 896</option><option>大型　4800 × 896</option></select>')
$('#next').onclick=()=>show(1);$('#back').onclick=()=>show(0)
$('#close').onclick=()=>step===2?show(1):modal.close()
$('#finish').onclick=()=>step===0?location.href='journey.html':step===1?show(2):modal.close()
onkeydown=e=>{if(e.key==='Escape'&&!modal.open)show(0)}
function render(t){
 let g=ctx($('#actor'));g.clearRect(0,0,1536,864)
 let x=768,y=363,tm=t/1000
 for(let n=0;n<40;n++){let a=n*71.4,u=(tm*.075+n*.237)%1;g.globalAlpha=.75*Math.sin(u*Math.PI);g.fillStyle=n%3?'#ffe2a4':'#b3f5e5';let px=x+202*Math.sin(a+u*.24),py=555-290*u;g.fillRect(px|0,py|0,3,3);if(n%6===0){g.fillRect(px-3|0,py+1|0,9,1);g.fillRect(px+1|0,py-3|0,1,9)}}
 g.globalAlpha=1
 let pulse=Math.max(0,1-(t-spark)/1150)
 g.beginPath();g.ellipse(x,556,99,12,0,0,7);g.fillStyle='#141522a6';g.fill()
 for(let k=0;k<2;k++){g.beginPath();g.ellipse(x,554,108+14*k+pulse*26,12+k*4,0,0,7);g.strokeStyle=k?'#ffe2a684':'#e4d898aa';g.lineWidth=2;g.stroke()}
 g.drawImage(sprite,572,169+Math.round(Math.sin(tm*1.7)*4),392,392)
 requestAnimationFrame(render)
}
Promise.all(Object.entries(assets).map(([n,url])=>new Promise(ok=>{let a=img[n]=new Image;a.onload=ok;a.src=url}))).then(()=>{
 landscape()
 for(let i=0;i<2;i++){let b=document.createElement('button'),c=document.createElement('canvas');c.width=c.height=56;ctx(c).drawImage(img['role'+i],0,0);b.append(c,['红绫','月白'][i]);b.onclick=()=>{state.robe=i;state.t[2]=i;update()};$('#robes').append(b)}
 defaults();render(0);window.ready=true
})
