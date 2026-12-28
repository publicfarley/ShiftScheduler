// All times are in beats at 132 BPM. film(b) picks the shot; every shot is a pure function of b.
const CX=W/2,CY=H/2,GR=880;
const pulse=(b,k=5)=>Math.exp(-(b-floor(b))*k);
function floorLine(y,c=C.slate,o=0){ink([[-80,y],[W+80,y]],{w:7,c,k:4});for(let i=0;i<16;i++){const x=((i*157+o)%2100+2100)%2100-90;ink([[x,y+30+h1(i)*110],[x+50+h1(i*2)*60,y+30+h1(i)*110]],{w:4,c,a:.35,k:i})}}

// 1 ─ one pixel falls and becomes Clawd
function s1(b){bg(C.ivory);const y=GR,u=34;
  const z=mix(1.9,1,eio(P(b,.3,3)));cam(CX,mix(720,CY,eio(P(b,.3,3))),z,0,()=>{
  ink([[-80,y],[W+80,y]],{w:7,draw:eo(P(b,.1,1.3))});
  if(b>=1){floorLine(y)}
  if(b<2){const f=b<1?mix(560,y,pow(P(b,.15,1),2)):y-sin(P(b,1,2)*PI)*250,s=u*(1+P(b,1,2)*.3),st=b<1?1.7:1+.5*Math.exp(-(b-1)*9)*-1;
    if(b<1)for(let i=0;i<3;i++)ink([[CX-26+i*26,f-110-i%2*40],[CX-26+i*26,f-300-h1(i)*160]],{w:6,k:i});
    at(CX,f,1,b>1?(b-1)*TAU:0,()=>shape(rect(-s/2,-s*st*(b>1?.5:1),s,s*st),C.clay,{hatch:C.clayD,gap:7,hw:3,w:6}));
    burst(CX,y,P(b,1,1.7),11,C.slate,{r0:40,R:230,w:10})}
  else if(b<3){const p=P(b,2,2.95);let n=0;for(let j=0;j<10;j++)for(let i=-8;i<8;i++){const r=j-10;const on=(i>=-6&&i<6&&r<-2)||(r>=-6&&r<-4)||(r>=-2&&[-5,-3,2,4].includes(i));if(!on)continue;const eye=(i==-4||i==3)&&r>=-8&&r<-6;n++;
      const q0=clamp((p-h1(n*3.1)*.45)/.5),e=back(q0),a=h1(n)*TAU,R=500*(.4+h1(n*7)),sx=CX+cos(a)*R*(1-e),sy=y+(-5*u-150*(1-q0)+sin(a)*R*.7*(1-e))+(r+5)*u*e;
      if(q0>0)at(sx+i*u*e+u/2*e,sy,1,(1-e)*5,()=>{fill(rect(-u/2,-0,u+1,u+1),eye?C.slate:C.clay,{off:0});ink(rect(-u/2,0,u,u),{w:2.5,closed:true,c:C.clayD,a:.7})})}
    if(p<.25)burst(CX,y-160,P(b,2,2.5),16,C.clay,{r0:50,R:520})}
  else{const e=elas(P(b,3,4)),bl=b>3.55&&b<3.72;clawd(CX,y,u,{sy:mix(.55,1,e),sx:mix(1.4,1,e),eyes:b<3.15?'wide':bl?'blink':b>4?'wide':'open',look:b>4?0:b>3.7?-1:b>3.4?1:0,lookY:b>4?-1:0,al:b>4.3?.6:0,ar:b>4.3?.6:0});shadow(CX,y+14,300*(1+P(b,4,5)*1.6),.12+P(b,4,5)*.2)}
  });
}
// 2 ─ the shift-work treadmill, one word per beat
function s2(b){const i=floor(b-5),f=b-5-i,S=[['Nights.',C.navy,C.cream],['Days.',C.gold,C.slate],['Evenings.',C.clayL,C.slate],['Repeat.',C.ivory,C.clay]][min(3,i)];
  bg(S[1]);const e=back(P(f,0,.35)),z=1+f*.07;
  cam(CX,CY,z,(i%2?1:-1)*.03*(1-f),()=>{
    if(i==0){for(let k=0;k<40;k++)fill(star(h1(k)*W,h1(k*2)*700,7+h1(k*3)*9,3,4),C.cream);moon(1690,250,150*e)}
    if(i==1){rays(CX,1150,18,'#F0D584',b*.25);sun(270,250,120*e,b)}
    if(i==2){for(let k=0;k<7;k++)fill(rect(-50,562+k*50,2100,18+k*5),k%2?C.clay:C.fig,{ha:.2});shape(circ(CX,562,330*e,330*e,PI,TAU),C.clay,{hatch:C.red,gap:22,hw:9})}
    if(i==3){hatchBG(C.oat,.8);for(let k=0;k<3;k++)ink(circ(CX,520,470+k*34,400+k*28,b*2+k,b*2+k+5.2),{w:12,c:C.clay,k})}
    txt(S[0],CX,470,330*(.6+.4*e),{c:S[2],wt:560,pop:k=>back(P(f,k*.018,.22+k*.018))});
    const y=950;for(let k=-1;k<13;k++){const x=k*190-((b*2.6*190)%190),d=['N','D','E'][((k+floor(b*2.6))%3+3)%3];at(x,y,1,0,()=>{shape(rect(0,0,178,150),KC[d],{hatch:C.slate,ha:.15});txt(d,89,100,90,{c:d=='N'?C.ivory:C.slate,wt:650})})}
    clawd(CX,y-abs(sin(b*PI*2))*26,22,{run:b*1.6,rot:.1+.05*i,eyes:i>1?'wide':'open',look:1,al:sin(b*9)*.4,ar:-sin(b*9)*.4,line:i==0?C.ivory:C.slate});
    for(let k=0;k<4+i*2;k++)fill(circ(CX-150-h1(k+floor(b*8))*230,y-70-h1(k*2+floor(b*8))*190,7,12),C.sky);
  })}
