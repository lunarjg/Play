const durationLabel=s=>Math.floor(s/3600)+'시간 '+Math.floor(s%3600/60)+'분';
function studyEdit(action,old){
  const goal=action==='target';
  $('studyHeading').textContent=goal?'집중 목표 수정':old?'프로젝트 수정':'새 프로젝트';
  $('studyTitle').value=old?.title||'';
  $('studyUnit').textContent=goal?'목표 시간':'주간 목표 시간';
  $('studyHours').min=goal?'0.01':'0';$('studyHours').max=goal?'100000':'168';
  $('studyHours').value=goal?old.target:old?.weekly||0;
  $('studyKind').hidden=!!old;$('research').checked=false;$('studyError').textContent='';
  $('studyEdit').showModal();
  $('studyForm').onsubmit=async e=>{
    e.preventDefault();
    const title=$('studyTitle').value.trim();
    if(!title)return;
    try{
      await queueChange({action,title,hours:Number($('studyHours').value),item:old?.id,
        payload:old?.title,seconds:goal?old.target:old?.weekly,marked:$('research').checked});
      $('studyEdit').close();
    }catch(e){$('studyError').textContent=e.message}
  };
}
$('studyCancel').onclick=()=>$('studyEdit').close();
$('newProject').onclick=()=>studyEdit('project');
function renderStudy(){
  const s=state.snapshot;
  $('newProject').hidden=!enhanced();
  $('shelf').replaceChildren();$('trend').replaceChildren();$('breakdown').replaceChildren();$('totals').replaceChildren();
  $('statsDate').textContent=enhanced()?s.asOf+' 기준 · Mac에 저장된 기록':'Mac 2.9.0에서 동기화하면 표시됩니다.';
  if(!s)return;
  for(const [i,p] of s.projects.entries()){
    if(p.kind==='Study'){
      const study=button((p.book?.title||p.title)+' · 공부 시작',()=>{
        if(state.clock)return;
        $('project').value=p.id;$('start').click();
      });
      study.disabled=!!state.clock;
      $('shelf').append(study);
    }
    if(!enhanced())continue;
    const row=$('projects').children[i]?.firstElementChild;
    row?.append(element('small','주간 목표 '+p.weekly+'시간'));
    if(!pending(p.id))row?.append(button('수정',()=>studyEdit('project',p)));
    else row?.append(element('small','변경 대기'));
    $('breakdown').append(element('p',p.title+' · '+durationLabel(p.monthSeconds||0)));
  }
  if(!enhanced())return;
  for(const [i,g] of s.goals.entries()){
    if(g.metric==='Focus time'&&!pending(g.id))$('goalList').children[i]?.append(button('수정',()=>studyEdit('target',g)));
  }
  const seconds=Array.from({length:30},(_,i)=>s.dailySeconds?.[offsetDay(s.asOf,-i)]||0);
  for(const n of [1,7,30]){
    const total=seconds.slice(0,n).reduce((a,b)=>a+b,0);
    const card=element('div',n===1?'오늘':'최근 '+n+'일');
    card.append(element('h3',durationLabel(total)));$('totals').append(card);
  }
  const high=Math.max(...seconds.slice(0,7),1);
  for(let i=6;i>=0;i--){
    const day=offsetDay(s.asOf,-i),line=element('div'),bar=element('progress');
    bar.max=high;bar.value=seconds[i];line.append(element('small',day.slice(5)),bar,element('small',durationLabel(seconds[i])));
    $('trend').append(line);
  }
}
