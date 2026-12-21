import test from 'node:test';
import assert from 'node:assert/strict';
import {flyConfig} from './fly-config.mjs';
const env={SST_FLY_ENABLED:'true',SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'true',
 FLY_APP_NAME:'auditar-sst-homologacao',SST_FLY_APP:'auditar-sst-homologacao',
 SST_AUTH_ORIGIN:'https://auditar-sst-homologacao.fly.dev',
 SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
test('homologation config binds behind the Fly proxy on 8080',()=>{
 const c=flyConfig(env);
 assert.equal(c.environment,'homologacao');assert.equal(c.appName,'auditar-sst-homologacao');
 assert.equal(c.host,'0.0.0.0');assert.equal(c.port,8080);assert.equal(c.origin.href,'https://auditar-sst-homologacao.fly.dev/');
 assert.equal(c.db.ssl.rejectUnauthorized,true);assert.equal(flyConfig({...env,PORT:'9090'}).port,9090);
});
test('fails closed on anything but the configured homologation app',()=>{
 for(const [patch,code] of [[{SST_FLY_ENABLED:'false'},'fly_disabled'],[{SST_ENVIRONMENT:'producao'},'environment_not_supported'],
  [{SST_NATIVE_ENABLED:'false'},'native_disabled'],[{VERCEL:'1'},'platform_conflict'],[{VERCEL_ENV:'preview'},'platform_conflict'],
  [{FLY_APP_NAME:'outro-app'},'invalid_app'],[{FLY_APP_NAME:undefined},'invalid_app'],[{FLY_APP_NAME:'App_Invalido',SST_FLY_APP:'App_Invalido'},'invalid_app'],
  [{SST_AUTH_ORIGIN:'https://outro.fly.dev'},'origin_mismatch'],[{PORT:'80'},'invalid_port'],[{PORT:'8080.5'},'invalid_port'],[{PORT:'70000'},'invalid_port']])
  assert.throws(()=>flyConfig({...env,...patch}),{message:code},code);
 assert.throws(()=>flyConfig({...env,SST_AUTH_ORIGIN:'http://auditar-sst-homologacao.fly.dev'}));
 assert.throws(()=>flyConfig({...env,SST_DATABASE_URL:env.SST_DATABASE_URL.replace('ep-divine-butterfly-bea0o7k0','producao')}));
});
