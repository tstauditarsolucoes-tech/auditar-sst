import test from 'node:test';
import assert from 'node:assert/strict';
import {createNotificationsRouter} from './notifications-router.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const base='/api/v1/companies/'+company;
const pref=base+'/notifications/preferences',settings=base+'/reports/settings';
const clientPrefs={enabled:true,correcoes:false,apoio:false,respostas:true,validacoes:true};
const adminSettings={trainingAlertsEnabled:true,weeklyReportEnabled:true,monthlyReportEnabled:true,weeklyReportDay:5,monthlyReportDay:5};
function fixture(){
 let profile={ok:true,role:'cliente'},verified=true,denied=false,calls=[];
 const handle=createNotificationsRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},
  transaction:async(subject,fn)=>fn(async(sql,args)=>{
   calls.push({subject,sql,args});
   if(sql.includes('panel_session'))return {rows:[{result:profile}]};
   if(denied)throw Object.assign(Error(),{code:'42501'});
   if(!verified)return {rows:[{result:{ok:false,code:'EMAIL_NOT_REGISTERED'}}]};
   return {rows:[{result:{ok:true,enabled:true,deliveryConfigured:false}}]};
  })});
 const req=(path,method='GET',body,token='qa.qa.qa')=>new Request('https://qa.example'+path,{method,headers:{authorization:'Bearer '+token,...(body===undefined?{}:{'content-type':'application/json'})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 return {handle,req,calls,profile:p=>{profile=p;},unverified:()=>{verified=false;},deny:()=>{denied=true;}};
}
test('self preferences, role restrictions, verified mail, company denial',async()=>{
 const f=fixture();
 assert.equal((await f.handle(f.req(pref))).status,200);
 assert.equal(f.calls.at(-1).args[1],null);
 const r=await f.handle(f.req(pref,'POST',clientPrefs));
 assert.equal(r.status,200);assert.equal((await r.json()).data.deliveryConfigured,false);
 assert.deepEqual(JSON.parse(f.calls.at(-1).args[1]),clientPrefs);
 assert.equal((await f.handle(f.req(pref,'POST',{...clientPrefs,apoio:true}))).status,400);
 assert.equal((await f.handle(f.req(pref,'POST',{...clientPrefs,recipientId:company}))).status,400);
 f.unverified();assert.equal((await f.handle(f.req(pref,'POST',clientPrefs))).status,409);
 f.deny();assert.equal((await f.handle(f.req(pref))).status,403);
 assert.equal((await f.handle(f.req(pref,'GET',undefined,'bad.bad.bad'))).status,401);
});
test('settings writes require global admin; no medical setting or sending',async()=>{
 const f=fixture();
 assert.equal(await f.handle(f.req(settings)),null);
 assert.equal((await f.handle(f.req(settings,'POST',adminSettings))).status,403);
 f.profile({ok:true,role:'admin',globalAdmin:false});
 assert.equal((await f.handle(f.req(settings,'POST',adminSettings))).status,403);
 f.profile({ok:true,role:'admin',globalAdmin:true});
 assert.equal((await f.handle(f.req(settings,'POST',{...adminSettings,medicalAlertsEnabled:true}))).status,400);
 assert.equal((await f.handle(f.req(settings,'POST',{...adminSettings,monthlyReportDay:32}))).status,400);
 const r=await f.handle(f.req(settings,'POST',adminSettings));assert.equal(r.status,200);
 assert.equal((await r.json()).data.deliveryConfigured,false);
 assert.ok(f.calls.at(-1).sql.includes('periodic_settings'));
});
