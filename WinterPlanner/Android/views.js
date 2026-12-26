let mode=localStorage.calendarView||'month';
const offsetDay=(day,n)=>{
  const date=new Date(day+'T12:00:00');
  date.setDate(date.getDate()+n);return civil(date);
};
for(const b of document.querySelectorAll('[data-mode]'))b.onclick=()=>{
  mode=b.dataset.mode;localStorage.calendarView=mode;render();
};
function agendaTime(t){
  return new Intl.DateTimeFormat('en-GB',{hour:'2-digit',minute:'2-digit',hourCycle:'h23',timeZone:state.snapshot?.zone}).format(t*1000);
}
// Date cells are in the Mac's display zone. Never turn a 09:00 cell into
// 09:00 in a different zone just because the phone is travelling.
function sameAgendaZone(){
  return new Intl.DateTimeFormat('en',{timeZone:state.snapshot?.zone}).resolvedOptions().timeZone===zoneName();
}
function showPeriod(day,agenda,items){
  const date=new Date(day+'T12:00:00');
  const days=Array.from({length:7},(_,i)=>offsetDay(day,i-date.getDay()));
  const grid=$('dates'),period=$('period');
  const scrollTop=period.querySelector('.hours')?.scrollTop||0;
  period.replaceChildren();period.hidden=mode==='month';
  for(const b of document.querySelectorAll('[data-mode]'))b.setAttribute('aria-pressed',String(b.dataset.mode===mode));
  for(const [id,dir] of [['prev','이전'],['next','다음']])$(id).setAttribute('aria-label',dir+(mode==='month'?' 달':' 주'));
  if(mode==='month'){
    for(const b of grid.querySelectorAll('button'))b.dataset.drop=b.getAttribute('aria-label').split(' ')[0];
    return;
  }
  $('month').textContent=days[0].slice(5).replace('-','.')+' – '+days[6].slice(5).replace('-','.');
  grid.replaceChildren(...Array.from('일월화수목금토',x=>element('small',x)));
  const timed=new Map();
  for(const d of days){
    const rows=agenda.filter(a=>a.first<=d&&a.last>=d&&items.has(a.item));
    const choose=button(+d.slice(-2),()=>selectDay(d));
    choose.dataset.drop=d;choose.classList.toggle('marked',!!rows.length);
    choose.setAttribute('aria-pressed',String(d===day));
    grid.append(choose);
    const line=element('div');line.dataset.drop=d;line.className='weekLine';
    line.append(button(d.slice(5),()=>selectDay(d)));
    for(const a of rows){
      const item=items.get(a.item);
      if(mode==='table'&&a.time!=null){
        const hour=d===a.first?Number(agendaTime(a.time).slice(0,2)):0;
        const end=d===a.last&&a.finish?Number(agendaTime(a.finish-0.001).slice(0,2)):d===a.last?hour:23;
        for(let h=hour;h<=Math.max(hour,end);h++){
          const key=d+':'+h;
          if(!timed.has(key))timed.set(key,[]);
          timed.get(key).push(item);
        }
      }else{
        const chip=eventChip(item,d,(a.time!=null?agendaTime(a.time)+' ':''));
        line.append(chip);
      }
    }
    if(mode==='week'||line.children.length>1)period.append(line);
  }
  if(mode!=='table')return;
  const table=element('div');table.className='hours';
  for(let h=0;h<24;h++){
    table.append(element('small',String(h).padStart(2,'0')));
    for(const d of days){
      const slot=element('div');slot.dataset.drop=d;slot.dataset.hour=h;
      for(const item of timed.get(d+':'+h)||[])slot.append(eventChip(item,d,''));
      if(!slot.children.length)slot.onclick=()=>{
        if(!sameAgendaZone()){
          alert('시간표는 Mac 시간대입니다. ＋ 버튼에서 휴대폰 시간대로 입력하세요.');
          return;
        }
        selectDay(d);editEvent(null);$('allDay').checked=false;$('times').hidden=false;
        $('begin').value=String(h).padStart(2,'0')+':00';
        $('finishTime').value=String((h+1)%24).padStart(2,'0')+':00';
        if(h===23)$('lastDate').value=offsetDay(d,1);
        $('title').focus();$('add').scrollIntoView({block:'center'});
      };
      table.append(slot);
    }
  }
  period.append(table);
  table.scrollTop=scrollTop;
}
function movable(item){
  return enhanced()&&item.stamp&&!pending(item.id)&&item.frequency==='None'&&!item.external;
}
function eventChip(item,day,prefix){
  const b=button(prefix+item.title,()=>selectDay(day));
  b.className='chip';b.title=item.title;
  if(movable(item))draggableEvent(b,item);
  return b;
}
function draggableEvent(handle,item){
  handle.classList.add('dragHandle');
  handle.onpointerdown=e=>{
    if(!e.isPrimary||e.button!==0)return;
    handle.setPointerCapture(e.pointerId);
    let ghost,target;
    handle.onpointermove=p=>{
      if(!ghost&&Math.hypot(p.clientX-e.clientX,p.clientY-e.clientY)<7)return;
      if(!ghost){
        ghost=element('div',item.title);ghost.className='ghost';document.body.append(ghost);
      }
      ghost.style.left=p.clientX+'px';ghost.style.top=p.clientY+'px';
      target?.classList.remove('dropHere');
      target=document.elementFromPoint(p.clientX,p.clientY)?.closest('[data-drop]');
      target?.classList.add('dropHere');
      const scroll=handle.closest('.hours');
      if(scroll){
        const r=scroll.getBoundingClientRect();
        if(p.clientY<r.top+28)scroll.scrollTop-=14;
        if(p.clientY>r.bottom-28)scroll.scrollTop+=14;
      }
      if(p.clientY<90)window.scrollBy(0,-14);
      if(p.clientY>innerHeight-50)window.scrollBy(0,14);
    };
    function end(p){
      ghost?.remove();target?.classList.remove('dropHere');
      handle.onpointermove=handle.onpointerup=handle.onpointercancel=handle.onlostpointercapture=null;
      if(ghost&&p.type==='pointerup'){
        handle.addEventListener('click',x=>x.stopImmediatePropagation(),{capture:true,once:true});
        if(target)run(()=>moveEvent(item,target.dataset.drop,target.dataset.hour));
      }
    }
    handle.onpointerup=handle.onpointercancel=handle.onlostpointercapture=end;
  };
}
async function moveEvent(item,first,hour){
  if(!movable(item))return;
  if((!item.allDay||hour!=null)&&!sameAgendaZone())throw Error('Mac과 휴대폰의 시간대가 달라 시간 지정 일정은 편집 화면에서 이동하세요.');
  if(hour!=null&&item.allDay&&item.startDay&&item.lastDay!==item.startDay&&
     !confirm('여러 날에 걸친 종일 일정을 선택한 시간부터 한 시간짜리 일정으로 변경할까요?'))return;
  const d={first,allDay:item.allDay&&hour==null,frequency:'None',zone:zoneName()};
  if(d.allDay){
    const span=item.startDay?(Date.parse(item.lastDay)-Date.parse(item.startDay))/86400000:0;
    d.last=offsetDay(first,span);
  }else{
    const time=hour!=null?String(hour).padStart(2,'0')+':00':clockText(item.begin);
    d.begin=Date.parse(first+'T'+time)/1000;
    if(clockText(d.begin)!==time)throw Error('서머타임 때문에 선택한 시각을 사용할 수 없습니다.');
    d.finish=d.begin+(item.allDay?3600:item.finish-item.begin);
    d.last=civil(new Date(d.finish*1000));
  }
  await saveCalendar(item.title,item.category,d,item);
  selectDay(first);notice('이동했습니다. Mac 확인 대기 중');
}
