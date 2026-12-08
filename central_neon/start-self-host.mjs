import pg from 'pg';
import * as jose from 'jose';
import {startSelfHost} from './self-host-server.mjs';
try {
 const app=await startSelfHost({env:process.env,Pool:pg.Pool,jose});
 console.log('Auditar SST: HTTPS de homologação iniciado.');
 let closing=false;
 async function close(){if(closing)return;closing=true;try{await app.close();}catch{process.exitCode=1;}}
 process.once('SIGTERM',close);process.once('SIGINT',close);
}catch{
 console.error('Auditar SST: inicialização bloqueada. Confira configuração TLS, ambiente e preflight do banco.');
 process.exitCode=1;
}
