// Hand-drawn canvas engine: every line is a wobbling ink ribbon, re-inked ~10x a second ("boil").
const W=1920,H=1080,BPM=132,BEAT=60/BPM,FPS=30,DUR=29.7;
const C={ivory:'#FAF9F5',paper:'#F3EFE4',oat:'#E3DACC',slate:'#141413',mid:'#5E5D59',clay:'#D97757',clayD:'#B5563A',clayL:'#EBA287',olive:'#788C5D',sky:'#6A9BCC',cactus:'#BCD1CA',heather:'#CBCADB',fig:'#C46686',gold:'#E6C35E',goldD:'#C9A23A',navy:'#1E2747',navyL:'#3B4C82',cream:'#FFF3C4',red:'#C8452E'};
let g,B=0,q=1,AMP=1;
const PI=Math.PI,TAU=PI*2,{sin,cos,abs,floor,min,max,pow,hypot,atan2,round,sqrt}=Math;
const clamp=(x,a=0,b=1)=>x<a?a:x>b?b:x, P=(x,a,b)=>clamp((x-a)/(b-a)), mix=(a,b,t)=>a+(b-a)*t;
const eo=t=>1-pow(1-t,3), ei=t=>t*t*t, eio=t=>t<.5?4*t*t*t:1-pow(-2*t+2,3)/2;
const back=t=>t<=0?0:t>=1?1:1+2.70158*pow(t-1,3)+1.70158*pow(t-1,2);
const elas=t=>t<=0?0:t>=1?1:pow(2,-10*t)*sin((t*10-.75)*TAU/3)+1;
const h1=n=>{const s=sin(n*127.1+311.7)*43758.5453;return s-floor(s)};
const h2=(a,b)=>h1(a*1.37+b*57.31+.123);
function n2(x,y){const i=floor(x),j=floor(y);let u=x-i,v=y-j;u=u*u*(3-2*u);v=v*v*(3-2*v);
  return mix(mix(h2(i,j),h2(i+1,j),u),mix(h2(i,j+1),h2(i+1,j+1),u),v)*2-1}
const wob=(x,y,k=0)=>{const f=.021*q,a=2.6*AMP/q;return[x+n2(x*f+B*13.7+k,y*f+k*3.1)*a,y+n2(x*f+k*5.3+40,y*f+B*9.1+70)*a]};
const poly=(...p)=>p;
const rect=(x,y,w,h,r=0)=>{if(!r)return[[x,y],[x+w,y],[x+w,y+h],[x,y+h]];const o=[];
  [[x+w-r,y+r,-PI/2],[x+w-r,y+h-r,0],[x+r,y+h-r,PI/2],[x+r,y+r,PI]].forEach(([a,b,s])=>{for(let i=0;i<=6;i++){const t=s+i/6*PI/2;o.push([a+cos(t)*r,b+sin(t)*r])}});return o};
const circ=(x,y,r,ry=r,a0=0,a1=TAU)=>{const n=max(10,min(60,r*q*.35|0)+8),o=[];for(let i=0;i<=n;i++){const a=a0+(a1-a0)*i/n;o.push([x+cos(a)*r,y+sin(a)*ry])}return o};
const star=(x,y,R,r,n,rot=0)=>{const o=[];for(let i=0;i<n*2;i++){const a=rot-PI/2+i*PI/n,k=i%2?r:R;o.push([x+cos(a)*k,y+sin(a)*k])}return o};
const spark=(x,y,R,rot=0)=>{const o=[];for(let i=0;i<32;i++){const a=i/32*TAU,k=R*(.24+.76*pow(abs(cos(a*2)),2.6));o.push([x+cos(a+rot-PI/2)*k,y+sin(a+rot-PI/2)*k])}return o};
const moonP=(x,y,r,rot=-.5)=>{const o=[];for(let i=0;i<=26;i++){const a=.75+i/26*(TAU-1.5);o.push([cos(a)*r,sin(a)*r])}
  const e=o[26],s=o[0],ox=r*.55,R=hypot(s[0]-ox,s[1]),a0=atan2(e[1],e[0]-ox),a1=atan2(s[1],s[0]-ox);const A0=a0<0?a0+TAU:a0;for(let i=1;i<16;i++){const a=mix(A0,a1,i/16);o.push([ox+cos(a)*R,sin(a)*R])}
  return o.map(([a,b])=>[x+a*cos(rot)-b*sin(rot),y+a*sin(rot)+b*cos(rot)])};