// 3 ─ buried, then the spark
function sheet(k,x,y,r,s=1){at(x,y,s,r,()=>{const d='NDE'[k%3];shape(rect(-75,-90,150,180),k%4==3?C.ivory:KC[d],{hatch:C.slate,ha:.13,w:5,k});txt(d,0,45,125,{c:d=='N'&&k%4!=3?C.ivory:C.slate,wt:620,j:.4});ink([[-52,-66],[52,-66]],{w:5,c:d=='N'&&k%4!=3?C.ivory:C.slate,a:.5})})}
function s3(b){const t=b-9;bg(C.paper);hatchBG(C.oat,.7);floorLine(1000);
  const sh=P(b,11.6,12)*8;g.save();g.translate((h1(floor(b*30))-.5)*sh*2,(h1(floor(b*30)+7)-.5)*sh*2);
  if(t<1.4)clawd(CX,1000,30,{eyes:t<.5?'wide':'x',lookY:-1,al:1,ar:1,sy:1-P(t,.5,1.4)*.3});
  for(let k=0;k<120;k++){const row=floor(k/15),ex=(k%15-7)*150*(1-row*.075)+(h1(k)-.5)*70,land=.12+(row+h1(k*13))/8.5*1.8,ey=1010-row*92*(1-abs(ex)/1900)-max(0,(1-abs(ex)/900))*row*14,p=P(t,land-.55,land);if(p<=0)continue;const y=mix(-250,ey,p*p);sheet(k,CX+ex+(1-p)*(h1(k*4)-.5)*260,y,(h1(k*9)-.5)*.9+(1-p)*4)}
  g.restore();
  if(b>11.3){const e=elas(P(b,11.3,12.3)),y=mix(520,250,e);at(CX,y,1,0,()=>{shape(rect(-26,0,52,300),C.clay,{hatch:C.clayD});burst(0,-40,P(b,11.35,12.1),14,C.clay,{r0:110,R:420,w:18});
    shape(circ(0,-40,100*(1+pulse(b)*.1)),C.clay,{hatch:C.clayD,w:9});fill(spark(0,-40,66,b*.5),C.ivory)})}
}
// 4 ─ "Just ask."
function s4(b){const r=eo(P(b,12.7,13.2));if(b<13.2){s3(12.99)}
  g.save();const R=30+r*1500,o=[];for(let i=0;i<44;i++){const a=i/44*TAU;const k=R*(1+(i%2?.16:-.05)*h1(i));o.push([CX+cos(a)*k,210+sin(a)*k+r*330])}trace(o);g.clip();
  bg(C.clay);rays(CX,CY+100,16,'#DF8468',b*.22);hatchBG(C.clayD,.18);
  const e=k=>elas(P(b,13+k*.04,13.9+k*.04));txt('Just ask.',CX,420,360,{c:C.ivory,wt:520,pop:k=>e(k)});
  const j=P(b,13.1,14.2),y=1000-sin(j*PI)*360;clawd(CX,y,36,{rot:j<1?j*TAU:0,al:j<1?1:.5+.5*sin(b*TAU),ar:j<1?1:.5-.5*sin(b*TAU),fillC:C.ivory,hat:C.oat,eyes:j<1?'wide':'happy',grid:.12,sy:j<1?1:1-.1*pulse(b)});
  for(let k=0;k<9;k++){const a=k/9*TAU+b*.35,s=26+20*h1(k)+14*pulse(b);fill(spark(CX+cos(a)*760,610+sin(a)*330,s,b+k),C.cream)}g.restore()}
// hand-drawn phone
function phone(x,y,h,fn){const w=h*.5;at(x,y,h/1000,0,()=>{shape(rect(-250,-500,500,1000,70),C.slate,{w:9});fill(rect(-226,-476,452,952,50),C.ivory,{off:0});g.save();trace(rect(-226,-476,452,952,50));g.clip();fn();g.restore();fill(rect(-60,-458,120,26,13),C.slate,{off:0})})}
function s5(b){bg(C.cactus);hatchBG(C.olive,.13);const Q1='What am I working Saturday?',k=P(b,16.15,18.6),snd=b>=19;
  const z=b<18.7?mix(1.05,1.75,eio(P(b,16,17.6))):mix(1.75,3.4,ei(P(b,19.05,20)));
  cam(mix(CX,CX+60,P(b,18,20)),mix(CY,820,eio(P(b,16,17.2))),z,mix(-.05,.03,P(b,16,20)),()=>{
    phone(CX,570,1010,()=>{txt('Assistant',0,-385,34,{f:'sans',wt:650});ink([[-226,-350],[226,-350]],{w:3,a:.3});
      ['What am I working this week?','When is my next day off?','How many nights this month?'].forEach((s,i)=>{const e=back(P(b,16+i*.1,16.5+i*.1));at(0,-270+i*74,e,0,()=>{shape(rect(-198,-30,396,56,28),C.oat,{w:3});txt(s,0,8,24,{f:'sans',wt:500,j:.5})})});
      ink([[-226,205],[226,205]],{w:3,a:.3});shape(rect(-204,232,340,84,38),C.paper,{w:4});
      if(!snd){const n=ceil(Q1.length*k),s=Q1.slice(0,n),a=s.length>17?s.slice(0,17):s,c=s.length>17?s.slice(18):'';txt(a,-182,c?268:285,27,{f:'sans',al:'left',wt:520,j:.4});c&&txt(c,-182,300,27,{f:'sans',al:'left',wt:520,j:.4})}
      const pr=snd?.8:1+.12*(k>=1?pulse(b*2,3):0);shape(circ(180,274,34*pr),k>0?C.clay:C.oat,{w:4});ink([[180,290],[180,258]],{w:6,c:C.ivory});ink([[166,271],[180,257],[194,271]],{w:6,c:C.ivory});
      for(let r=0;r<3;r++)for(let c=0;c<9-r;c++){const kk=h1(floor(b*9)*3.3)*24|0,on=kk==r*9+c&&k<1;fill(rect(-212+c*47.5+r*22,338+r*48,40,40,8),on?C.clay:C.oat)}
    });
    if(!snd){const x=CX+182,y=mix(690,800,P(b,16,16.3));clawd(CX+330,1010-abs(sin(b*TAU))*24,15,{eyes:'open',look:-1,al:.9*abs(sin(b*PI*4)),ar:.3});}
    if(snd){const p=P(b,19,20),y=mix(860,790,eo(p)),x=mix(CX+40,CX+60,p);at(x,y,mix(.4,.8,back(p)),-.12*p,()=>{bubble(0,0,540,96,C.slate);txt(Q1,0,14,36,{f:'sans',c:C.ivory});clawd(0,-48,11,{al:1,ar:1,eyes:'wide',sx:1+.2*(1-p)})})}
  });if(b>19.4)speed(26,C.slate,b,{ang:-.12,w:10,L:700})}
