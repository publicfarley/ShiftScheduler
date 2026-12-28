// Synthesises the whole soundtrack (no samples). node audio.mjs out.wav
import fs from 'fs';
const SR=48000,BT=60/132,D=29.7,N=Math.floor(SR*D),mk=()=>[new Float32Array(N),new Float32Array(N)];
const mus=mk(),drm=mk(),sfx=mk(),snd=mk();let sd=7;const rnd=()=>(sd=(sd*16807)%2147483647)/2147483647*2-1;
const mf=m=>440*2**((m-69)/12),{sin,exp,PI,min,max,floor}=Math;
// fn(t,u) -> sample; b beat, len seconds
function put(bus,b,len,vol,pan,fn,rev=0){const i0=floor(b*BT*SR),n=floor(len*SR);for(let i=0;i<n&&i0+i<N;i++){if(i0+i<0)continue;const t=i/SR,v=fn(t,i/n)*vol*min(1,i/60)*min(1,(n-i)/200),l=v*min(1,1-pan),r=v*min(1,1+pan);bus[0][i0+i]+=l;bus[1][i0+i]+=r;if(rev){snd[0][i0+i]+=l*rev;snd[1][i0+i]+=r*rev}}}
const osc=(f,ty='sq',d=.5)=>{let p=0;return dt=>{p+=(typeof f=='function'?f(dt):f)/SR;p-=floor(p);
  if(ty=='sq'){const pw=d;let v=0;for(const h of[0])v=p<pw?1-pw:-pw;return v*1.4}if(ty=='tri')return 4*Math.abs(p-.5)-1;if(ty=='saw')return 2*p-1;return sin(p*2*PI)}};
