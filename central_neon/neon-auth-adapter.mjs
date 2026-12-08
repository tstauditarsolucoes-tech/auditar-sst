// Native sign-in for managed Better Auth. Never persist provider cookies/password.
// JWT verification uses the injected jose library, not unverified claims.
const jwt=/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
const validToken=t=>typeof t==='string'&&t.length<=8192&&jwt.test(t);
function secureUrl(value){
 const u=new URL(value);
 if(u.protocol!=='https:'||u.username||u.password||u.search||u.hash)throw new TypeError('invalid auth URL');
 return u;
}
async function jsonLimited(res){
 const reader=res.body?.getReader();if(!reader)throw Error('invalid auth response');
 const chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;
   if(n>262144){await reader.cancel();throw Error('auth response too large');}
   chunks.push(Buffer.from(value));}
  return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 }finally{reader.releaseLock();}
}
export function createNeonAuthAdapter({baseUrl,jwksUrl,issuer,audience,algorithms,jose,fetcher=fetch,origin}){
 const base=secureUrl(baseUrl),keys=secureUrl(jwksUrl),site=secureUrl(origin);
 if(keys.origin!==base.origin||site.pathname!=='/'||typeof issuer!=='string'||!issuer||
   typeof audience!=='string'||!audience||!Array.isArray(algorithms)||!algorithms.length||
   algorithms.some(x=>!['EdDSA','ES256','RS256'].includes(x))||
   typeof jose?.jwtVerify!=='function'||typeof jose?.createRemoteJWKSet!=='function')throw new TypeError('auth configuration required');
 const jwks=jose.createRemoteJWKSet(keys,{timeoutDuration:5000,cooldownDuration:30000});
 async function verify(token){
  if(!validToken(token))throw Error('invalid token');
  const {payload}=await jose.jwtVerify(token,jwks,{issuer,audience,algorithms:[...algorithms],
   requiredClaims:['sub','exp','iat'],clockTolerance:5});
  if(typeof payload.sub!=='string'||!payload.sub.trim()||payload.sub.length>512||
   payload.role!=='authenticated'||!Number.isSafeInteger(payload.exp)||
   payload.exp<=Math.floor(Date.now()/1000))throw Error('invalid token');
  return payload.sub;
 }
 const endpoint=path=>new URL(base.href.replace(/\/$/,'')+'/'+path);
 async function request(path,init){
  return fetcher(endpoint(path),{...init,redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000)});
 }
 async function login(email,password){
  const res=await request('sign-in/email',{method:'POST',headers:{'Content-Type':'application/json',Origin:site.origin},
   body:JSON.stringify({email,password,rememberMe:false})});
  if([400,401,403,422].includes(res.status)){await res.body?.cancel();return null;}
  if(!res.ok){await res.body?.cancel();throw Error('auth unavailable');}
  const data=await jsonLimited(res);
  const subject=data.user?.id??data.data?.user?.id;
  if(typeof subject!=='string'||!subject)return null;
  let token=data.session?.access_token??data.data?.session?.access_token??res.headers.get('set-auth-jwt');
  if(!validToken(token)){
   // Forward only the documented secure session cookie to the same provider.
   // Cookie is confined to this login request; never returned to device.
   const cookies=res.headers.getSetCookie?.()??[];
   const cookie=cookies.map(x=>x.split(';',1)[0]).find(x=>/^__Secure-neon-auth\.session_token=[^;\r\n]+$/.test(x));
   if(!cookie)return null;
   const t=await request('token',{method:'GET',headers:{Cookie:cookie,Origin:site.origin}});
   if(!t.ok){await t.body?.cancel();return null;}
   const result=await jsonLimited(t);token=result.token??result.data?.token;
  }
  if(!validToken(token)||await verify(token)!==subject)return null;
  return {subject,token};
 }
 return {verify,login};
}
