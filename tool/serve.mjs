import {createServer} from 'node:http';
import {spawn} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {extname,resolve,sep} from 'node:path';
import {createGmail} from './gmail.mjs';
import {createLocalCoach} from './local-coach.mjs';
const root=resolve('build/web');
const address='http://127.0.0.1:4173/';
const openOnStart=process.platform==='win32' && process.argv.includes('--open');

function openBrowser() {
  const browser=spawn('rundll32.exe',['url.dll,FileProtocolHandler',address],{
    windowsHide:true,stdio:'ignore',
  });
  browser.on('error',()=>console.log('Open '+address+' in your browser.'));
  browser.unref();
}

async function previewIsRunning() {
  try {
    const response=await fetch(address,{
      method:'HEAD',redirect:'error',signal:AbortSignal.timeout(1500),
    });
    return response.ok && response.headers.get('X-CareerOS-Preview')==='1';
  } catch { return false; }
}

if (openOnStart && await previewIsRunning()) {
  openBrowser();
} else {
  await serve();
}

async function serve() {
  const gmail=await createGmail();
  const localCoachEnabled=process.env.CAREEROS_LOCAL_COACH==='1';
  const localCoach=createLocalCoach({enabled:localCoachEnabled});
  const types={
    '.js':'text/javascript','.json':'application/json','.html':'text/html',
    '.wasm':'application/wasm','.png':'image/png','.css':'text/css','.ttf':'font/ttf',
  };
  const server=createServer(async(req,res)=>{
    try {
      const url=new URL(req.url,address);
      if(await gmail.route(req,res,url))return;
      if(await localCoach.route(req,res,url))return;
      const pathname=decodeURIComponent(url.pathname);
      const path=resolve(root,'.'+(pathname==='/'?'/index.html':pathname));
      if(!path.startsWith(root+sep)) throw Error();
      const data=await readFile(path);
      res.writeHead(200,{
        'Content-Type':types[extname(path)]??'application/octet-stream',
        'Cache-Control':'no-cache',
        ...(localCoachEnabled?{'X-Frame-Options':'DENY'}:{}),
        'X-CareerOS-Preview':'1',
      });
      res.end(req.method==='HEAD'?undefined:data);
    } catch {res.writeHead(404);res.end();}
  });
  server.on('error',async error=>{
    if (error.code==='EADDRINUSE' && openOnStart && await previewIsRunning()) {
      openBrowser();
      return;
    }
    console.error(error.code==='EADDRINUSE'
      ? 'Port 4173 is already in use. Close the existing service before starting CareerOS.'
      : 'CareerOS could not start. '+(error.code??error.message));
    process.exitCode=1;
  });
  server.listen(4173,'127.0.0.1',()=>{
    console.log('CareerOS: '+address+' (keep this window open)');
    if (openOnStart) openBrowser();
  });
}
