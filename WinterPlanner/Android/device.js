let deviceRows=[],deviceMonth='',requestGeneration=0;
function renderDevice(day,items){
  $('deviceList').replaceChildren();
  if(!deviceMonth||deviceMonth!==day.slice(0,7)){
    $('deviceStatus').textContent='선택한 달을 불러와 주세요.';return;
  }
  const rows=deviceRows.filter(e=>!$('source').value||e.calendar===$('source').value);
  $('deviceStatus').textContent=deviceMonth+' · '+rows.length+'건';
  for(const e of rows){
    const box=element('div');box.className='item';
    const text=element('div');
    text.append(element('h3',e.title),element('small',[e.calendar,e.first,e.allDay?'종일':clockText(e.begin)].join(' · ')));
    const exists=[...items.values()].some(i=>i.title===e.title&&i.startDay===e.first&&
      (e.allDay?i.allDay!==false:i.begin===e.begin||state.ops.some(o=>o.id===i.id&&o.action==='schedule'&&JSON.parse(o.payload).begin===e.begin)));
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