const lp=c=>{let y=0,z=0;return(x,cc)=>{const a=1-exp(-2*PI*(cc??c)/SR);y+=a*(x-y);z+=a*(y-z);return z}};
const kick=(b,v=1)=>{let p=0;put(drm,b,.32,.85*v,0,t=>{p+=(48+170*exp(-t*38))/SR;return sin(p*2*PI)*exp(-t*9)+(t<.004?rnd()*.4:0)})};
const clap=(b,v=1)=>{const f=lp(6000),g=lp(900);put(drm,b,.22,.62*v,0,t=>{const n=rnd(),x=f(n)-g(n);return x*(exp(-t*22)+(t<.03?(t*100%1<.5?.8:0):0))},.25)};
const hat=(b,v=1,o=0)=>{let l=0;put(drm,b,o?.18:.05,.17*v,.25,t=>{const n=rnd(),x=n-l;l=n;return x*exp(-t*(o?16:70))})};
const note=(b,m,len,v,{ty='sq',d=.25,pan=0,rev=.2,dec=5,cut=5200,vib=0}={})=>{const f=mf(m),o=osc(vib?t=>f*(1+.006*sin(t*36)*min(1,t*5)):f,ty,d),L=lp(cut);put(mus,b,len*BT,v,pan,t=>L(o(t))*exp(-t*dec),rev)};
const bell=(b,m,v,pan=0)=>{const f=mf(m);put(mus,b,1.6,v,pan,t=>(sin(2*PI*f*t+1.6*exp(-t*7)*sin(2*PI*f*3.01*t))+.3*sin(4*PI*f*t))*exp(-t*3.6),.5)};
const pad=(b,ms,len,v)=>ms.forEach((m,i)=>{for(const de of[-.07,.07]){const o=osc(mf(m+de),'saw'),L=lp(1300);put(mus,b,len*BT,v,de*6,(t,u)=>L(o(t))*min(1,t*5)*min(1,(1-u)*6),.35)}});
const noise=(b,len,v,c0,c1,env,pan=0,rev=.2)=>{const L=lp(1),H=lp(1);put(sfx,b,len*BT,v,pan,(t,u)=>{const c=c0*(c1/c0)**u,n=rnd();return(L(n,c)-H(n,c*.35))*env(u)*2},rev)};
const whoosh=(b,len=.7,v=.8,pan=0)=>noise(b-len*.6,len,v,500,5000,u=>sin(PI*u)**2,pan);
const riser=(b,len,v=.5)=>{noise(b,len,v,300,9000,u=>u*u);const o=osc(t=>180*2**(t/(len*BT)*2.4),'saw'),L=lp(3000);put(sfx,b,len*BT,v*.2,0,(t,u)=>L(o(t))*u*u,.2)};
const boom=(b,v=1)=>{let p=0;put(sfx,b,1.9,v,0,t=>{p+=(34+70*exp(-t*9))/SR;return sin(p*2*PI)*exp(-t*2.4)},.2);noise(b,3,.7*v,7000,500,u=>exp(-u*7),0,.5)};
const slide=(b,len,f0,f1,v,ty='sq',pan=0)=>{const L=len*BT,o=osc(t=>f0*(f1/f0)**(t/L),ty,.25);put(sfx,b,L,v,pan,(t,u)=>o(t)*(1-u*.6),.2)};
const coin=(b,m,v=.2)=>{const a=osc(mf(m),'sq',.25),c=osc(mf(m+7),'sq',.25);put(sfx,b,.42,v,0,t=>(t<.06?a(t):c(t)*exp(-(t-.06)*8)),.25)};
const tick=(b,v=.2,f=2600)=>put(sfx,b,.03,v,0,t=>(sin(2*PI*f*t)+rnd()*.5)*exp(-t*190),.12);
// harmony
const CH={F:[53,57,60,64],G:[55,59,62,65],Em:[52,55,59,62],Am:[57,60,64,67],Dm:[50,57,60,65],C:[48,55,60,64],Bb:[58,62,65,69]};
const groove=(b0,b1,seq,{arp=1,k=1,bass=1,v=1}={})=>{for(let b=b0,i=0;b<b1-.01;b+=.5,i++){let c=seq[0][1];for(const[s,n]of seq)if(b>=s)c=n;const ch=CH[c];
  if(i%2==0){k&&kick(b,v);if((i/2)%2==1)clap(b,v);hat(b,.7*v)}else hat(b,1.2*v,1);hat(b+.25,.45*v);
  if(bass){let r=ch[0]-12;while(r>45)r-=12;for(const o of[0,.25])if(!(i%2==0&&o==0&&k))note(b+o,r+((i%4==3&&o)?12:0),.24,.34*v,{ty:'saw',d:.5,rev:0,dec:4,cut:750})
    note(b,r,.4,.2*v,{ty:'sin',rev:0,dec:3})}
  if(arp)for(let q=0;q<4;q++)note(b+q*.125,ch[(i*4+q)%4]+12+((i+q)%3==0?12:0),.12,.068*v,{pan:q%2?.4:-.4,dec:9})}
  seq.forEach(([s,n],i)=>pad(s,CH[n].map(x=>x+(x<55?12:0)),(seq[i+1]?.[0]??b1)-s,.05*v))};
const mel=(b,s,v=.15,o={})=>{for(const[dt,m,l]of s)note(b+dt,m,l,v,{d:.5,dec:2.2,vib:1,rev:.35,cut:4200,...o})};

