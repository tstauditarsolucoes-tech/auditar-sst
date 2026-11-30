// Installation and simple navigation for the public demonstration only.
export function mountInstallApp(){
 if(!/^\/demo(?:\/|$)/.test(location.pathname)||document.getElementById('cipaInstall'))return;
 const portal=document.getElementById('portal'),home=document.getElementById('home');
 if(!portal||!home)return;
 const n=(tag,text,cls)=>{const el=document.createElement(tag);if(text!=null)el.textContent=text;if(cls)el.className=cls;return el;};
 const manifest=n('link');manifest.rel='manifest';manifest.href='/demo/manifest.webmanifest';document.head.append(manifest);
 const theme=n('meta');theme.name='theme-color';theme.content='#12633f';document.head.append(theme);
 const style=n('link');style.rel='stylesheet';style.href='/install-app.css';document.head.append(style);
 const panel=n('section',null,'cipa-install');panel.id='cipaInstall';
 const head=n('div',null,'cipa-install-head'),label=n('div');label.append(n('p','Minha CIPA · acesso pelo navegador'));head.append(label);
 const action=n('button','Instalar Minha CIPA');action.type='button';
 const status=n('p','Preparando acesso offline…','cipa-install-status');status.setAttribute('role','status');
 const instructions=n('details');instructions.append(n('summary','Como instalar manualmente'),n('p','Android: no menu do Chrome, escolha Instalar app ou Adicionar à tela inicial.'),n('p','iPhone: abra no Safari, toque em Compartilhar e em Adicionar à Tela de Início.'));
 panel.append(head,action,status,instructions);(document.querySelector('footer')||home).append(panel);
 let promptEvent=null,offlineReady=false;
 function update(){
  const standalone=window.matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;
  action.hidden=standalone;
  status.textContent=(navigator.onLine?'Online':'Sem internet')+' · '+(offlineReady?'demonstração disponível offline':'offline ainda não confirmado')+'. Acesso real e envio exigem conexão.';
 }
 async function install(){
  if(!promptEvent){instructions.open=true;instructions.scrollIntoView({block:'nearest'});return;}
  const event=promptEvent;promptEvent=null;
  try{await event.prompt();await event.userChoice;}catch{instructions.open=true;}update();
 }
 action.onclick=install;
 window.addEventListener('beforeinstallprompt',e=>{e.preventDefault();promptEvent=e;update();});
 window.addEventListener('appinstalled',update);window.addEventListener('online',update);window.addEventListener('offline',update);
 if('serviceWorker' in navigator){
  navigator.serviceWorker.register('/demo/sw.js',{scope:'/demo/'}).then(()=>navigator.serviceWorker.ready).then(()=>{offlineReady=true;update();}).catch(()=>{offlineReady=false;update();});
 }
 const shortcuts=n('section',null,'cipa-quick');shortcuts.id='cipaQuick';
 shortcuts.append(n('h3','O que você quer fazer?'));
 const grid=n('div',null,'cipa-quick-grid');
 for(const [symbol,title,desc,href] of [['✚','Registrar situação','Relatar um risco observado','#inspection'],['✓','Minhas tarefas','Ver pendências','#tasks'],['▣','Reuniões','Preparar e participar','#meetingWorkspace'],['✎','Ata e assinaturas','Conferir o documento','#minuteTools'],['▦','Calendário','Datas e lembretes','#calendarTools'],['?','Aprender sobre CIPA','Orientações simples','#knowledge']]){
  const a=n('a',null,'cipa-quick-action');a.href=href;const mark=n('span',symbol,'cipa-quick-icon');mark.setAttribute('aria-hidden','true');const words=n('div');words.append(n('strong',title),n('small',desc));a.append(mark,words);grid.append(a);
 }
 shortcuts.append(grid);
 const welcome=document.getElementById('dailyWelcome');if(welcome)welcome.after(shortcuts);else home.prepend(shortcuts);
 update();
}
