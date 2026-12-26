// Invalidate a previous installation's badge even on a manual version jump.
const installedRelease='@VERSION@';
if(localStorage.checkedRelease!==installedRelease){
  localStorage.removeItem('availableVersion');
  localStorage.removeItem('lastUpdate');
  localStorage.checkedRelease=installedRelease;
}
if(localStorage.availableVersion&&localStorage.availableVersion!==installedRelease){
  $('installUpdate').hidden=false;
  $('badge').dataset.update='새 버전';
  $('versionNote').textContent=localStorage.availableVersion+' 다운로드 완료';
}
async function checkUpdate(install=false){
  $('checkUpdate').disabled=$('installUpdate').disabled=true;
  $('versionNote').textContent='새 버전 확인 중…';
  try{
    const version=await nativeFile(install?'install':'update');
    localStorage.availableVersion=version;
    $('installUpdate').hidden=!version;
    $('versionNote').textContent=version?version+' 다운로드 완료 · 설치를 누르세요. 권한 설정이 열리면 허용 후 다시 누르세요.':'최신 버전입니다.';
    localStorage.lastUpdate=Date.now();
    $('badge').dataset.update=version?'새 버전':'';
  }catch(e){$('versionNote').textContent='업데이트 서버에 연결하거나 파일을 검증하지 못했습니다.'}
  finally{$('checkUpdate').disabled=$('installUpdate').disabled=false}
}
$('checkUpdate').onclick=()=>checkUpdate();
$('installUpdate').onclick=()=>checkUpdate(true);
$('autoUpdate').checked=localStorage.autoUpdate!=='off';
$('autoUpdate').onchange=()=>{localStorage.autoUpdate=$('autoUpdate').checked?'on':'off'};
if($('autoUpdate').checked&&Date.now()-Number(localStorage.lastUpdate||0)>86400000)checkUpdate();
