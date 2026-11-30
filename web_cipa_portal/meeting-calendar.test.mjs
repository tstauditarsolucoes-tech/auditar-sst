import test from 'node:test';import assert from 'node:assert/strict';
import {calendarDay,reviewCalendar,upcomingMeetings,reminderLabel,calendarEvent,exampleCalendar} from './public/meeting-calendar-logic.mjs';
const row={title:'Reunião ordinária',date:'2026-12-10',time:'09:00',mode:'Online'};
test('import review validates dates, time, mode, duplicates and sorts',()=>{
 assert.throws(()=>reviewCalendar([]));assert.throws(()=>reviewCalendar([row,row]));
 assert.throws(()=>reviewCalendar([{...row,date:'2026-02-30'}]));
 assert.throws(()=>reviewCalendar([{...row,time:'25:00'}]));
 assert.throws(()=>reviewCalendar([{...row,mode:'unknown'}]));
 assert.deepEqual(reviewCalendar([{...row,date:'2026-12-20'},row]).map(x=>x.date),['2026-12-10','2026-12-20']);
});
test('day boundary and reminder labels follow Fortaleza calendar',()=>{
 assert.equal(calendarDay(new Date('2026-12-10T02:59:00Z')),'2026-12-09');
 assert.equal(upcomingMeetings([row],new Date('2026-12-03T12:00:00Z'))[0].days,7);
 assert.equal(reminderLabel(7),'Faltam 7 dias');assert.equal(reminderLabel(1),'Reunião amanhã');
 assert.equal(reminderLabel(0),'Reunião hoje');
 assert.equal(upcomingMeetings([row],new Date('2026-12-11T12:00:00Z')).length,0);
});
test('example export offers three reminders; twelve distinct dates',()=>{
 const ics=calendarEvent(row);for(const v of ['-P7D','-P1D','-PT1H'])assert.ok(ics.includes('TRIGGER:'+v));
 assert.ok(ics.includes('exemplo'));assert.equal(new Set(exampleCalendar.map(x=>x.date)).size,12);
});