// 5 ─ surfing the week
const DAYS=[['SUN','29',''],['MON','30','E'],['TUE','1','D'],['WED','2','D'],['THU','3','E'],['FRI','4','N'],['SAT','5','N']],HT=[720,820,700,790,640,760,860];
function s6(b){const t=b-20,land=[0,.7,1.3,1.9,2.5,3.1,3.8],bw=560;let i=0;while(i<6&&t>=land[i+1])i++;
  const i1=min(6,i+1),p=i==6?0:P(t,land[i],land[i1]),wx=k=>k*bw+bw/2,x=mix(wx(i),wx(i1),i==6?1:p),y=(i==6?HT[6]:mix(HT[i],HT[i1],p))-(i==6?0:sin(p*PI)*230);
  const zz=mix(.82,1.25,eio(P(t,3.3,3.95))),cy=mix(560,y-60,P(t,3.2,3.9)*.8+.1);
  cam(x+mix(230,0,P(t,2.8,3.8)),cy,zz,mix(-.03,.02,sin(t*2)),()=>{
    for(let k=-1;k<8;k++){const d=k==7?['SUN','6','N']:DAYS[(k+7)%7],X=k*bw,c=d[2]=='N'?C.navy:d[2]=='D'?C.gold:d[2]=='E'?C.clayL:C.ivory;
      fill(rect(X,-700,bw+2,2400),c,{off:0,hatch:d[2]=='N'?C.navyL:C.ivory,ha:.3,gap:30,hw:9,k});
      if(d[2]=='N'){for(let s=0;s<14;s++)fill(star(X+h1(s+k)*bw,h1(s*3+k)*520,10,4,4),C.cream);moon(X+390,240,80,{line:C.slate})}
      if(d[2]=='D')sun(X+400,230,66,b);if(d[2]=='E')shape(circ(X+400,330,85,85,PI,TAU),C.clay,{hatch:C.red});}
    for(let k=-1;k<8;k++){const d=k==7?['SUN','6','N']:DAYS[(k+7)%7],X=k*bw+45,Y=HT[(k+7)%7]+(k==i?18*Math.exp(-(t-land[i])*7):0);
      shape(rect(X,Y,bw-90,1500,18),k==6?C.clay:C.ivory,{hatch:k==6?C.clayD:C.oat,ha:.6,gap:20,w:9,k});shape(rect(X,Y,bw-90,56),C.slate,{w:4});
      txt(d[0],X+(bw-90)/2,Y+190,118,{wt:600,c:k==6?C.ivory:C.slate});txt(d[1],X+(bw-90)/2,Y+320,120,{f:'sans',wt:700,c:k==6?C.ivory:C.mid})}
    if(i<6)for(let s=1;s<4;s++){const pp=p-s*.07;if(pp>0){g.save();g.globalAlpha=.25/s;clawd(mix(wx(i),wx(i1),pp),mix(HT[i],HT[i1],pp)-sin(pp*PI)*230,20,{fillC:C.clay,hat:null,grid:0});g.restore()}}
    burst(wx(i),HT[i],P(t,land[i],land[i]+.5),9,C.slate,{r0:40,R:190,w:10});
    clawd(x,y,20,{rot:i%2==1&&i<6?p*TAU:sin(p*PI)*.25,sy:i==6?1-.3*Math.exp(-(t-3.8)*9):1+.12*sin(p*PI),sx:1,al:p>0&&p<1?1:0,ar:p>0&&p<1?1:0,run:i<6?b*2:null,look:1,eyes:i==6?'wide':'open'});
  });
  if(t<3.2){const o=eo(P(t,0,.35));at(CX,-90+o*200,1,-.015,()=>{bubble(0,0,760,112,C.slate);txt('What am I working Saturday?',0,16,50,{f:'sans',c:C.ivory})})}}
