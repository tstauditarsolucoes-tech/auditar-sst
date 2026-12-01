import test from 'node:test';import assert from 'node:assert/strict';import {DatabaseSync} from 'node:sqlite';
import {createOrganizerConnections} from './organizer_connection.mjs';
import {MEET_SCOPE,MEET_CREATE_SCOPE} from './oauth.mjs';
test('company consent, one-time callback, encrypted refresh token and isolated room',async()=>{
 const db=new DatabaseSync(':memory:');let calls=[];
 const config={clientId:'test.apps.googleusercontent.com',clientSecret:'fake-secret',redirectUri:'https://example.test/callback'};
 const session='browser-test-session-12345678901234567890';
 const service=createOrganizerConnections({db,key:Buffer.alloc(32,7),config,authorize:(actor,company)=>actor===company?{id:'staff-'+actor,companyId:company,authorized:true}:null,
 fetcher:async(url,opts)=>{
  calls.push(url);
  if(url==='https://oauth2.googleapis.com/token'){
   if(opts.body.get('grant_type')==='authorization_code')return {ok:true,json:async()=>({access_token:'test-access',refresh_token:'test-refresh',scope:MEET_SCOPE+' '+MEET_CREATE_SCOPE})};
   assert.equal(opts.body.get('refresh_token'),'test-refresh');return {ok:true,json:async()=>({access_token:'test-access'})};
  }
  assert.equal(url,'https://meet.googleapis.com/v2/spaces');assert.equal(opts.method,'POST');assert.equal(opts.headers.Authorization,'Bearer test-access');
  return {ok:true,json:async()=>({name:'spaces/test-space',meetingUri:'https://meet.google.com/abc-defg-hij'})};
 }});
 const a=service.start('A','A',session),u=new URL(a.url),state=u.searchParams.get('state');
 assert.ok(u.searchParams.get('scope').includes(MEET_CREATE_SCOPE));
 await assert.rejects(service.finish('B','B',session,state,'code'),/INVALID_STATE/);
 await assert.rejects(service.finish('A','A',session+'different',state,'code'),/INVALID_STATE/);
 assert.deepEqual(await service.finish('A','A',session,state,'code'),{connected:true,companyId:'A'});
 await assert.rejects(service.finish('A','A',session,state,'code'),/INVALID_STATE/);
 assert.equal(service.status('B','B').connected,false);
 assert.throws(()=>service.status('B','A'),/ACCESS_DENIED/);
 assert.ok(!db.prepare('SELECT sealed FROM cipa_meet_connection_v1').get().sealed.includes('test-refresh'));
 const meeting={id:'m',companyId:'A',mandateId:'mandate',mode:'hybrid',organizerAuthorized:true};
 await assert.rejects(service.createRoom('B','B','m',async()=>meeting),/MEETING_NOT_ELIGIBLE/);
 await assert.rejects(service.createRoom('A','A','m',async()=>({...meeting,mode:'presencial'})),/MEETING_NOT_ELIGIBLE/);
 const room=await service.createRoom('A','A','m',async()=>meeting);
 assert.equal(room.published,false);assert.equal(room.meetUrl,'https://meet.google.com/abc-defg-hij');
 assert.equal(room.companyId,'A');assert.ok(!JSON.stringify(room).includes('test-access'));
 service.unlink('A','A');assert.equal(service.status('A','A').connected,false);
 await assert.rejects(service.createRoom('A','A','m',async()=>meeting),/GOOGLE_AUTH_REQUIRED/);
 db.close();
});

test('disconnect or new consent invalidates an in-flight OAuth callback',async()=>{
 const db=new DatabaseSync(':memory:');
 let resolveExchange;
 const session='browser-test-session-12345678901234567890';
 const service=createOrganizerConnections({db,key:Buffer.alloc(32,8),config:{clientId:'test.apps.googleusercontent.com',clientSecret:'fake-secret',redirectUri:'https://example.test/callback'},authorize:(actor,company)=>actor===company?{id:'staff-'+actor,companyId:company,authorized:true}:null,
 fetcher:async()=>new Promise(resolve=>{resolveExchange=resolve;})});
 const response=()=>({ok:true,json:async()=>({access_token:'test-access',refresh_token:'test-refresh',scope:MEET_SCOPE+' '+MEET_CREATE_SCOPE})});
 const first=service.start('A','A',session);
 const finish=service.finish('A','A',session,new URL(first.url).searchParams.get('state'),'code');
 service.unlink('A','A');resolveExchange(response());
 await assert.rejects(finish,/STALE_CONNECTION/);assert.equal(service.status('A','A').connected,false);
 const second=service.start('A','A',session);
 const finishSecond=service.finish('A','A',session,new URL(second.url).searchParams.get('state'),'code');
 service.start('A','A',session);resolveExchange(response());
 await assert.rejects(finishSecond,/STALE_CONNECTION/);assert.equal(service.status('A','A').connected,false);
 db.close();
});
