// Server-only organizer connection. Host must authenticate staff and browser session.
// Separate consent for each company; no fallback to another company's token.
import {createCipheriv,createDecipheriv,randomBytes,createHash} from 'node:crypto';
import {startAuthorization,exchangeAuthorization,refreshAuthorization} from './oauth.mjs';
import {meetingLink,createGoogleReader,collectAttendance} from './attendance.mjs';
const id=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,150}$/.test(x);
const digest=x=>createHash('sha256').update(x).digest('hex');
export function createOrganizerConnections({db,key,authorize,config,fetcher=fetch,now=Date.now}){
 if(!Buffer.isBuffer(key)||key.length!==32||typeof authorize!=='function'||!config?.clientSecret)throw Error('CONNECTION_CONFIGURATION_REQUIRED');
 const secret=Buffer.from(key),oauth={...config,createRooms:true};
 db.exec('CREATE TABLE IF NOT EXISTS cipa_meet_oauth_pending_v1 (state TEXT PRIMARY KEY, company TEXT NOT NULL, staff TEXT NOT NULL, browser TEXT NOT NULL, expires INTEGER NOT NULL, sealed TEXT NOT NULL); CREATE TABLE IF NOT EXISTS cipa_meet_connection_v1 (company TEXT PRIMARY KEY, staff TEXT NOT NULL, version TEXT NOT NULL, sealed TEXT NOT NULL); CREATE TABLE IF NOT EXISTS cipa_meet_oauth_epoch_v1 (company TEXT PRIMARY KEY, epoch TEXT NOT NULL)');
 const epochRead=db.prepare('SELECT epoch FROM cipa_meet_oauth_epoch_v1 WHERE company=?');
 const epochWrite=db.prepare('INSERT INTO cipa_meet_oauth_epoch_v1 VALUES(?,?) ON CONFLICT(company) DO UPDATE SET epoch=excluded.epoch');
 function transaction(fn){db.exec('BEGIN IMMEDIATE');try{const r=fn();db.exec('COMMIT');return r;}catch(e){db.exec('ROLLBACK');throw e;}}
 function rotate(company){const epoch=randomBytes(24).toString('hex');epochWrite.run(company,epoch);return epoch;}
 const pending=db.prepare('SELECT * FROM cipa_meet_oauth_pending_v1 WHERE state=?');
 const insert=db.prepare('INSERT INTO cipa_meet_oauth_pending_v1 VALUES(?,?,?,?,?,?)');
 const remove=db.prepare('DELETE FROM cipa_meet_oauth_pending_v1 WHERE state=?');
 const prune=db.prepare('DELETE FROM cipa_meet_oauth_pending_v1 WHERE expires<=?');
 const read=db.prepare('SELECT * FROM cipa_meet_connection_v1 WHERE company=?');
 const save=db.prepare('INSERT INTO cipa_meet_connection_v1 VALUES(?,?,?,?) ON CONFLICT(company) DO UPDATE SET staff=excluded.staff,version=excluded.version,sealed=excluded.sealed');
 const disconnect=db.prepare('DELETE FROM cipa_meet_connection_v1 WHERE company=?');
 const clearPending=db.prepare('DELETE FROM cipa_meet_oauth_pending_v1 WHERE company=?');
 function staff(actor,company){
  if(!id(company))throw Error('INVALID_COMPANY');
  const s=authorize(actor,company);
  if(!s||s.authorized!==true||s.companyId!==company||!id(s.id))throw Error('ACCESS_DENIED');
  return s.id;
 }
 function browserKey(browser){
  if(typeof browser!=='string'||browser.length<32||browser.length>512)throw Error('SESSION_REQUIRED');
  return digest(browser);
 }
 function seal(value,aad){
  const iv=randomBytes(12),c=createCipheriv('aes-256-gcm',secret,iv);c.setAAD(Buffer.from(aad));
  return Buffer.concat([iv,c.update(JSON.stringify(value)),c.final(),c.getAuthTag()]).toString('base64');
 }
 function unseal(value,aad){
  const b=Buffer.from(value,'base64'),d=createDecipheriv('aes-256-gcm',secret,b.subarray(0,12));d.setAAD(Buffer.from(aad));d.setAuthTag(b.subarray(-16));
  return JSON.parse(Buffer.concat([d.update(b.subarray(12,-16)),d.final()]).toString('utf8'));
 }
 const tokenAad=(company,version)=>JSON.stringify(['token',company,version]);
 function start(actor,company,browser){
  const owner=staff(actor,company),session=browserKey(browser),a=startAuthorization(oauth),hash=digest(a.state);
  transaction(()=>{prune.run(now());clearPending.run(company);const epoch=rotate(company);
  insert.run(hash,company,owner,session,now()+600000,seal({verifier:a.verifier,epoch,previous:read.get(company)?.version??null},hash));});
  return {url:a.url,expiresAt:now()+600000};
 }
 async function finish(actor,company,browser,state,code){
  const owner=staff(actor,company),session=browserKey(browser);
  if(typeof state!=='string'||!/^[A-Za-z0-9_-]{43}$/.test(state))throw Error('INVALID_STATE');
  const hash=digest(state);
  db.exec('BEGIN IMMEDIATE');let info;
  try{
   const row=pending.get(hash);
   if(!row||row.company!==company||row.staff!==owner||row.browser!==session||row.expires<=now())throw Error('INVALID_STATE');
   info=unseal(row.sealed,hash);remove.run(hash);db.exec('COMMIT');
  }catch(e){db.exec('ROLLBACK');throw e;}
  const data=await exchangeAuthorization({config:oauth,code,verifier:info.verifier,fetcher});
  if(typeof data.refresh_token!=='string'||!data.refresh_token||data.refresh_token.length>8192)throw Error('REFRESH_TOKEN_REQUIRED');
  if(staff(actor,company)!==owner)throw Error('ACCESS_DENIED');
  transaction(()=>{if(staff(actor,company)!==owner||epochRead.get(company)?.epoch!==info.epoch||(read.get(company)?.version??null)!==info.previous)throw Error('STALE_CONNECTION');
  const version=randomBytes(16).toString('hex');
  save.run(company,owner,version,seal({refreshToken:data.refresh_token},tokenAad(company,version)));});
  return {connected:true,companyId:company};
 }
 function status(actor,company){staff(actor,company);return {companyId:company,connected:!!read.get(company)};}
 function unlink(actor,company){staff(actor,company);transaction(()=>{rotate(company);clearPending.run(company);disconnect.run(company);});return {connected:false,companyId:company};}
 async function token(actor,company){
  const owner=staff(actor,company),row=read.get(company);if(!row)throw Error('GOOGLE_AUTH_REQUIRED');
  const data=unseal(row.sealed,tokenAad(company,row.version));
  const refreshed=await refreshAuthorization({config:oauth,refreshToken:data.refreshToken,fetcher});
  if(staff(actor,company)!==owner||read.get(company)?.version!==row.version)throw Error('STALE_CONNECTION');
  return refreshed.access_token;
 }
 async function createRoom(actor,company,meetingId,loadAuthorizedMeeting){
  const m=await loadAuthorizedMeeting(actor,meetingId);
  if(!m||m.id!==meetingId||m.companyId!==company||!m.mandateId||m.organizerAuthorized!==true||!['online','hybrid'].includes(m.mode)||m.meetUrl)throw Error('MEETING_NOT_ELIGIBLE');
  const access=await token(actor,company);
  const current=await loadAuthorizedMeeting(actor,meetingId);
  if(!current||current.id!==m.id||current.companyId!==company||current.mandateId!==m.mandateId||current.mode!==m.mode||current.meetUrl||current.organizerAuthorized!==true)throw Error('STALE_MEETING');
  const reply=await fetcher('https://meet.googleapis.com/v2/spaces',{method:'POST',redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:'Bearer '+access,'Content-Type':'application/json'},body:'{}'});
  if(!reply.ok)throw Error('MEET_CREATE_FAILED');
  const result=await reply.json();
  if(!/^spaces\/[A-Za-z0-9_-]{1,160}$/.test(result.name||''))throw Error('INVALID_SPACE');
  staff(actor,company);
  return {companyId:company,mandateId:m.mandateId,meetingId,space:result.name,meetUrl:meetingLink(result.meetingUri),published:false};
 }
 async function attendance(actor,company,meetingId,loadAuthorizedMeeting){
  const load=async(a,id)=>{const m=await loadAuthorizedMeeting(a,id);if(!m||m.companyId!==company)throw Error('ACCESS_DENIED');return m;};
  const m=await load(actor,meetingId);if(m.organizerAuthorized!==true||m.id!==meetingId)throw Error('ACCESS_DENIED');
  const access=await token(actor,company);
  const result=await collectAttendance({actor,meetingId,loadAuthorizedMeeting:load,get:createGoogleReader(access,fetcher)});
  staff(actor,company);return result;
 }
 // No token leaves this closure. Room creation must be serialized and published
 // via an atomic compare-and-set in the Central; this module returns a candidate.
 return {start,finish,status,unlink,createRoom,attendance};
}