// 6 ─ through the trapdoor
function s7(b){const t=b-24;bg(C.slate);const cols=[C.clay,C.navyL,C.gold,C.navy,C.clayL,C.ivory];
  cam(CX,CY,1,t*.55,()=>{const v=t*2.9+ei(P(t,1,3))*5,n0=floor(v);for(let i=13;i>=0;i--){const id=n0+i,z=id-v+.12;if(z<.05)continue;const s=1/(z*1.05),w=640*s,h=440*s,r=id*.12;if(s>14)continue;
      at(CX,CY,1,r-n0*0,()=>{const c=cols[((id%6)+6)%6];{const X=s*1400;trace(rect(-X,-X,2*X,2*X));const hp=rect(-w/2,-h/2,w,h).reverse();hp.forEach((a,k)=>k?g.lineTo(a[0],a[1]):g.moveTo(a[0],a[1]));g.closePath();g.fillStyle=c;g.fill('evenodd')}
        for(let k=0;k<4;k++){const a=k*PI/2+PI/4;ink([[cos(a)*w*.72,sin(a)*h*.72*1.05],[cos(a)*w*2.4,sin(a)*h*2.4]],{w:4+s*2,k})}
        if(s<6)for(let k=0;k<6;k++){const a=k/6*TAU+id;txt(String(((id*5+k*7)%31+31)%31+1),cos(a)*w*.8,sin(a)*h*.85+20*s,58*s,{f:'sans',wt:700,c:c==C.navy||c==C.navyL?C.ivory:C.slate,j:.5})}
        ink(rect(-w/2,-h/2,w,h),{w:5+s*3,closed:true,k:id})})}});
  const o=P(t,2.2,3);if(o>0){g.save();g.globalAlpha=1;fill(circ(CX,CY,10+ei(o)*1400),C.navy,{off:0});g.restore()}
  clawd(CX+sin(t*5)*60,CY+130+cos(t*4)*40,mix(30,17,P(t,0,3)),{rot:t*3.6,eyes:'wide',al:.5+.5*sin(t*20),ar:.5-.5*sin(t*20),run:t*3,line:C.slate});
  speed(12,C.ivory,b,{ang:PI/2,w:7,L:300})}
// 7 ─ the painted night: ~1,900 brush strokes following a flow field
const VORT=[[1500,250,330,1],[620,330,230,-1],[1010,190,170,1],[200,170,150,1],[1830,600,170,-1]];
function flow(x,y){let vx=1,vy=.18*sin(x*.004);for(const[a,b,r,s]of VORT){const dx=x-a,dy=y-b,d=hypot(dx,dy)+1,k=2.6*Math.exp(-d*d/(r*r*1.1));vx+=-dy/d*k*s;vy+=dx/d*k*s}const l=hypot(vx,vy)||1;return[vx/l,vy/l]}
function s8(b){const t=b-27;bg('#18204A');const z=mix(1.5,1,eo(P(t,0,1.4)))+t*.012;
  cam(CX,CY,z,mix(.25,0,eo(P(t,0,1.4))),()=>{
  const pal=['#23306B','#2F4A8F','#4A6FB0','#6A9BCC','#93B9D9','#1B2553'],B0=B;g.lineCap='round';
  for(let i=0;i<1900;i++){const gx=(i%58)*37-90+h1(i)*37,gy=floor(i/58)*30-60+h1(i*2)*30;const ph=(b*.75+h1(i*5))%1;let[x,y]=[gx,gy],[vx,vy]=flow(x,y);x+=vx*(ph-.5)*95;y+=vy*(ph-.5)*95;
    let c=pal[floor(h1(i*7)*6)];for(const[a,bb,r]of VORT){const d=hypot(x-a,y-bb);if(d<r*.36)c=h1(i)>.45?C.gold:C.cream;else if(d<r*.6&&h1(i*3)>.55)c='#C9C98A'}
    g.globalAlpha=sin(ph*PI);g.strokeStyle=c;g.lineWidth=7+h1(i*9)*7;g.beginPath();g.moveTo(x,y);for(let s=0;s<3;s++){[vx,vy]=flow(x,y);x+=vx*19;y+=vy*19;g.lineTo(x,y)}g.stroke()}
  g.globalAlpha=1;moon(1500,250,118+pulse(b)*8,{c:C.cream,w:8});
  for(let k=0;k<3;k++){const o=[[-90,1200]];for(let x=-90;x<=2010;x+=70)o.push([x,850+k*70+sin(x*.0042+k*2.1)*(70-k*14)]);o.push([2010,1200]);shape(o,['#1C2C55','#16213F','#0F1730'][k],{hatch:'#4A6FB0',ha:.3,gap:20,ang:.2+k*.2,w:7,k})}
  // sleepy town
  for(let k=0;k<9;k++){const x=1050+k*88,h=60+h1(k*3)*80,y=905+sin(x*.0042+2.1)*45;shape(rect(x,y-h,72,h+90),'#22305F',{w:5});shape([[x-8,y-h],[x+36,y-h-44],[x+80,y-h]],'#16213F',{w:5});h1(k+2)>.35&&fill(rect(x+24,y-h+22,22,26),C.gold)}
  const e=P(t,.25,1),yy=mix(-200,905,ei(e));clawd(400,yy,27,{rot:e<1?(1-e)*7:0,sy:e<1?1.1:1-.35*Math.exp(-(t-1)*7)*cos((t-1)*16),line:C.slate,eyes:e<1?'wide':'happy',al:e<1?1:.2,ar:e<1?1:.9,look:1})});
  if(t>1)at(1210,565,back(P(t,1,1.5)),-.02,()=>{bubble(0,0,1010,250,C.ivory,{tail:-1});txt('Saturday, Dec 5: Night shift',0,-20,72,{wt:560});txt('19:00–07:00 at General',0,70,56,{f:'sans',c:C.clayD,wt:600})})}
// 8 ─ "How many nights this month?"  one art style per beat
function s9q(b){const t=b-32;bg(C.heather);hatchBG(C.ivory,.4);cam(CX,CY,1+t*.025,.02-t*.015,()=>{
  txt('How many',CX,400,230,{pop:k=>back(P(t,k*.04,.35+k*.04))});txt('nights',CX,640,300,{c:C.navyL,wt:620,pop:k=>back(P(t,.45+k*.05,.85+k*.05))});txt('this month?',CX,860,200,{pop:k=>back(P(t,.85+k*.03,1.15+k*.03))});
  clawd(1728,1020-abs(sin(b*PI))*60,15,{ar:1,al:0,eyes:'open',look:-1,rot:-.1});moon(170,220+sin(b*3)*20,95,{rot:-.5+sin(b*4)*.2})})}
