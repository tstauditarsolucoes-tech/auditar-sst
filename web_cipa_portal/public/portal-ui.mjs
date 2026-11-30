// Presentation and navigation only. Real login and member actions remain unchanged.
import {mountDailyWelcome} from './daily-welcome.mjs';
const $=id=>document.getElementById(id);
const portal=$('portal');
const routes={home:'home',meetings:'agenda',tasks:'agenda',scheduled:'vistoria',guided:'vistoria',inspection:'relatos',history:'relatos',info:'documentos',photoTools:'relatos',photoMural:'relatos',calendarTools:'agenda',knowledge:'documentos',minuteTools:'agenda',meetingWorkspace:'agenda',meetingDuring:'agenda',meetingBefore:'agenda',roleGuide:'home',guidedJourney:'home',meetingPreparation:'agenda',monthlyGuide:'home',helpGuide:'home'};
const links=[...portal.querySelectorAll('.mainnav a')];
const views=[...portal.querySelectorAll('[data-view]')];
const count=(id,predicate=()=>true)=>Array.from($(id).querySelectorAll(':scope > .entry')).filter(predicate).length;
const rowStatus=row=>row.querySelector(':scope > p')?.textContent.trim()||'';
function metrics(){
  if(portal.hidden)return;
  $('metricMeet').textContent=String(count('meetings',r=>rowStatus(r)==='Agendada'));
  $('metricTasks').textContent=String(count('tasks',r=>Array.from(r.querySelectorAll('button')).some(b=>b.textContent.trim()==='Informar andamento ou pedir apoio')));
  $('metricScheduled').textContent=String(count('scheduled',r=>rowStatus(r)==='Programada'));
  $('metricHistory').textContent=String(count('history'));
}
function route(scroll=false){
  if(portal.hidden)return;
  const requested=location.hash.slice(1);
  const target=Object.hasOwn(routes,requested)?requested:'home';
  const view=routes[target];
  views.forEach(el=>{el.hidden=el.dataset.view!==view;});
  links.forEach(a=>{
    const active=routes[a.dataset.route]===view;
    if(active)a.setAttribute('aria-current','page');else a.removeAttribute('aria-current');
  });
  document.dispatchEvent(new CustomEvent('cipa-route',{detail:target}));
  if(scroll){
    const node=$(target);
    if(target==='home'||!node)window.scrollTo({top:0,behavior:'instant'});
    else requestAnimationFrame(()=>node.closest('.card')?.scrollIntoView({block:'start',behavior:'instant'}));
  }
}
function sync(){
  document.body.classList.toggle('portal-active',!portal.hidden);
  if(portal.hidden){
    if(location.hash)history.replaceState(null,'',location.pathname+location.search);
    ['metricMeet','metricTasks','metricScheduled','metricHistory'].forEach(id=>$(id).textContent='—');
  }else{route(false);metrics();}
}
document.addEventListener('click',e=>{
  const a=e.target.closest('a[href^="#"]');
  if(!a||!portal.contains(a)||portal.hidden||e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return;
  const target=a.getAttribute('href').slice(1);
  if(!Object.hasOwn(routes,target))return;
  e.preventDefault();
  if(location.hash!=='#'+target)history.pushState(null,'','#'+target);
  route(true);
});
window.addEventListener('popstate',()=>route(true));
window.addEventListener('hashchange',()=>route(true));
new MutationObserver(sync).observe(portal,{attributes:true,attributeFilter:['hidden']});
for(const id of ['meetings','tasks','scheduled','history'])new MutationObserver(metrics).observe($(id),{childList:true,subtree:true,characterData:true});
document.documentElement.classList.add('enhanced');
sync();
mountDailyWelcome();
// Experimental modules are deliberately excluded from real login.
if(/^\/demo(?:\/|$)/.test(location.pathname)){
  (async()=>{
    const {mountDemoTools}=await import('/demo-tools.mjs');mountDemoTools();
    const {mountRoleGuide}=await import('/role-guide.mjs');mountRoleGuide();
    const {mountMemberDay}=await import('/member-day.mjs');mountMemberDay();
    const {mountMeetingWorkspace}=await import('/meeting-workspace.mjs');mountMeetingWorkspace();
    const {mountMeetingCalendar}=await import('/meeting-calendar.mjs');mountMeetingCalendar();
    const {mountInstallApp}=await import('/install-app.mjs');mountInstallApp();
    const {mountMemberRights}=await import('/member-rights.mjs');mountMemberRights();
    route(false);
  })().catch(()=>{
    const note=document.createElement('p');note.textContent='Algumas ferramentas experimentais estão indisponíveis. Consulte as funções anteriores.';note.className='hint';
    $('home').append(note);
  });
}
