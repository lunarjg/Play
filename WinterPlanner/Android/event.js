let editing=null,formBaseline='';
const eventFields=()=>JSON.stringify(['when','lastDate','begin','finishTime','frequency','until'].map(id=>$(id).value).concat($('allDay').checked));
const enhanced=()=>state.snapshot?.mobileVersion>=15;
const zoneName=()=>Intl.DateTimeFormat().resolvedOptions().timeZone;
const clockText=t=>new Date(t*1000).toTimeString().slice(0,5);
function pending(id){return state.ops.some(o=>o.item===id||o.id===id)}
function button(text,click){
  const b=element('button',text);b.type='button';b.onclick=click;return b;
}
function calendarDay(t){
  const parts=new Intl.DateTimeFormat('en-CA',{timeZone:state.snapshot.zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(t*1000);
  return ['year','month','day'].map(k=>parts.find(x=>x.type===k).value).join('-');
}
// Show pending repeats for the visible month and its adjoining weeks.
// Mac receipts replace this preview with authoritative recurrence exceptions.
function preview(id,d,agenda,widgetStart){
  if(!d.first)return;
  const span=(Date.parse(d.last)-Date.parse(d.first))/86400000;
  const add=day=>{
    const a={item:id,first:day,last:offsetDay(day,span),local:true};
    if(!d.allDay){
      const time=new Date(d.begin*1000);
      a.time=Date.parse(day+'T'+time.toTimeString().slice(0,8))/1000;
      if(day===d.first)a.time=d.begin;
      a.finish=a.time+(d.finish-d.begin);
      a.first=calendarDay(a.time);a.last=calendarDay(a.finish-0.001);
    }
    agenda.push(a);
  };
  if(d.frequency==='None'){add(d.first);return}
  const anchor=widgetStart||($('day').value||civil()).slice(0,7)+'-01';
  const lo=offsetDay(anchor,-8-Math.min(3660,span)),hi=offsetDay(anchor,widgetStart?63:39);
  for(let day=lo>d.first?lo:d.first;day<=hi&&(!d.until||day<=d.until);day=offsetDay(day,1)){
    if(d.frequency==='Weekly'&&(Date.parse(day)-Date.parse(d.first))%604800000!==0)continue;
    if(d.frequency==='Monthly'&&day.slice(8)!==d.first.slice(8))continue;
    if(d.frequency==='Yearly'&&day.slice(5)!==d.first.slice(5))continue;
    add(day);
  }
}
function projectEdits(items,agenda){
  const removed=new Set();
  for(const op of state.ops){
    if(op.action==='trash'){items.delete(op.item);removed.add(op.item)}
    if(!['schedule','edit'].includes(op.action))continue;
    if(!validCalendarPayload(op))continue;
    const d=JSON.parse(op.payload),id=op.item||op.id;
    const original=items.get(id);
    if(original&&d.metadataOnly){
      items.set(id,{...original,title:op.title,category:op.category});continue;
    }
    removed.add(id);
    const old=items.get(id);
    items.set(id,{...old,id,title:op.title,category:op.category,startDay:d.first,frequency:d.frequency,
      allDay:d.allDay,status:old?.status==='Completed'?'Completed':d.first?'Confirmed':'Unscheduled'});
    preview(id,d,agenda);
  }
  return {items:[...items.values()],agenda:agenda.filter(a=>a.local||!removed.has(a.item))};
}
async function queueChange(op){
  await change(s=>{
    if(!s.snapshot||s.snapshot.mobileVersion<15)throw Error('Mac 2.9.0에서 다시 동기화하세요.');
    if(op.item&&s.ops.some(o=>o.item===op.item||o.id===op.item))throw Error('먼저 이전 변경을 동기화하세요.');
    if(!validCalendarPayload(op))throw Error('일정 입력값을 확인하세요.');
    enqueue(s,op);
  });
  exchange();
}
function editEvent(item){
  editing=item;
  $('add').reset();
  $('add').querySelector('h2').textContent=item?'일정 수정':'새 일정';
  $('times').title=zoneName();
  $('editError').textContent='';
  $('title').value=item?.title||'';
  $('category').value=item?.category||'Self Study';
  $('when').value=item?item.startDay||'':$('day').value;
  $('lastDate').value=item?.lastDay||'';
  $('allDay').checked=item?.allDay!==false;
  $('times').hidden=$('allDay').checked;
  if(item?.begin!=null){
    $('begin').value=clockText(item.begin);$('finishTime').value=clockText(item.finish);
    $('when').value=civil(new Date(item.begin*1000));$('lastDate').value=civil(new Date(item.finish*1000));
  }
  $('frequency').value=item?.frequency||'None';$('until').value=item?.until||'';
  // Changing the start of a one-day item should not leave yesterday's end
  // date in the form. A blank end already means the same civil day.
  if($('when').value===$('lastDate').value)$('lastDate').value='';
  formBaseline=eventFields();
}
function decorateRow(row,item){
  if(!enhanced())return;
  if(pending(item.id)){
    row.children[1].append(element('small','Mac 확인 대기'));
    if(state.ops.some(o=>o.item===item.id||o.action==='schedule'&&o.id===item.id))row.querySelectorAll('button').forEach(b=>b.disabled=true);
    return;
  }
  const actions=element('div');actions.className='row actions';
  actions.append(button('수정',()=>{
    if(item.frequency!=='None'&&!confirm('전체 반복 시리즈를 수정할까요?'))return;
    editEvent(item);$('add').scrollIntoView({block:'center'});
  }),button('삭제',()=>{
    if(confirm(item.title+(item.frequency!=='None'?' 전체 시리즈':'')+'을 휴지통으로 옮길까요?'))
      run(()=>queueChange({action:'trash',item:item.id,payload:JSON.stringify({stamp:item.stamp})}));
  }));
  if(movable(item)){
    const handle=button('⠿ 이동',()=>notice('이동 버튼을 날짜 칸으로 끌어 놓으세요.'));
    draggableEvent(handle,item);actions.append(handle);
  }
  if(item.startDay&&item.frequency==='None')actions.append(button('기기 캘린더에 저장',()=>{
    run(()=>nativeFile('exportEvent',JSON.stringify(item)));
  }));
  row.children[1].append(actions);
}
function renderExtra(day,agenda,items){
  showPeriod(day,agenda,items);renderDevice(day,items);
  $('times').dataset.zone=sameAgendaZone()?'':'휴대폰 시간대 · '+zoneName();
  $('deleted').replaceChildren(...(state.snapshot?.trash||[]).map(x=>{
    const line=element('p',x.title+' ');
    if(pending(x.id))line.append('복원 대기');
    else line.append(button('복원',()=>run(()=>queueChange({action:'restore',item:x.id,payload:JSON.stringify({stamp:x.stamp})}))));
    return line;
  }));
  if(!$('deleted').children.length)$('deleted').textContent='휴지통이 비어 있습니다.';
}
function saveCalendar(title,category,d,item=null){
  return queueChange({action:item?'edit':'schedule',item:item?.id,title,category,payload:JSON.stringify({...d,stamp:item?.stamp})});
}
$('allDay').onchange=()=>{$('times').hidden=$('allDay').checked};
$('resetEvent').onclick=()=>editEvent(null);
$('quickAdd').onclick=()=>{editEvent(null);$('title').focus();$('add').scrollIntoView({block:'center'})};
$('undated').onclick=()=>{
  for(const id of ['when','lastDate','until'])$(id).value='';
  $('frequency').value='None';$('allDay').checked=true;$('times').hidden=true;$('title').focus();
};
const oldSubmit=$('add').onsubmit;
$('add').onsubmit=async e=>{
  e.preventDefault();
  const first=$('when').value||null,last=$('lastDate').value||first,allDay=$('allDay').checked;
  const frequency=$('frequency').value,until=frequency==='None'?null:$('until').value||null;
  try{
    const title=$('title').value.trim(),category=$('category').value;
    if(!title)throw Error('제목을 입력하세요.');
    if(!first&&(last||!allDay||frequency!=='None'))throw Error('먼저 시작 날짜를 선택하세요.');
    if(last<first||until&&until<first)throw Error('종료일이 시작일보다 빠릅니다.');
    if(!state.snapshot)throw Error('연결 탭에서 Mac 일정을 먼저 불러오세요.');
    if(!editing&&allDay&&frequency==='None'&&last===first){
      $('editError').textContent='';
      return oldSubmit(e);
    }
    if(!enhanced())throw Error('시간 지정과 반복은 Mac 2.9.0으로 업데이트하고 다시 동기화하세요.');
    const metadataOnly=!!editing&&formBaseline===eventFields();
    if(editing&&!metadataOnly&&!editing.allDay&&editing.frequency!=='None'&&editing.eventZone!==zoneName())throw Error('다른 시간대의 반복 시간은 Mac에서 수정하세요.');
    const d={first,last,allDay,frequency,until,zone:zoneName(),metadataOnly};
    if(!allDay){
      d.begin=metadataOnly?editing.begin:Date.parse(first+'T'+$('begin').value)/1000;
      d.finish=metadataOnly?editing.finish:Date.parse(last+'T'+$('finishTime').value)/1000;
      if(!metadataOnly&&(clockText(d.begin)!==$('begin').value||clockText(d.finish)!==$('finishTime').value))
        throw Error('시작·종료 시각과 서머타임을 확인하세요.');
      if(!metadataOnly&&!(d.begin<d.finish))throw Error('종료 시간은 시작 시간보다 늦어야 합니다.');
    }
    await saveCalendar(title,category,d,editing);
    if(first)selectDay(!allDay?calendarDay(d.begin):first);
    editEvent(null);$('dated').scrollIntoView({block:'center'});
  }catch(err){$('editError').textContent=err.message}
};
