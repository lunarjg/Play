let deviceRows=[],deviceMonth='',requestGeneration=0;
function deviceKey(e){
  return JSON.stringify([e.title,e.allDay!==false?e.first:e.begin,
    e.allDay!==false?e.last:(e.finish>e.begin?e.finish:e.begin+1800)]);
}
function renderDevice(day,items){
  $('deviceList').replaceChildren();
  if(!deviceMonth||deviceMonth!==day.slice(0,7)){
    $('deviceStatus').textContent='선택한 달을 불러와 주세요.';return;
  }
  const rows=deviceRows.filter(e=>!$('source').value||e.calendar===$('source').value);
  $('deviceStatus').textContent=deviceMonth+' · '+rows.length+'건';
  // Build once per refresh, not once per item per provider event.
  const changes=new Map(state.ops.filter(op=>['schedule','edit'].includes(op.action)&&validCalendarPayload(op))
    .map(op=>[op.item||op.id,JSON.parse(op.payload)]));
  const imported=new Set();
  for(const i of items.values()){
    const d=changes.get(i.id);
    const entry=d&&!d.metadataOnly?d:i;
    imported.add(deviceKey({title:i.title,allDay:entry.allDay,first:entry.first||i.startDay,
      last:entry.last||i.lastDay||i.startDay,begin:entry.begin,finish:entry.finish}));
  }
  for(const e of rows){
    const box=element('div');box.className='item';
    const text=element('div');
    text.append(element('h3',e.title),element('small',[e.calendar,e.first,e.allDay?'종일':clockText(e.begin)].join(' · ')));
    const exists=imported.has(deviceKey(e));
    const copy=button(exists?'복제됨':'복제',async()=>{
      if(!confirm(e.title+' 일정을 플래너에 복제할까요? 반복 일정은 선택한 회차만 복제됩니다.'))return;
      copy.disabled=true;
      try{
        const d={first:e.first,last:e.last,zone:zoneName(),allDay:e.allDay,frequency:'None'};
        if(!e.allDay){
          d.begin=e.begin;d.finish=e.finish>e.begin?e.finish:e.begin+1800;
          d.last=civil(new Date(d.finish*1000));
        }
        await saveCalendar(e.title,'Personal',d);
      }catch(err){$('deviceStatus').textContent=err.message;copy.disabled=false}
    });
    copy.disabled=exists;box.append(text,copy);$('deviceList').append(box);
  }
}
$('deviceRead').onclick=async()=>{
  const generation=++requestGeneration,day=$('day').value;
  $('deviceStatus').textContent='읽는 중…';
  try{
    const list=JSON.parse(await nativeFile('calendar',day));
    if(generation!==requestGeneration)return;
    deviceRows=list;deviceMonth=day.slice(0,7);
    $('source').replaceChildren(new Option('전체',''),...[...new Set(list.map(e=>e.calendar).filter(Boolean))].map(x=>new Option(x,x)));
    render();
  }catch(err){$('deviceStatus').textContent=err.message}
};
$('source').onchange=render;
$('deviceClear').onclick=()=>{
  requestGeneration++;deviceRows=[];deviceMonth='';$('source').replaceChildren();$('device').open=false;render();
};
