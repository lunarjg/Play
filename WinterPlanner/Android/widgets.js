let lastWidgetData='';
function widgetData(s,agenda,items,today,privateMode){
  if(!s)return {linked:false};
  const start=today.slice(0,7)+'-01',end=offsetDay(start,61);
  const days={};
  for(let d=start;d<=end;d=offsetDay(d,1)){
    if(d>=s.from&&d<=s.until)days[d]={count:0,lines:[]};
  }
  const dates=Object.keys(days);
  const fmt=new Intl.DateTimeFormat('en-GB',{hour:'2-digit',minute:'2-digit',hourCycle:'h23',timeZone:s.zone});
  const rows=agenda.filter(a=>!a.local&&a.last>=start&&a.first<=end);
  // A pending series must be expanded for the widget's dates even if the
  // user is editing a different month in the app.
  for(const op of state.ops){
    if(!['edit','schedule'].includes(op.action)||!validCalendarPayload(op))continue;
    const d=JSON.parse(op.payload);
    if(!d.metadataOnly)preview(op.item||op.id,d,rows,start);
  }
  rows.sort((a,b)=>(a.time??0)-(b.time??0));
  for(const a of rows){
    const item=items.get(a.item);
    if(!item||['Completed','Cancelled'].includes(item.status))continue;
    for(const day of dates){
      if(day<a.first||day>a.last)continue;
      const row=days[day];
      row.count++;
      if(!privateMode&&row.lines.length<6){
        const time=a.time==null?'종일':day===a.first?fmt.format(a.time*1000):'계속';
        row.lines.push(time+'  '+String(item.title).replace(/\s+/g,' ').slice(0,60));
      }
    }
  }
  const pending=state.ops.length;
  const checked=state.lastCheck?new Date(state.lastCheck).toLocaleString('ko-KR',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'}):'저장된 일정';
  return {linked:true,days,footer:(pending?pending+'건 대기 · ':'')+checked};
}
function publishWidget(agenda,items){
  const today=civil();
  const key=[state.rev,today,!!state.snapshot,localStorage.hideTitles].join('/');
  if(lastWidgetData===key)return;
  lastWidgetData=key;
  try{
    const data=widgetData(state.snapshot,agenda,items,today,localStorage.hideTitles==='yes');
    nativeFile('widget',JSON.stringify(data)).catch(()=>{lastWidgetData='';$('widgetNote').textContent='위젯 갱신 실패 · 앱을 다시 열어 확인하세요.'});
  }catch(e){lastWidgetData='';$('widgetNote').textContent='위젯에 표시할 날짜를 확인하세요.'}
}
$('hideTitles').checked=localStorage.hideTitles==='yes';
$('hideTitles').onchange=()=>{localStorage.hideTitles=$('hideTitles').checked?'yes':'no';render()};
for(const [id,type] of [['pinAgenda','agenda'],['pinMonth','month']]){
  $(id).onclick=async()=>{
    try{if(await nativeFile('pin',type)==='true')return}catch{}
    $('widgetNote').textContent='홈 화면을 길게 누른 뒤 위젯 → Winter Planner를 선택하세요.';
  };
}
window.widgetRoute=route=>{
  if(!state.snapshot){tab('sync');return}
  const day=/^\d{4}-\d{2}-\d{2}$/.test(route)?route:civil();
  if(editing||$('title').value.trim()){
    if(!confirm('현재 작성 중인 일정을 닫고 위젯에서 선택한 날짜를 열까요?'))return;
    editEvent(null);
  }
  tab('agenda');selectDay(day);
  if(route==='add')$('quickAdd').click();
  else $('dated').scrollIntoView({block:'center'});
};
