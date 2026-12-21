// Fly.io hosting config for the existing native API: homologation only, fail closed.
import {selfHostOrigin} from './self-host-http.mjs';
import {postgresOptions} from './native-hosting.mjs';
const appPattern=/^[a-z0-9-]{2,63}$/;
export function flyConfig(env){
 if(env.SST_FLY_ENABLED!=='true')throw Error('fly_disabled');
 if(env.SST_ENVIRONMENT!=='homologacao')throw Error('environment_not_supported');
 if(env.SST_NATIVE_ENABLED!=='true')throw Error('native_disabled');
 if(env.VERCEL||env.VERCEL_ENV)throw Error('platform_conflict');
 const appName=env.FLY_APP_NAME;
 if(typeof appName!=='string'||!appPattern.test(appName)||appName!==env.SST_FLY_APP)throw Error('invalid_app');
 const origin=selfHostOrigin(env.SST_AUTH_ORIGIN);
 if(origin.host!==`${appName}.fly.dev`)throw Error('origin_mismatch');
 const rawPort=env.PORT??'8080';
 const port=/^\d{1,5}$/.test(rawPort)?Number(rawPort):NaN;
 if(!Number.isSafeInteger(port)||port<1024||port>65535)throw Error('invalid_port');
 return {environment:'homologacao',appName,origin,host:'0.0.0.0',port,db:postgresOptions(env.SST_DATABASE_URL)};
}