const WORLDS=[
 {// graphite
  bg(){bg('#F6F4EE');hatchBG('#8b8b86',.35,22,5,-.9);hatchBG('#8b8b86',.2,30,5,.6);for(let i=0;i<7;i++){const x=i*330-120;ink([[x,880],[x+210,380+h1(i)*220],[x+420,880]],{w:8,c:'#555',k:i});ink([[x+210,390+h1(i)*220],[x+250,560],[x+230,700]],{w:4,c:'#777'})}ink([[-50,880],[2000,880]],{w:8,c:'#444'})},st:{fillC:'#E9E6DD',hat:'#444',line:'#333',grid:.4},m:'#fff',l:'#333',t:'#333'},
 {// blueprint
  bg(){bg('#1D4E9E');g.strokeStyle='rgba(255,255,255,.16)';g.lineWidth=2;g.beginPath();for(let x=0;x<W;x+=48){g.moveTo(x,0);g.lineTo(x,H)}for(let y=0;y<H;y+=48){g.moveTo(0,y);g.lineTo(W,y)}g.stroke();ink(circ(CX,520,400),{w:3,c:'#cfe0ff'});ink([[CX,60],[CX,1020]],{w:2,c:'#cfe0ff'});ink([[420,900],[1500,900]],{w:4,c:'#fff'});ink([[640,960],[1280,960]],{w:3,c:'#fff'});ink([[660,945],[640,960],[660,975]],{w:3,c:'#fff'});ink([[1260,945],[1280,960],[1260,975]],{w:3,c:'#fff'});txt('12 h 00',CX,1010,38,{f:'sans',c:'#fff'});txt('FIG. 2  19:00 → 07:00',330,130,40,{f:'sans',c:'#fff'})},st:{fillC:'#1D4E9E',hat:'#9fc0ff',line:'#fff',eyeC:'#fff',grid:.7},m:'#1D4E9E',l:'#fff',t:'#fff'},
 {// woodblock wave
  bg(b){bg('#EFE3C4');fill(circ(CX,420,330),'#D9583B',{hatch:'#EFE3C4',ha:.25});for(let k=0;k<4;k++){const o=[[-90,1200]];for(let x=-90;x<=2010;x+=45){const a=x*.011+k*1.7+b*2.2;o.push([x,760+k*85-pow(abs(sin(a*.5)),.55)*130])}o.push([2010,1200]);shape(o,['#8FB3BF','#3F6F93','#25507A','#1B3A5E'][k],{hatch:'#EFE3C4',ha:.4,gap:26,ang:-.3,w:8,k});for(let i=0;i<14;i++)fill(circ(i*150-(b*90+k*60)%150,745+k*88-h1(i+k)*50,13),'#F7F0DC')}},st:{},m:'#F7F0DC',l:C.slate,t:'#1B3A5E'},
 {// chalkboard
  bg(){bg('#24382F');for(let i=0;i<9;i++)fill(circ(h1(i)*W,h1(i*4)*H,260,90),'rgba(255,255,255,.035)');txt('19:00 + 12 h = 07:00',400,190,60,{f:'serif',c:'#dfe9e0',j:3});txt('Σ N(d)',300,520,130,{c:'#dfe9e0',j:3});txt('Dec 1 → 31',330,640,60,{c:'#F0C9B8',j:3});ink([[60,880],[1860,880]],{w:9,c:'#dfe9e0'});ink(circ(330,480,250,130),{w:6,c:'#F6E08A'})},st:{fillC:'#24382F',hat:'#EBA287',line:'#F0C9B8',eyeC:'#fff',grid:0},m:'#2F473C',l:'#F6E08A',t:'#dfe9e0'},
 {// comic halftone
  bg(b){bg('#F7D038');rays(CX,520,14,'#F29E38',b*.4);g.fillStyle='#D8362A';g.beginPath();for(let y=0;y<30;y++)for(let x=0;x<49;x++){const X=x*40+(y%2)*20,Y=y*38,r=16*clamp(hypot(X-CX,Y-520)/1100-.28);if(r>1){g.moveTo(X+r,Y);g.arc(X,Y,r,0,TAU)}}g.fill();shape(star(CX,540,560,400,13,b*.1),'#fff',{w:16})},st:{lw:.42},m:'#6FD0F5',l:C.slate,t:'#D8362A',out:C.slate},
 {// cave wall
  bg(){bg('#B98555');for(let i=0;i<30;i++)fill(circ(h1(i)*W,h1(i*3)*H,90+h1(i*7)*220,60+h1(i*5)*110),i%2?'rgba(90,50,25,.13)':'rgba(255,220,170,.12)');for(let i=0;i<5;i++){const x=170+i*85,y=300+h1(i)*90;at(x*1.2,y,.8,(h1(i)-.5),()=>{fill(circ(0,0,34,38),'#7A2E18');for(let k=0;k<5;k++)ink([[0,0],[cos(-2.6+k*.52)*82,sin(-2.6+k*.52)*82]],{w:15,c:'#7A2E18',k})})}
   for(let i=0;i<4;i++){const x=1330+i*140,y=700-i%2*60;ink([[x,y],[x,y+80],[x-30,y+140]],{w:11,c:'#3A1D10'});ink([[x,y+80],[x+34,y+140]],{w:11,c:'#3A1D10'});ink([[x-45,y+50],[x,y+25],[x+50,y-10]],{w:10,c:'#3A1D10'});fill(circ(x,y-20,19),'#3A1D10')}ink([[-50,890],[2000,880]],{w:16,c:'#3A1D10'})},st:{fillC:'#9A3B1E',hat:'#3A1D10',line:'#3A1D10',eyeC:'#F2D9B0',grid:0,lw:.4},m:'#F2D9B0',l:'#3A1D10',t:'#3A1D10'},
 {// paper cut-outs
  bg(b){const c=['#F4EAD5',C.fig,C.olive,C.sky,C.gold,C.navyL];c.forEach((k,i)=>fill(rect((i%3)*640,floor(i/3)*540,642,542),k,{off:0}));for(let i=0;i<9;i++){const x=(i%3)*640+320+(i%3==1?0:(i%3-1)*60),y=floor(i/3)*380+150,o=[];if(i==4)continue;for(let k=0;k<=60;k++){const a=k/60*TAU,r=(95+75*pow(abs(cos(a*2.5)),.6))*(1+.04*sin(b*9+i));o.push([x+cos(a+i)*r,y+sin(a+i)*r*1.1])}fill(o,[C.clay,C.ivory,C.navy,C.gold,'',C.cactus,C.fig,C.clay,C.ivory][i],{off:9})}fill(rect(560,120,800,860),C.ivory,{off:10})},st:{line:'rgba(0,0,0,0)',hat:null,grid:0},m:C.navy,l:'rgba(0,0,0,0)',t:C.navy,out:C.ivory},
 {// 8-bit
  px:1,bg(b){AMP=0;bg('#0B0B1E');g.fillStyle='#fff';for(let i=0;i<70;i++){const s=h1(i*3)>.7?12:8;g.fillRect(floor((h1(i)*W-(b*120*(1+i%3)))/12+3200)%160*12,floor(h1(i*2)*66)*12,s,s)}for(let x=0;x<27;x++){g.fillStyle=x%2?'#3FA34D':'#58C466';g.fillRect(x*72,880,72,24);g.fillStyle=x%2?'#8A4B2A':'#A65C36';g.fillRect(x*72,904,72,200)}for(let i=0;i<8;i++){g.fillStyle=C.gold;g.fillRect(84+i*60,84,36,36);g.fillStyle='#0B0B1E';g.fillRect(96+i*60,96,12,12)}},st:{line:'#0B0B1E',hat:null,grid:0,lw:.01},m:C.gold,l:'#0B0B1E',t:'#fff'}];
