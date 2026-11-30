// Offline demonstration shell only; never cache member data or API responses.
const CACHE='minha-cipa-demo-shell-v20261130-4';
const ASSETS=['/demo/','/demo/app.js','/demo/manifest.webmanifest','/demo/app-icon.svg','/style.css','/portal-ui.mjs','/inspection.mjs','/logo-auditar.webp','/logo-cipa.webp','/demo-field-logic.mjs','/demo-tools.css','/demo-tools.mjs','/guided-journey-logic.mjs','/guided-journey.mjs','/monthly-guide-logic.mjs','/monthly-guide.mjs','/role-guide.mjs','/meeting-workspace-logic.mjs','/meeting-workspace.mjs','/meeting-workspace.css','/meeting-pdf.mjs','/daily-welcome.mjs','/daily-welcome.css','/meeting-calendar-logic.mjs','/meeting-calendar.mjs','/meeting-calendar.css','/install-app.mjs','/install-app.css','/member-rights.mjs','/member-day.mjs','/member-day.css'];
const allowed=new Set(ASSETS);
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const cache=await caches.open(CACHE);
 try{await cache.addAll(ASSETS.map(p=>new Request(p,{cache:'reload',credentials:'same-origin'})));}catch(e){await caches.delete(CACHE);throw e;}
 await self.skipWaiting();
})()));
self.addEventListener('activate',event=>event.waitUntil((async()=>{
 for(const key of await caches.keys())if(key.startsWith('minha-cipa-demo-shell-')&&key!==CACHE)await caches.delete(key);
 await self.clients.claim();
})()));
self.addEventListener('fetch',event=>{
 const req=event.request,u=new URL(req.url);
 if(req.method!=='GET'||u.origin!==self.location.origin||u.search||!allowed.has(u.pathname))return;
 if(req.mode==='navigate'&&u.pathname!=='/demo/')return;
 event.respondWith((async()=>{const cache=await caches.open(CACHE);return await cache.match(u.pathname)||fetch(req);})());
});