function resamp(p,closed){const st=15/q,o=[],n=p.length;for(let i=0;i<(closed?n:n-1);i++){const a=p[i],b=p[(i+1)%n],d=hypot(b[0]-a[0],b[1]-a[1]),m=max(1,min(200,round(d/st)));for(let k=0;k<m;k++)o.push([mix(a[0],b[0],k/m),mix(a[1],b[1],k/m)])}
  o.push(closed?p[0]:p[n-1]);return o}
function trace(p){g.beginPath();p.forEach((a,i)=>i?g.lineTo(a[0],a[1]):g.moveTo(a[0],a[1]))}
// ink ribbon; draw 0..1 reveals the stroke as if being drawn
function ink(p,{w=6,c=C.slate,closed=false,k=0,draw=1,a=1}={}){
  let r=resamp(p,closed);if(draw<1)r=r.slice(0,max(2,ceil(r.length*draw)));if(r.length<2)return;
  r=r.map(([x,y])=>wob(x,y,k));const L=[],R=[],n=r.length;
  for(let i=0;i<n;i++){const u=r[max(0,i-1)],v=r[min(n-1,i+1)],dx=v[0]-u[0],dy=v[1]-u[1],d=hypot(dx,dy)||1;
    let ww=w/2*(.8+.42*n2(i*.23+k*9,B*3.3+k));if(!closed)ww*=.45+.55*min(1,min(i,n-1-i)/2.5);
    L.push([r[i][0]-dy/d*ww,r[i][1]+dx/d*ww]);R.push([r[i][0]+dy/d*ww,r[i][1]-dx/d*ww])}
  g.save();g.globalAlpha*=a;g.fillStyle=c;trace(L.concat(R.reverse()));g.fill();
  if(closed){g.beginPath();g.arc(r[0][0],r[0][1],w*.45,0,TAU);g.fill()}g.restore()}
const ceil=Math.ceil;
function fill(p,c,{hatch,ang=-.8,gap=13,hw=4,ha=.35,k=1,off=2}={}){
  const r=resamp(p,true).map(([x,y])=>wob(x+off/q,y+off/q,k));g.save();g.fillStyle=c;trace(r);g.closePath();g.fill();
  if(hatch){g.clip();let x0=1e9,y0=1e9,x1=-1e9,y1=-1e9;for(const[a,b]of p){x0=min(x0,a);y0=min(y0,b);x1=max(x1,a);y1=max(y1,b)}
    const cx=(x0+x1)/2,cy=(y0+y1)/2,R=hypot(x1-x0,y1-y0)/2,ca=cos(ang),sa=sin(ang);g.strokeStyle=hatch;g.globalAlpha*=ha;g.lineWidth=hw;g.lineCap='round';g.beginPath();
    let i=0;for(let d=-R;d<R;d+=gap){i++;const j=(h2(i,B+k)-.5)*gap*.8,j2=(h2(i+99,B+k)-.5)*gap*.8,l=R*(.75+.25*h2(i,3));
      g.moveTo(cx+ca*-l-sa*(d+j),cy+sa*-l+ca*(d+j));g.lineTo(cx+ca*l-sa*(d+j2),cy+sa*l+ca*(d+j2))}g.stroke()}
  g.restore()}
function shape(p,c,o={}){fill(p,c,o);ink(p,{w:o.w??6,c:o.line??C.slate,closed:true,k:o.k??0})}
const FF={serif:'Georgia,"Times New Roman",serif',sans:'"Helvetica Neue",Helvetica,Arial,sans-serif'};
// Georgia draws weights over 500 in its wide bold, so shrink those a little to keep lines clear of the art.
const font=(size,f,wt)=>`${wt} ${f=='serif'&&wt>500?size*.9:size}px ${FF[f]}`;
function txt(s,x,y,size,{f='serif',wt=500,c=C.slate,al='center',j=1,show=1,out=null,ow=10,pop=null}={}){
  g.save();g.font=`${font(size,f,wt)}`;g.textAlign='left';g.textBaseline='alphabetic';const full=g.measureText(s).width,x0=al=='center'?x-full/2:al=='right'?x-full:x;
  const n=ceil(s.length*show);
  for(let pass=out?0:1;pass<2;pass++)for(let i=0;i<n;i++){if(s[i]==' ')continue;const px=x0+g.measureText(s.slice(0,i+1)).width-g.measureText(s[i]).width;const cw=g.measureText(s[i]).width;
    const e=pop?pop(i):1;if(e<=0)continue;
    g.save();g.translate(px+cw/2+(h2(i,B)-.5)*size*.016*j,y+(h2(i+50,B)-.5)*size*.02*j);g.rotate((h2(i+9,B)-.5)*.03*j);g.translate(0,-size*.3);g.scale(e,e);g.translate(-cw/2,size*.3);
    if(!pass){g.lineJoin='round';g.strokeStyle=out;g.lineWidth=ow;g.strokeText(s[i],0,0)}else{g.fillStyle=c;g.fillText(s[i],0,0)}g.restore()}
  g.restore();return full}