function s9(b){const i=min(7,floor(b-34)),f=b-34-i,o=WORLDS[i],z=1.16-.16*eo(P(f,0,.4));
  cam(CX,CY,z,(i%2?-1:1)*.035*(1-eo(P(f,0,.5))),()=>{o.bg(b);
    const hop=sin(P(f,0,.62)*PI)*170,my=mix(250,150,0),got=f>.3,y=880-hop,u=32;
    if(got)burst(CX,y-440,P(f,.3,.8),12,o.l=='rgba(0,0,0,0)'?C.clay:o.px?C.gold:o.l,{r0:140,R:330,w:14});
    if(o.px){g.fillStyle=C.gold;const mm=['0111100','1111000','1110000','1110000','1111000','0111110','0011100'];mm.forEach((r,j)=>[...r].forEach((v,k)=>+v&&g.fillRect(CX-84+k*24,(got?y-530:230)+j*24,24.6,24.6)))}
    else moon(CX,got?y-440:250,112,{c:o.m,line:o.l,rot:-.5+(got?0:sin(b*20)*.1)});
    clawd(CX,y,u,{al:1,ar:1,eyes:got?'happy':'wide',lookY:-1,sy:1+.1*sin(P(f,0,.62)*PI)-.12*sin(P(f,.62,1)*PI),...o.st});
    if(o.px){const u=48*back(P(f,0,.3));g.fillStyle='#fff';['01110','10001','10001','01110','10001','10001','01110'].forEach((r,j)=>[...r].forEach((v,k)=>+v&&g.fillRect(1590+(k-2.5)*u,540+(j-3.5)*u,u+.6,u+.6)))}
    else txt(String(i+1),1590,680,520*back(P(f,0,.3)),{c:o.t,wt:650,out:o.out,ow:26});
  });AMP=1}
function s9a(b){const t=b-42;bg(C.navy);rays(CX,700,16,'#26315C',b*.2);const e=back(P(t,0,.5));
  for(let i=0;i<8;i++){const a=PI+(i+.5)/8*PI+sin(b*2)*.05,p=back(P(t,i*.05,.4+i*.05));moon(CX+cos(a)*860*p,840+sin(a)*690*p+sin(b*TAU+i)*14,74,{rot:-.5+sin(b*3+i)*.3,c:C.cream})}
  txt('8 nights.',CX,590,235*e,{c:C.ivory,wt:560});floorLine(960,C.heather);clawd(CX,960-abs(sin(b*PI))*40,26,{al:.6+.4*sin(b*TAU),ar:.6-.4*sin(b*TAU),eyes:'shades',line:C.slate})}
