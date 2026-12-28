// node render.mjs <outDir> [scale] [workers] [frame,frame,... | all]
import http from 'http';import fs from 'fs';import path from 'path';import os from 'os';import{spawn}from'child_process';
const[,,out,scale='2',workers='5',which='all']=process.argv,dir=import.meta.dirname,N=Math.floor(29.7*30);
const chrome=process.env.CHROME||fs.globSync(os.homedir()+'/Library/Caches/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell')[0];
fs.mkdirSync(out,{recursive:true});const queue=which=='all'?[...Array(N).keys()]:which.split(',').map(Number);const total=queue.length;let done=0,kids=[];const t0=Date.now();
const finish=c=>{kids.forEach(k=>k.kill());server.close();process.exit(c)};
const server=http.createServer(async(q,r)=>{const u=q.url.split('?')[0];
 if(q.method=='POST'){const b=[];for await(const c of q)b.push(c);const d=Buffer.concat(b);if(u=='/err'){console.error('PAGE ERROR',d.toString());return finish(1)}
  fs.writeFileSync(path.join(out,u.split('/').pop().padStart(4,'0')+'.jpg'),d);r.end();if(++done%150==0)console.log(done,'/',total,((Date.now()-t0)/1000).toFixed(0)+'s');if(done==total){console.log('ok',total,((Date.now()-t0)/1000).toFixed(0)+'s');finish(0)}return}
 if(u=='/next')return r.end(queue.length?String(queue.shift()):'done');
 if(u.startsWith('/font/'))return r.end(fs.readFileSync(`/Applications/Claude.app/Contents/Resources/fonts/${path.basename(u)}-Variable-25x258.ttf`));
 const f=path.join(dir,u=='/'?'index.html':path.basename(u));if(!fs.existsSync(f)){r.statusCode=404;return r.end()}r.setHeader('content-type',f.endsWith('js')?'text/javascript':'text/html');r.end(fs.readFileSync(f))});
server.listen(0,'127.0.0.1',()=>{const p=server.address().port;for(let i=0;i<Math.min(+workers,total);i++)kids.push(spawn(chrome,['--headless','--no-first-run','--remote-debugging-port=0',`--user-data-dir=${fs.mkdtempSync(os.tmpdir()+'/clawd-')}`,`http://127.0.0.1:${p}/?frames=1&s=${scale}`],{stdio:'ignore'}))});