const tw=(s,size,f='serif',wt=500)=>{g.font=`${font(size,f,wt)}`;return g.measureText(s).width};
function at(x,y,s,rot,fn,sy=s){g.save();g.translate(x,y);g.rotate(rot);g.scale(s,sy);const o=q;q=pow(2,round(Math.log2(max(1e-4,q*max(abs(s),abs(sy))))));fn();q=o;g.restore()}
const cam=(cx,cy,s,rot,fn)=>at(W/2,H/2,s,rot,()=>{g.translate(-cx,-cy);fn()});
const bg=c=>{g.fillStyle=c;g.fillRect(-W*2,-H*2,W*5,H*5)};
function hatchBG(c,ha=.25,gap=34,hw=12,ang=-.6){fill(rect(-60,-60,W+120,H+120),'rgba(0,0,0,0)',{hatch:c,ha,gap,hw,ang})}
function rays(x,y,n,c,rot,R=2400){g.fillStyle=c;for(let i=0;i<n;i++){const a=rot+i/n*TAU,d=PI/n*.55;trace([wob(x,y),wob(x+cos(a-d)*R,y+sin(a-d)*R,i),wob(x+cos(a+d)*R,y+sin(a+d)*R,i+5)]);g.fill()}}
function speed(n,c,t,{ang=0,w=8,L=500}={}){at(W/2,H/2,1,ang,()=>{for(let i=0;i<n;i++){const y=(h1(i*3.3+floor(t*9))-.5)*1500,x=(h1(i*7.7+floor(t*9)*2)-.5)*2300,l=L*(.4+h1(i));ink([[x-l/2,y],[x+l/2,y]],{w:w*(.4+h1(i*5)),c,k:i})}})}
function burst(x,y,p,n,c,{r0=60,R=420,w=14}={}){if(p<=0||p>=1)return;const e=eo(p);for(let i=0;i<n;i++){const a=i/n*TAU+h1(i)*.25,k=.7+.5*h1(i*3);ink([[x+cos(a)*mix(r0,R*k,ei(p)),y+sin(a)*mix(r0,R*k,ei(p))],[x+cos(a)*mix(r0,R*k,e),y+sin(a)*mix(r0,R*k,e)]],{w:w*(1-p*.7),c,k:i})}}
// Clawd, on the pixel grid of the Claude Code terminal sprite: 16x10 units, origin at the feet.
function clawd(x,y,u,{sx=1,sy=1,rot=0,al=0,ar=0,run=null,legs=null,eyes='open',look=0,lookY=0,fillC=C.clay,hat=C.clayD,line=C.slate,lw=null,eyeC=C.slate,grid=.16,parts=null}={}){
  at(x,y,u*sx,rot,()=>{const AL=-6-al*4,AR=-6-ar*4,l=[0,0,0,0].map((_,i)=>legs?legs[i]:run==null?0:-max(0,sin(run*TAU+(i%2)*PI))*1.3);
    const lx=[-5,-3,2,4],p=[[-6,-10],[6,-10],[6,AR],[8,AR],[8,AR+2],[6,AR+2],[6,-2]];
    for(let i=3;i>=0;i--)p.push([lx[i]+1,-2],[lx[i]+1,l[i]],[lx[i],l[i]],[lx[i],-2]);p.push([-6,-2],[-6,AL+2],[-8,AL+2],[-8,AL],[-6,AL]);
    const Lw=lw??max(.3,5/u);
    if(fillC)fill(p,fillC,{hatch:hat,gap:.62,hw:.2,ha:.3,k:2,off:3});
    if(grid&&fillC){g.save();g.globalAlpha*=grid;g.strokeStyle=C.clayD;g.lineWidth=.07;g.beginPath();for(let i=-5;i<6;i++){g.moveTo(i,-10);g.lineTo(i,-2)}for(let j=-9;j<-2;j++){g.moveTo(-6,j);g.lineTo(6,j)}g.stroke();
      if(fillC==C.clay){g.globalAlpha=.5*g.globalAlpha/grid;g.fillStyle=C.clayL;g.fillRect(-5.5,-9.6,3,.6)}g.restore()}
    ink(p,{w:Lw,c:line,closed:true,k:3});
    for(const s of[-1,1]){const ex=s*3.5+look*.8,ey=-7+lookY*.6;
      if(eyes=='open')fill(rect(ex-.5,ey-1,1,2),eyeC,{off:0});
      else if(eyes=='wide'){fill(rect(ex-.95,ey-1.5,1.9,3),C.ivory,{off:0});ink(rect(ex-.95,ey-1.5,1.9,3),{w:.22,c:eyeC,closed:true});fill(rect(ex-.45+look*.3,ey-.6,.9,1.3),eyeC,{off:0})}
      else if(eyes=='blink')ink([[ex-.8,ey+.3],[ex+.8,ey+.3]],{w:.45,c:eyeC});
      else if(eyes=='happy')ink([[ex-1,ey+.6],[ex,ey-.6],[ex+1,ey+.6]],{w:.5,c:eyeC});
      else if(eyes=='x'){ink([[ex-.8,ey-.8],[ex+.8,ey+.8]],{w:.45,c:eyeC});ink([[ex+.8,ey-.8],[ex-.8,ey+.8]],{w:.45,c:eyeC})}
      else if(eyes=='shades')fill(rect(ex-1.9,ey-1,3.8,2),C.slate,{off:0})}
    if(eyes=='shades')ink([[-6,-7.8],[6,-7.8]],{w:.5});
    parts&&parts()},u*sy)}