// 9 ─ the swap: wind up, freeze, confirm
function s10(b,fz){const t=b-44;const boom=b>=52.5&&!fz;
  if(!boom){bg(C.navy);hatchBG(C.navyL,.5,30,10);for(let k=0;k<40;k++)fill(star(h1(k)*W,h1(k*2)*640,6+h1(k*3)*9,3,4),C.cream)
    const s=back(P(t,2.6,3.9));sun(CX+560,1010-s*40,190*s,b*.5);
    shape([[-90,900],[500,860],[1100,905],[2010,870],[2010,1200],[-90,1200]],'#16213F',{hatch:C.navyL,ha:.5});
    const a=-2+pow(t,1.75)*2.1,R=mix(220,430,P(t,.3,3)),hx=700,hy=720,mx=hx+cos(a)*R,my=hy-90+sin(a)*R*.62;
    for(let k=1;k<7;k++){const aa=a-k*.1*P(t,.5,3)*2;ink([[hx+cos(aa)*R,hy-90+sin(aa)*R*.62],[hx+cos(aa-.12)*R,hy-90+sin(aa-.12)*R*.62]],{w:44-k*6,c:C.cream,a:.32-k*.04,k})}
    ink([[hx+cos(a)*150,hy+sin(a)*20],[mx,my]],{w:9,c:C.ivory});clawd(hx,880,26,{rot:-cos(a)*.22,al:cos(a)<0?.8:.2,ar:cos(a)>0?.8:.2,look:cos(a),lookY:sin(a),eyes:t>2.5?'wide':'open',line:C.slate});moon(mx,my,112,{rot:a});
    if(!fz){const o=eo(P(t,0,.35));at(CX,-120+o*260,1,.01,()=>{bubble(0,0,1330,120,C.clay);txt('Switch Friday to a day shift, I swapped with Sam',0,17,54,{f:'sans',c:C.ivory,wt:550})})}
  }else{const p=P(b,52.5,54.5);bg(C.gold);rays(CX,560,20,'#F3DC93',b*.5);const s=elas(P(b,52.5,54));sun(CX,470,250*s,b*.7,{w:12,n:16});burst(CX,470,P(b,52.5,53.5),24,C.clay,{r0:300,R:1200,w:34});
    const m=P(b,52.5,53.3);if(m<1)moon(mix(700,2300,eo(m)),mix(500,-300,m),112*(1-m*.6),{rot:m*15});
    shape([[-90,930],[500,890],[1100,935],[2010,900],[2010,1200],[-90,1200]],C.olive,{hatch:C.cactus,ha:.5,gap:18,ang:1.2});
    clawd(CX,930-abs(sin(b*PI))*130,26,{al:1,ar:1,eyes:'happy'});txt('Fri, Dec 4:',355,300,118,{out:C.gold,ow:20,pop:k=>back(P(b,52.6+k*.02,53+k*.02))});txt('Day shift.',1575,300,118,{out:C.gold,ow:20,pop:k=>back(P(b,52.75+k*.02,53.15+k*.02))})}}
function s11(b){const B0=B;B=479;s10(47.95,1);B=B0;const t=b-48;g.save();g.globalAlpha=.8*P(t,0,.15);bg(C.ivory);g.restore();
  txt('Nothing changes until you say so.',CX,205,112,{wt:540,show:1,pop:k=>back(P(t,.25+k*.03,.5+k*.03))});
  const e=back(P(t,.05,.5)),pr=b>52.2&&b<52.42?1:0;at(CX,640,e*(1+t*.012),(1-e)*.3-.012,()=>{shape(rect(-560,-300,1120,600,46),C.ivory,{w:9});ink(rect(-548,-288,1120,600,46),{w:4,closed:true,a:.35,k:5});
    txt('Proposed change',-500,-215,42,{f:'sans',al:'left',c:C.mid,j:.6});txt('Fri, Dec 4',-500,-95,76,{al:'left',wt:600});
    const chip=(x,l,s,c,tc,st)=>{shape(rect(x,-155,84,84,16),c,{hatch:C.slate,ha:.12,w:5});txt(l,x+42,-92,60,{wt:650,c:tc});txt(s,x+108,-94,58,{f:'sans',al:'left',wt:560,c:st?C.mid:C.slate});if(st)ink([[x+100,-112],[x+265,-116]],{w:7,c:C.red,draw:eo(P(t,.9,1.3))})};
    chip(-110,'N','Night',C.navyL,C.ivory,1);ink([[182,-112],[242,-112]],{w:8,draw:P(t,1.2,1.4)});ink([[222,-132],[244,-112],[222,-92]],{w:8,draw:P(t,1.3,1.5)});chip(280,'D','Day',C.gold,C.slate,0);
    txt('Reason: swapped with Sam',-500,15,44,{f:'sans',al:'left',c:C.mid,j:.6});
    shape(rect(-500,95,480,130,34),C.oat,{w:6});txt('Cancel',-260,180,56,{f:'sans',wt:600});
    at(260,160,pr?.93:1+.03*pulse(b,3),0,()=>{shape(rect(-240,-65,480,130,34),C.clay,{hatch:C.clayD,w:pr?11:7,gap:16});txt('Confirm',0,20,60,{f:'sans',wt:650,c:C.ivory})})});
  // Clawd waits. Very patiently.
  clawd(330,960,24,{eyes:(t>1.4&&t<1.55)||(t>2.7&&t<2.85)?'blink':'open',look:t<1?1:t<2.2?0:1,legs:[0,0,0,t<3.6?-max(0,sin(b*TAU*1)):0],al:-.1,ar:.15});
  const p=eio(P(t,2.6,3.9)),fx=mix(2100,1330,p),fy=mix(1300,850,p)+(pr?-16:0);at(fx,fy,1,-.25,()=>{shape([[-26,0],[-22,-22],[0,-32],[22,-22],[26,0],[28,120],[95,130],[130,170],[130,420],[-100,420],[-104,220],[-150,150],[-118,126],[-28,190]],C.ivory,{w:8,hatch:C.oat,ha:.6});ink([[-14,-8],[0,-14],[14,-8]],{w:4,a:.6})});
  burst(1230,800,P(b,52.2,52.5),12,C.clay,{r0:80,R:300})}
// 10 ─ undo rewinds the film itself
function s12(b){const p=P(b,54.5,57),v=mix(54,14,pow(p,1.25));const save=B;B=floor(b*7);shot(v);B=save;g.save();g.globalAlpha=.30;bg(C.slate);g.restore();
  for(let i=0;i<7;i++){const y=((h1(i+floor(b*12))+b*.7)%1)*H;ink([[-40,y],[W+40,y+(h1(i)-.5)*40]],{w:4+h1(i*3+floor(b*12))*22,c:i%3?C.ivory:C.clay,a:.75,k:i})}
  at(CX,CY+20,1+.03*pulse(b),-.03,()=>{for(let k=0;k<2;k++)shape([[-560+k*130,-10],[-430+k*130,-90],[-430+k*130,70]],C.ivory,{w:8});txt('Undo?',-250,70,250,{al:'left',c:C.ivory,out:C.slate,ow:34,wt:600});});
  if(p>.42)txt('Also yes.',CX,800,190,{c:C.clay,out:C.ivory,ow:30,wt:600,pop:k=>back(P(p,.42+k*.015,.55+k*.015))})}