// 1 pixel
slide(.15,.85,1900,420,.13,'tri');kick(1,.7);slide(1,.35,260,720,.2,'sq');slide(1.45,.5,800,330,.07,'tri');whoosh(2,.6,.6);
[60,64,67,71,72,76,79,83,84,88].forEach((m,i)=>note(2+i*.095,m,.2,.12,{pan:(i%2-.5)*.8,rev:.3}));kick(3,.8);[60,64,67,72].forEach(m=>note(3,m,1.1,.1,{dec:3,rev:.4}));coin(3.55,84,.08);riser(4,1,.5);
// 2 treadmill
[[5,'Dm'],[6,'F'],[7,'Bb'],[8,'G']].forEach(([b,c],i)=>{kick(b,1.1);clap(b,.8);CH[c].forEach(m=>{note(b,m,.6,.12,{ty:'saw',cut:2600,dec:4});note(b,m+12,.35,.09,{dec:6})});whoosh(b,.5,.5,i%2?.5:-.5);for(let q=0;q<8;q++){note(b+q/8,CH[c][q%4]+(q>3?24:12),.12,.06+i*.008,{pan:q%2?.4:-.4,dec:9});q%2==0&&hat(b+q/8,.8)}note(b+.5,CH[c][0]-12,.45,.35,{ty:'saw',cut:700,rev:0});kick(b+.5,.6)});
// 3 avalanche
boom(9,.35);for(let i=0;i<80;i++){const b=9+i/80*2.4;noise(b,.16,.36,2500,900+500*(i%4),u=>exp(-u*5),rnd()*.7,.1)}for(let b=9,i=0;b<11.2;b+=.5,i++){note(b,50-i,.45,.3,{ty:'saw',cut:800,dec:3});kick(b,.5)}
coin(11.35,79,.22);coin(11.75,84,.15);riser(11,2,.75);for(let i=0;i<14;i++)clap(12+i/14*.95,.25+i*.035);
// 4-6 groove
boom(13,.9);groove(13,24,[[13,'F'],[14.5,'G'],[16,'Em'],[18,'Am'],[20,'F'],[21,'G'],[22,'C'],[23,'Am']]);
mel(13,[[0,72,.5],[.5,76,.5],[1,79,.75],[1.75,77,.25],[2,76,.5],[2.5,74,.5]],.16);
for(let i=0;i<26;i++)tick(16.15+i/26*2.45,.22,2200+(i*397%900));slide(19,.6,500,1800,.14);whoosh(19.6,.9,1);
[0,.7,1.3,1.9,2.5,3.1,3.8].forEach((t,i)=>{slide(20+t,.32,300+i*60,700+i*110,.12);kick(20+t,.35)});mel(20,[[0,76,.5],[.7,77,.5],[1.3,79,.5],[1.9,81,.5],[2.5,83,.5],[3.1,84,.7]],.13);
boom(23.8,.6);
// tunnel
slide(24,3.4,1300,90,.16,'tri');slide(24,3.4,1306,60,.08);noise(24,3.3,.6,5000,300,u=>.4+.6*sin(PI*u*12)**2);for(let i=0;i<24;i++)note(24+i/8,84-i*1.5+(i%2?7:0),.12,.09,{pan:i%2?.6:-.6,dec:8,rev:.4});
// 7 painted night
boom(28,.55);pad(27,[50,57,65,69,76],2.6,.085);pad(29.5,[53,60,64,69,72],2.5,.085);[[27,81],[27.5,77],[28,76],[28.5,72],[29,69],[29.5,76],[30,79],[30.5,81],[31,84],[31.5,88]].forEach(([b,m],i)=>bell(b,m,.16,(i%2-.5)*.8));
[28,29,30,31].forEach((b,i)=>{kick(b,.65);i%2&&clap(b,.5);hat(b+.5,.9,1)});note(28,38,1.4,.34,{ty:'saw',cut:420,dec:1.5,rev:0});note(29.5,41,2.2,.34,{ty:'saw',cut:420,dec:1.2,rev:0});riser(31,1,.4);
// 8 worlds
groove(32,34,[[32,'Am'],[33,'G']],{arp:0});[69,72,76].forEach((m,i)=>note(32+i*.5,m,.5,.17,{d:.5,dec:4}));riser(33,1,.6);
groove(34,44,[[34,'F'],[36,'G'],[38,'Em'],[40,'Am'],[42,'F'],[43,'G']]);[72,74,76,77,79,81,83,84].forEach((m,i)=>{whoosh(34+i,.35,.55,i%2?.6:-.6);coin(34.32+i,m,.2);boom(34+i,.16)});
boom(42,.7);mel(42,[[0,84,.5],[.5,83,.25],[.75,84,.25],[1,86,1]],.17);[72,76,79].forEach(m=>note(42,m,1,.1,{dec:3}));
// 9 wind-up, freeze
for(let i=0,b=44;b<47.9;i++){whoosh(b+.3,.5,.45+i*.05,i%2?.7:-.7);b+=max(.24,.95-i*.09)}riser(44,4,.85);for(let b=44;b<48;b+=b<46?1:b<47?.5:.25)kick(b,.8);for(let b=44;b<48;b+=.25)note(b,45+floor((b-44)*2),.22,.24+.02*(b-44),{ty:'saw',cut:600+(b-44)*700,dec:4,rev:.1});for(let i=0;i<16;i++)clap(47+i/16,.2+i*.035);
boom(48,.95);for(let i=0;i<8;i++)tick(48.5+i*.5,.3,i%2?1500:2100);bell(49,76,.09);bell(50,79,.09);bell(51,83,.09);pad(48.6,[57,64,71],3.4,.03);tick(52.2,.7,900);put(sfx,52.2,.08,.5,0,t=>sin(2*PI*170*t)*exp(-t*50));
// confirm!
boom(52.5,1.2);groove(52.5,54.5,[[52.5,'F'],[53.5,'G']],{v:1.1});mel(52.5,[[0,84,.5],[.5,88,.5],[1,91,1]],.18);[72,77,81,84].forEach(m=>note(52.5,m,1.2,.1,{dec:2.5}));
// 11 pull-out + title
riser(57,2.4,.8);slide(57,2.5,200,1500,.09,'tri');for(let i=0;i<4;i++)whoosh(57.4+i*.55,.6,.7,i%2?.6:-.6);for(let i=0;i<20;i++)clap(58.2+i/20*1.3,.12+i*.025);
boom(59.5,1);groove(59.5,63.5,[[59.5,'F'],[60.5,'G'],[61.5,'Em'],[62.5,'Am']],{v:1.05});mel(59.5,[[0,76,.5],[.5,77,.5],[1,79,.75],[1.75,81,.25],[2,83,.5],[2.5,79,.5],[3,84,.5],[3.5,86,.5]],.18);
boom(63.5,.8);kick(63.5,1.1);[48,60,64,67,72,79].forEach((m,i)=>note(63.5,m,1.8,.13,{dec:1.8,rev:.6,pan:(i%2-.5)*.6}));mel(63.5,[[0,88,1.6]],.15);bell(63.5,84,.2);bell(63.75,91,.14);coin(64.1,96,.07);
// reverb send
for(let c=0;c<2;c++){const x=snd[c],out=new Float32Array(N);for(const d of[1557,1617,1491,1422,1277,1356]){const L=(d+c*23)*2,b=new Float32Array(L);let l=0;for(let i=0,j=0;i<N;i++){const y=b[j];l=y*.7+l*.3;b[j]=x[i]+l*.8;out[i]+=y*.16;if(++j==L)j=0}}for(const d of[225,556]){const L=(d+c*23)*2,b=new Float32Array(L);for(let i=0,j=0;i<N;i++){const y=b[j],v=out[i]+y*.5;b[j]=v;out[i]=y-v*.5;if(++j==L)j=0}}snd[c]=out}
// sidechain duck + sum
const out=mk(),i=b=>floor(b*BT*SR);for(let c=0;c<2;c++){let env=0;for(let k=0;k<N;k++){env=max(env*.99985,Math.abs(drm[0][k]));out[c][k]=(mus[c][k]*(1-.55*min(1,env))*1.25+drm[c][k]*.8+sfx[c][k]*.75+snd[c][k]*.7)}
  // undo: the soundtrack itself is played backwards, slowing like tape
  const a=i(54.5),z=i(57),src=out[c].slice();let p=i(54.3);for(let k=a;k<z;k++){const u=(k-a)/(z-a);p-=1.2+3.2*sin(PI*min(1,u*1.05));const q=max(0,floor(p));out[c][k]=src[q]*.85*min(1,(k-a)/300)*min(1,(z-k)/900)+sfx[c][k]*.4}
  for(let k=0;k<N;k++){out[c][k]=Math.tanh(out[c][k]*.95)*.93*min(1,(N-k)/(SR*.5))}}
const buf=Buffer.alloc(44+N*4);buf.write('RIFF',0);buf.writeUInt32LE(36+N*4,4);buf.write('WAVEfmt ',8);buf.writeUInt32LE(16,16);buf.writeUInt16LE(1,20);buf.writeUInt16LE(2,22);buf.writeUInt32LE(SR,24);buf.writeUInt32LE(SR*4,28);buf.writeUInt16LE(4,32);buf.writeUInt16LE(16,34);buf.write('data',36);buf.writeUInt32LE(N*4,40);
for(let k=0;k<N;k++)for(let c=0;c<2;c++)buf.writeInt16LE(max(-32767,min(32767,out[c][k]*32767))|0,44+k*4+c*2);fs.writeFileSync(process.argv[2],buf);