const shadow=(x,y,r,a=.18)=>{g.save();g.globalAlpha*=a;fill(circ(x,y,r,r*.14),C.slate,{off:0});g.restore()};
function sun(x,y,r,t,{c=C.gold,line=C.slate,w=8,n=12}={}){for(let i=0;i<n;i++){const a=t+i/n*TAU,e=i%2?.35:.22;ink([[x+cos(a)*r*1.22,y+sin(a)*r*1.22],[x+cos(a)*r*(1.36+e),y+sin(a)*r*(1.36+e)]],{w:w*1.5,c:line,k:i})}shape(circ(x,y,r),c,{hatch:C.goldD,w,line,gap:max(8,r*.09),hw:max(3,r*.035)})}
const moon=(x,y,r,{rot=-.5,c=C.cream,w=8,line=C.slate}={})=>shape(moonP(x,y,r,rot),c,{hatch:C.gold,w,line,gap:max(7,r*.1),hw:max(2,r*.035)});
function bubble(x,y,w,h,c,{tail=1,line=C.slate,lw=7,r=46}={}){const p=rect(x-w/2,y-h/2,w,h,min(r,h/2)),i=tail>0?13:20;const bx=tail>0?x+w/2-80:x-w/2+80;
  const o=[];for(const v of p){o.push(v)}const t=[[bx+22,y+h/2],[bx+tail*48,y+h/2+44],[bx-22,y+h/2]];if(tail)o.splice(14,0,...(tail>0?t:t));shape(o,c,{w:lw,line,k:7})}
// December 2026 (Dec 1 is a Tuesday)
const NIGHT=[4,5,6,12,13,19,20,27],DAY=[1,2,9,10,15,16,23,29],EVE=[3,8,17,24,30];
const kind=d=>NIGHT.includes(d)?'N':DAY.includes(d)?'D':EVE.includes(d)?'E':'';
const KC={N:C.navyL,D:C.gold,E:C.clayL};
function calendar(x,y,w,h,{pop=1e9,line=C.slate,lw=5,cells=null}={}){const cw=w/7,ch=h/5;
  for(let r=0;r<5;r++)for(let c=0;c<7;c++){const d=r*7+c-1;if(d<1||d>31)continue;const cx=x+c*cw,cy=y+r*ch,k=kind(d);
    if(k&&d<=pop){fill(rect(cx+5,cy+5,cw-10,ch-10),KC[k],{hatch:C.slate,ha:.12,gap:14,hw:3,k:d})}
    txt(String(d),cx+cw*.2,cy+ch*.3,ch*.2,{f:'sans',wt:600,c:k=='N'&&d<=pop?C.ivory:line});if(k&&d<=pop)txt(k,cx+cw*.55,cy+ch*.75,ch*.46,{f:'serif',wt:600,c:k=='N'?C.ivory:C.slate})}
  for(let c=0;c<8;c++)ink([[x+c*cw,y],[x+c*cw,y+h]],{w:lw,c:line,k:c});for(let r=0;r<6;r++)ink([[x,y+r*ch],[x+w,y+r*ch]],{w:lw,c:line,k:r+9})}