// 11 ─ Droste pull-out into the title
const RR=.23,RX=1235,RY=205,FX=RX/(1-RR),FY=RY/(1-RR);
function icon(x,y,s){at(x,y,s,0,()=>{shape(rect(-60,-60,120,120,28),C.gold,{hatch:C.goldD,w:5,gap:9});ink(rect(-38,-32,76,68,10),{w:5,closed:true});ink([[-38,-14],[38,-14]],{w:5});ink([[-18,-42],[-18,-24]],{w:5});ink([[18,-42],[18,-24]],{w:5});ink([[-12,-14],[-12,34]],{w:3});ink([[13,-14],[13,34]],{w:3});ink([[-38,10],[38,10]],{w:3});fill(circ(0,-2,7),C.slate);fill(moonP(26,22,8),C.ivory)})}
function plate(b,lv,title){const c=[C.ivory,C.gold,C.sky,C.clayL,C.cactus,C.heather][((lv%6)+6)%6];g.fillStyle=c;g.fillRect(-4,-4,W+8,H+8);hatchBG(lv==0?C.oat:C.ivory,lv==0?.5:.3,40,14);
  if(title>0){const T=(d)=>k=>back(P(title,d+k*.035,d+.5+k*.035));const e=T(0);icon(188,262,1.05*back(P(title,0,.5)));txt('Introducing',278,284,74,{al:'left',c:C.mid,wt:450,pop:T(.1),j:.6});
    txt('Shift Scheduler',120,465,135,{al:'left',wt:560,pop:T(.35),j:.6});txt('AI Assistant',120,645,172,{al:'left',wt:560,c:C.clay,pop:T(.75),j:.6});
    ink([[126,690],[480,700],[800,684],[1010,696]],{w:9,c:C.clay,draw:eo(P(title,1.2,1.8))});
    txt('Just ask. You confirm. Done.',124,790,56,{f:'sans',al:'left',wt:500,show:P(title,1.4,2.1),j:.5});if(title>2.2)txt('Powered by Claude',124,880,42,{f:'sans',al:'left',wt:500,c:C.mid,j:.5})}
  const w=W*RR,h=H*RR,cx=RX+w/2;ink([[-10,960],[W+10,960]],{w:7,k:4});shadow(cx,975,290,.14);
  const wink=title>4&&title<4.5;clawd(cx,960,31,{al:1.02,ar:1.02,eyes:title>3.6?'happy':'open',lookY:-1,sy:1-.05*pulse(b,4)});
  // forearms holding the phone
  for(const s of[-1,1])shape(rect(cx+s*216-31,RY+h*.62,62,300),C.clay,{hatch:C.clayD,w:5,k:s+3});
  shape(rect(RX-34,RY-20,w+68,h+40,34),C.slate,{w:6});
  for(const s of[-1,1])shape(rect(cx+s*(w/2+22)-24,RY+h*.55,48,62),C.clay,{hatch:C.clayD,w:5});
  for(let k=0;k<5;k++){const a=-PI*(k+.5)/5;fill(spark(cx+cos(a)*330,RY+110+sin(a)*230+30,20+12*pulse(b+k*.2,3),b*.6),lv%6==3?C.ivory:C.clay)}}
function s13(b){const d=4*(1-eio(P(b,57,59.6)));const zoom=pow(1/RR,d)*(1+.0);const base=floor(d);
  // draw visible levels, outermost first; level n is scaled RR^n about the fixed point
  for(let n=max(0,base-0);n<base+4;n++){const s=zoom*pow(RR,n);if(s*W<6)break;at(FX+0,FY,1,0,()=>{});g.save();g.translate(FX,FY);const o=q;q=pow(2,round(Math.log2(max(.02,s))));g.scale(s,s);g.translate(-FX,-FY);if(n>0){trace(rect(0,0,W,H));g.clip()}plate(b,n,n==0?max(0,b-59):9);g.restore();q=o}
  if(d>.15&&d<3.9)speed(6,C.slate,b,{w:5,L:200})}
function shot(b){b<5?s1(b):b<9?s2(b):b<12.7?s3(b):b<16?s4(b):b<20?s5(b):b<24?s6(b):b<27?s7(b):b<32?s8(b):b<34?s9q(b):b<42?s9(b):b<44?s9a(b):b<48?s10(b):b<52.5?s11(b):b<54.5?s10(b):b<57?s12(b):s13(b)}
const HITS=[[1,9],[5,16],[6,16],[7,16],[8,16],[13,26],[19,12],[23.8,24],[28,20],[32,10],[42,20],[48,26],[52.5,44],...[34,35,36,37,38,39,40,41].map(x=>[x,12])];
function film(b,t){let a=0;for(const[h,s]of HITS)if(b>=h&&b<h+1)a=max(a,s*Math.exp(-(b-h)*6));const f=floor(t*30);
  g.save();if(a>.5)at(CX,CY,1+a*.0022,(h1(f*3)-.5)*a*.0008,()=>{g.translate(-CX+(h1(f)-.5)*a*1.6,-CY+(h1(f+9)-.5)*a*1.6);shot(b)});else shot(b);g.restore();
  // single impact frames on the hardest cuts
  for(const h of[13,48,52.5])if(b>=h&&b<h+.068){g.save();g.globalCompositeOperation='difference';g.fillStyle='#fff';g.fillRect(0,0,W,H);g.restore()}}
