// Calendar helpers shared by the portal demonstration and future trusted SST adapter.
// This module does not authenticate, send notifications or publish anything.
const tz='America/Fortaleza';
const dayFormat=new Intl.DateTimeFormat('en-CA',{timeZone:tz,year:'numeric',month:'2-digit',day:'2-digit'});
export function calendarDay(date=new Date()){
 const p=Object.fromEntries(dayFormat.formatToParts(date).map(x=>[x.type,x.value]));
 return p.year+'-'+p.month+'-'+p.day;
}
function dayNumber(s){
 if(typeof s!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(s))throw Error('Informe uma data válida.');
 const n=Date.parse(s+'T00:00:00Z');
 if(!Number.isFinite(n)||new Date(n).toISOString().slice(0,10)!==s)throw Error('Informe uma data válida.');
 return n/86400000;
}
export function normalizeMeeting(row){
 dayNumber(row.date);
 if(!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(row.time||''))throw Error('Informe um horário válido.');
 const title=typeof row.title==='string'?row.title.trim():'';
 if(title.length<3||title.length>120||/[\r\n\u0000-\u001f]/.test(title))throw Error('Informe o título da reunião.');
 if(!['Presencial','Online','Híbrida'].includes(row.mode))throw Error('Informe a modalidade.');
 const place=typeof row.place==='string'?row.place.trim():'';
 if(place.length>160||/[\r\n\u0000-\u001f]/.test(place))throw Error('Informe um local válido.');
 return {title,date:row.date,time:row.time,mode:row.mode,place:row.mode==='Online'?'':place};
}
export function reviewCalendar(rows){
 if(!Array.isArray(rows)||!rows.length||rows.length>120)throw Error('Inclua de 1 a 120 reuniões.');
 const result=rows.map(normalizeMeeting).sort((a,b)=>(a.date+a.time).localeCompare(b.date+b.time));
 const keys=result.map(x=>x.date+'T'+x.time);
 if(new Set(keys).size!==keys.length)throw Error('Há reuniões com data e horário duplicados.');
 return result;
}
export function upcomingMeetings(rows,now=new Date()){
 const today=dayNumber(calendarDay(now));
 return reviewCalendar(rows).map(x=>({...x,days:dayNumber(x.date)-today})).filter(x=>x.days>=0);
}
export function reminderLabel(days){
 if(days===0)return 'Reunião hoje';
 if(days===1)return 'Reunião amanhã';
 if(days<=7&&days>1)return 'Faltam '+days+' dias';
 return '';
}
export function calendarEvent(row){
 const r=normalizeMeeting(row),start=r.date.replaceAll('-','')+'T'+r.time.replace(':','')+'00';
 const stamp='20261130T000000Z';
 const escape=s=>s.replaceAll('\\','\\\\').replaceAll(';','\\;').replaceAll(',','\\,');
 return ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//Minha CIPA//Calendario de demonstracao//PT-BR','CALSCALE:GREGORIAN','BEGIN:VEVENT','UID:'+start+'-demo@minhacipa.invalid','DTSTAMP:'+stamp,'DTSTART;TZID=America/Fortaleza:'+start,'SUMMARY:'+escape(r.title+' (exemplo)'),'DESCRIPTION:'+escape(r.mode+' - evento fictício'),...['P7D','P1D','PT1H'].flatMap(d=>['BEGIN:VALARM','TRIGGER:-'+d,'ACTION:DISPLAY','DESCRIPTION:Lembrete de reunião CIPA','END:VALARM']),'END:VEVENT','END:VCALENDAR',''].join('\r\n');
}
export function meetingKey(row){
 const r=normalizeMeeting(row);return JSON.stringify([r.date,r.time,r.title,r.mode,r.place]);
}
export function participationOptions(mode){
 if(mode==='Presencial')return [{value:'onsite',label:'Presente no local'}];
 if(mode==='Online')return [{value:'remote',label:'Presente online'}];
 if(mode==='Híbrida')return [{value:'onsite',label:'Presente no local'},{value:'remote',label:'Presente online'}];
 throw Error('Modalidade inválida.');
}
export const exampleCalendar=Object.freeze(Array.from({length:12},(_,i)=>{const d=new Date(Date.UTC(2026,11+i,10));return Object.freeze({title:'Reunião ordinária',date:d.toISOString().slice(0,10),time:'09:00',mode:['Online','Híbrida','Presencial'][i%3],place:i%3===0?'':'Sala de reuniões (exemplo)'});}));
