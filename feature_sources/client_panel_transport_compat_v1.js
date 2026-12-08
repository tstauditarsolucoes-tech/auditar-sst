// Compatibility replacement ONLY for auditar-transport.js in the existing client panel.
// Keep the original call(method,args,success,fail) API, URL, method and authentication.
(function(){
 'use strict';
 const waitMs=120000;
 const generic='Falha na comunicação com a Central. Confira a conexão.';
 const uncertain='A Central demorou para responder. Confira se a operação foi concluída antes de tentar novamente.';
 const statusMessages={401:'Sessão inválida ou expirada. Entre novamente.',403:'Acesso não autorizado.',429:'Muitas solicitações. Aguarde antes de tentar novamente.',503:'Central temporariamente indisponível.'};
 function serverMessage(data,status){
  return typeof data?.message==='string'&&data.message.trim()&&data.message.length<=500?data.message:statusMessages[status]||generic;
 }
 window.AuditarTransport=Object.freeze({
  call:async function(method,args,success,fail){
   let timer=null,controller=null,data,problem=null;
   try{
    if(typeof method!=='string'||!method.trim()||!Array.isArray(args)){
     problem='Solicitação inválida.';return;
    }
    const login=method==='agUnifiedLogin',token=login?'':String(args[0]||'');
    let body;
    try{body=JSON.stringify({method,args:login?args:args.slice(1)});}
    catch{problem='Solicitação inválida.';return;}
    controller=new AbortController();
    timer=setTimeout(()=>controller.abort(),waitMs);
    let response;
    try{
     response=await fetch('/api/legacy',{
      method:'POST',
      headers:{'Content-Type':'application/json',...(token?{'Authorization':'Bearer '+token}:{})},
      credentials:'same-origin',cache:'no-store',redirect:'error',
      body,signal:controller.signal
     });
    }catch{
     problem=controller.signal.aborted?uncertain:generic;return;
    }
    try{data=await response.json();}
    catch{
     problem=controller.signal.aborted?uncertain:
      (response.ok?'A Central retornou uma resposta inválida. Confira a operação antes de tentar novamente.':statusMessages[response.status]||generic);
     return;
    }
    if(controller.signal.aborted){problem=uncertain;return;}
    if(!response.ok){problem=serverMessage(data,response.status);return;}
   }catch{
    problem=controller?.signal.aborted?uncertain:generic;
   }finally{
    if(timer!==null)clearTimeout(timer);
    // Exactly one callback. Do not retry any POST: a timed-out write may already have committed.
    if(problem!==null){if(typeof fail==='function')fail(problem);}
    else if(typeof success==='function')success(data);
   }
  }
 });
})();
