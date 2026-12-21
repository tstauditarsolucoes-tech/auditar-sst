import pg from 'pg';
import * as jose from 'jose';
import {startFlyServer} from './fly-server.mjs';
try {
 const app=await startFlyServer({env:process.env,Pool:pg.Pool,jose,siteRoot:'/app/site',downloadRoot:'/app/download'});
 console.log('Auditar SST: homologação no Fly iniciada.');
 let closing=false;
 async function close(){if(closing)return;closing=true;try{await app.close();}catch{process.exitCode=1;}}
 process.once('SIGTERM',close);process.once('SIGINT',close);
}catch{
 console.error('Auditar SST: inicialização bloqueada. Confira configuração, pacotes e preflight do banco.');
 process.exitCode=1;
}
