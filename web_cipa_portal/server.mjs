// Same-origin gateway for the individual CIPA portal. No admin or SST sync routes.
// Node 22+. Explicit configuration of an isolated Apps Script deployment required.
import {createServer} from 'node:http';
import {readFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
const actions=new Map([
 ['cipa_member_begin',['email']],
 ['cipa_member_verify',['email','code']],
 ['cipa_member_dashboard',['sessionToken']],
 ['cipa_member_logout',['sessionToken']],
 ['cipa_member_meet_join',['sessionToken','meetingId']],
 ['cipa_member_event',['sessionToken','kind','targetId','location','detail','requestId']],
 ['cipa_member_ack_feedback',['sessionToken','observationId','reviewId','requestId']],
 ['cipa_minutes_submit',['sessionToken','meetingId','content','requestId']],
 ['cipa_minutes_list',['sessionToken']]
]);
export function validateEndpoint(value){
  if(!value)return null;
  const u=new URL(value);
  if(u.origin!=='https://script.google.com'||u.username||u.password||u.search||u.hash||
    !/^\/macros\/s\/[A-Za-z0-9_-]+\/exec$/.test(u.pathname))throw Error('INVALID_ENDPOINT');
  return u;
}
export function memberPayload(input){
  if(!input||typeof input!=='object'||Array.isArray(input)||!actions.has(input.action))throw Error('ACCESS_DENIED');
  const keys=actions.get(input.action),out={action:input.action};
  for(const k of keys){
    const v=input[k];
    if(typeof v!=='string'||v.length>(k==='content'?5000:k==='detail'?1200:512))throw Error('INVALID_INPUT');
    out[k]=v;
  }
  if('sessionToken' in out&&!/^[A-Za-z0-9_-]{64,512}$/.test(out.sessionToken))throw Error('SESSION_INVALID');
  if('kind' in out&&!['acknowledge','progress','support','observation'].includes(out.kind))throw Error('ACCESS_DENIED');
  return out;
}
export async function relay(endpoint,payload,fetcher=fetch){
  let r=await fetcher(endpoint,{method:'POST',redirect:'manual',
    headers:{'Content-Type':'application/json'},body:JSON.stringify(payload),signal:AbortSignal.timeout(25000)});
  // Apps Script ContentService returns a one-time URL on this fixed Google host.
  if([302,303].includes(r.status)){
    const u=new URL(r.headers.get('location')??'',endpoint);
    if(u.origin!=='https://script.googleusercontent.com'||u.username||u.password)throw Error('INVALID_REDIRECT');
    r=await fetcher(u,{method:'GET',redirect:'error',signal:AbortSignal.timeout(25000)});
  }
  if(!r.ok)throw Error('CENTRAL_UNAVAILABLE');
  const raw=await r.text();
  if(raw.length>1500000)throw Error('INVALID_RESPONSE');
  const data=JSON.parse(raw);
  if(!data||typeof data!=='object'||typeof data.ok!=='boolean')throw Error('INVALID_RESPONSE');
  return data;
}
const files=new Map([['/',['index.html','text/html; charset=utf-8']],['/app.js',['app.js','text/javascript; charset=utf-8']],['/style.css',['style.css','text/css; charset=utf-8']],['/inspection.mjs',['inspection.mjs','text/javascript; charset=utf-8']]]);
const headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer',
 'X-Frame-Options':'DENY','Permissions-Policy':'camera=(), microphone=(), geolocation=()',
 'Content-Security-Policy':"default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' data:; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"};
export function createPortal({endpoint='',publicOrigin,fetcher=fetch}={}){
  const target=validateEndpoint(endpoint);
  const origin=publicOrigin?new URL(publicOrigin).origin:null;
  return createServer(async(req,res)=>{
    const send=(status,value,type='application/json; charset=utf-8')=>{
      res.writeHead(status,{...headers,'Content-Type':type});
      res.end(type.startsWith('application/json')?JSON.stringify(value):value);
    };
    try{
      if(req.method==='GET'&&files.has(req.url)){
        const [file,type]=files.get(req.url);
        return send(200,await readFile(new URL('./public/'+file,import.meta.url)),type);
      }
      if(req.method==='GET'&&req.url==='/api/status')return send(200,{configured:!!target});
      if(req.method!=='POST'||req.url!=='/api/member')return send(404,{ok:false,code:'NOT_FOUND'});
      if(!origin||req.headers.origin!==origin||!/^application\/json(?:;|$)/i.test(req.headers['content-type']??''))
        return send(403,{ok:false,code:'ACCESS_DENIED'});
      if(!target)return send(503,{ok:false,code:'FEATURE_DISABLED'});
      let raw='',size=0;
      for await(const chunk of req){
        size+=chunk.length;if(size>18000)return send(413,{ok:false,code:'INVALID_INPUT'});
        raw+=chunk.toString('utf8');
      }
      let payload;try{payload=memberPayload(JSON.parse(raw));}catch{return send(400,{ok:false,code:'INVALID_INPUT'});}
      const data=await relay(target,payload,fetcher);
      return send(200,data);
    }catch{return send(502,{ok:false,code:'CENTRAL_UNAVAILABLE'});}
  });
}
if(process.argv[1]===fileURLToPath(import.meta.url)){
  const port=Number(process.env.PORT??3000);
  createPortal({endpoint:process.env.CIPA_MEMBER_ENDPOINT??'',publicOrigin:process.env.CIPA_PUBLIC_ORIGIN??''}).listen(port,'0.0.0.0');
}
