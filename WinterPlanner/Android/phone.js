// Transport for the bundled page. Keep edits until the Mac acknowledges their IDs.
let sequence=0;
const callbacks=new Map();
function nativeFile(method,arg=''){
  return new Promise((resolve,reject)=>{
    const id=++sequence;
    callbacks.set(id,{resolve,reject});
    PlannerFiles.request(id,method,arg);
  });
}
window.plannerReply=(id,error)=>{
  const data=PlannerFiles.take(id), job=callbacks.get(id);
  callbacks.delete(id);
  if(job)error?job.reject(Error(error)):job.resolve(data);
};
async function phoneExchange(local){
  const links=JSON.parse(await nativeFile('status'));
  if(!links.mac||!links.phone)throw Error('Mac과 Android 파일을 모두 선택하세요.');
  const snapshot=JSON.parse(await nativeFile('snapshot'));
  // Validate identity, monotonic revision and receipt history before touching Drive.
  receive(structuredClone(local),snapshot);
  if(!local.snapshot&&local.ops.length)throw Error('Mac 파일을 먼저 연결하세요.');
  const old=JSON.parse(await nativeFile('queue'));
  if(old.kind==='empty' && (old.format!==1||Object.keys(old).length!==2))throw Error('잘못된 변경 파일입니다.');
  const merged=combine_(snapshot,old,local.snapshot?.pair||'',local.ops);
  if(!merged.operations.every(validOp))throw Error('변경 파일의 일정 형식이 올바르지 않습니다. 기존 파일은 유지됩니다.');
  if(JSON.stringify(old)!==JSON.stringify(merged) && (old.kind!=='empty'||merged.operations.length))
    await nativeFile('commit',JSON.stringify(merged));
  return {snapshot};
}
async function links(){
  const l=JSON.parse(await nativeFile('status'));
  $('mac').textContent=l.mac?'✓ Mac 연결됨':'① Mac 파일 선택';
  $('phone').textContent=l.phone?'✓ Android 연결됨':'② Android 파일 선택';
  $('disconnect').hidden=!l.mac&&!l.phone;
  $('autoSync').disabled=!l.mac||!l.phone;
}
for(const method of ['mac','phone','disconnect']){
  $(method).onclick=()=>run(async()=>{
    if(busy)throw Error('동기화가 끝나면 다시 누르세요.');
    await change(s=>{s.automatic=false});
    await nativeFile(method);
    await links();
    transfer(method==='disconnect'?'연결을 해제했습니다. 저장된 일정은 유지됩니다.':'두 파일을 선택한 뒤 지금 동기화를 누르세요.');
  });
}
$('openFile').onclick=()=>run(async()=>{
  const data=JSON.parse(await nativeFile('import'));
  if(data.clock&&!data.clock.id&&!confirm('예전 타이머를 복원할까요? 이미 기록했다면 중복될 수 있습니다.'))data.clock=null;
  await change(s=>importMobile(s,data));
  notice('Mac 데이터를 불러왔습니다.');tab('agenda');
});
function nativeSave(name,data){
  run(async()=>{
    await nativeFile('save',JSON.stringify({name,text:JSON.stringify(data)}));
    notice('저장했습니다. '+name);
  });
}
function monthGrid(day,agenda){
  if(!day)return;
  const first=new Date(day+'T12:00:00');
  first.setDate(1);
  const end=new Date(first);
  end.setMonth(first.getMonth()+1,0);
  $('month').textContent=first.getFullYear()+'년 '+(first.getMonth()+1)+'월';
  const grid=$('dates');
  grid.replaceChildren(...Array.from('일월화수목금토',x=>element('small',x)));
  for(let i=0;i<first.getDay();i++)grid.append(element('span'));
  const today=civil();
  for(let i=1;i<=end.getDate();i++){
    first.setDate(i);
    const date=civil(first), button=element('button',i);
    const count=agenda.reduce((n,e)=>n+Number(e.first<=date&&date<=e.last),0);
    button.classList.toggle('marked',count>0);
    button.classList.toggle('today',date===today);
    button.setAttribute('aria-label',date+' 일정 '+count+'개');
    button.setAttribute('aria-pressed',String(date===day));
    button.onclick=()=>selectDay(date);
    grid.append(button);
  }
}
function selectDay(day){
  $('day').value=day;
  if(!editing)$('when').value=day;
  render();
}
for(const [id,delta] of [['prev',-1],['next',1]]){
  $(id).onclick=()=>{
    const d=new Date(($('day').value||civil())+'T12:00:00');
    if(mode!=="month"){selectDay(offsetDay(civil(d),delta*7));return}
    d.setMonth(d.getMonth()+delta,1);
    selectDay(civil(d));
  };
}
$('today').onclick=()=>selectDay(civil());
$('day').onchange=()=>selectDay($('day').value||civil());
$('when').value=$('day').value;
$('undated').onclick=()=>{$('when').value='';$('title').focus()};
run(links);
$('quickAdd').onclick=()=>{
  $('when').value=$('day').value;
  $('title').focus();
  $('add').scrollIntoView({block:'center'});
};
