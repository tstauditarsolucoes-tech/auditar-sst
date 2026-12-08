// Composition root for the new SST native API. No deployment side effects.
// A protected preview must supply a least-privilege pool, jose and platform IP.
import {createNativeRouter} from './native-router.mjs';
import {createSstDatabase,createLoginLimiter} from './native-infrastructure.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
export function createNativeRuntime({env,pool,jose,trustedClientIp,fetcher}){
 if(env.SST_NATIVE_ENABLED!=='true'||env.SST_ENVIRONMENT!=='homologacao')throw new Error('native homologation disabled');
 const {transaction}=createSstDatabase(pool);
 const auth=createNeonAuthAdapter({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,
  issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,
  algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose,fetcher});
 const limitLogin=createLoginLimiter({transaction,secret:env.SST_LOGIN_LIMIT_SECRET,trustedClientIp});
 return createNativeRouter({...auth,transaction,limitLogin,syncEpoch:env.SST_SYNC_EPOCH});
}
