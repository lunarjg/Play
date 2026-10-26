// UI translations. Each entry: [한국어, English, 日本語, 简体中文, Español].
// A missing translation falls back to English. Values may contain simple HTML (<b>, <br>);
// {name} placeholders are filled by t(key, {name}) — escape user text before passing it
// when the result goes into innerHTML.

import { settings } from './store.js';

export const LANGS = [
  ['ko', '한국어'],
  ['en', 'English'],
  ['ja', '日本語'],
  ['zh', '简体中文'],
  ['es', 'Español'],
];
const ORDER = LANGS.map(([code]) => code);
const LOCALES = { ko: 'ko-KR', en: 'en-US', ja: 'ja-JP', zh: 'zh-CN', es: 'es-ES' };

const M = {
  // ---- common
  appName: ['노트 뷰어', 'Note Viewer', 'ノートビューア', '笔记查看器', 'Visor de notas'],
  appDesc: ['Google 드라이브에 백업된 PDF 노트를 휴대폰에서 보기 좋게 보는 뷰어', 'Read the PDF notes in your Google Drive beautifully on your phone', 'Google ドライブの PDF ノートをスマホで快適に読めるビューア', '在手机上舒适地阅读 Google 云端硬盘中的 PDF 笔记', 'Lee cómodamente en tu móvil las notas PDF de Google Drive'],
  cancel: ['취소', 'Cancel', 'キャンセル', '取消', 'Cancelar'],
  ok: ['확인', 'OK', 'OK', '确定', 'Aceptar'],
  close: ['닫기', 'Close', '閉じる', '关闭', 'Cerrar'],
  done: ['완료', 'Done', '完了', '完成', 'Listo'],
  select: ['선택', 'Select', '選択', '选择', 'Seleccionar'],
  delete: ['삭제', 'Delete', '削除', '删除', 'Eliminar'],
  restore: ['복구', 'Restore', '復元', '恢复', 'Restaurar'],
  copy: ['복사', 'Copy', 'コピー', '复制', 'Copiar'],
  copied: ['복사했습니다', 'Copied', 'コピーしました', '已复制', 'Copiado'],
  connect: ['연결', 'Connect', '接続', '连接', 'Conectar'],
  disconnect: ['연결 해제', 'Disconnect', '接続を解除', '断开连接', 'Desconectar'],
  save: ['저장', 'Save', '保存', '保存', 'Guardar'],
  open: ['열기', 'Open', '開く', '打开', 'Abrir'],
  go: ['이동', 'Go', '移動', '前往', 'Ir'],
  retry: ['다시 시도', 'Try again', '再試行', '重试', 'Reintentar'],
  reconnect: ['다시 연결', 'Reconnect', '再接続', '重新连接', 'Reconectar'],
  refresh: ['새로고침', 'Refresh', '更新', '刷新', 'Actualizar'],
  setUp: ['설정', 'Set up', '設定', '设置', 'Configurar'],
  none: ['없음', 'None', 'なし', '无', 'Ninguno'],
  today: ['오늘', 'Today', '今日', '今天', 'Hoy'],
  yesterday: ['어제', 'Yesterday', '昨日', '昨天', 'Ayer'],
  justNow: ['방금 전', 'just now', 'たった今', '刚刚', 'ahora mismo'],
  countN: ['{n}개', '{n}', '{n}件', '{n} 个', '{n}'],
  pagesCount: ['{n}페이지', '{n} pages', '{n}ページ', '{n} 页', '{n} páginas'],
  pageN: ['{n}페이지', 'Page {n}', '{n}ページ', '第 {n} 页', 'Página {n}'],

  // ---- navigation / static page
  tabLibrary: ['서재', 'Library', '本棚', '书架', 'Biblioteca'],
  tabSearch: ['검색', 'Search', '検索', '搜索', 'Buscar'],
  tabSettings: ['설정', 'Settings', '設定', '设置', 'Ajustes'],
  back: ['뒤로', 'Back', '戻る', '返回', 'Atrás'],
  bookmark: ['책갈피', 'Bookmark', 'しおり', '书签', 'Marcador'],
  more: ['더 보기', 'More', 'その他', '更多', 'Más'],
  searchInNote: ['이 노트에서 검색', 'Search this note', 'このノート内を検索', '在此笔记中搜索', 'Buscar en esta nota'],
  prevResult: ['이전 결과', 'Previous result', '前の結果', '上一个结果', 'Resultado anterior'],
  nextResult: ['다음 결과', 'Next result', '次の結果', '下一个结果', 'Resultado siguiente'],
  loading: ['불러오는 중…', 'Loading…', '読み込み中…', '正在加载…', 'Cargando…'],
  preparingPages: ['페이지 준비 중…', 'Preparing pages…', 'ページを準備中…', '正在准备页面…', 'Preparando páginas…'],
  goToPage: ['페이지로 이동', 'Go to page', 'ページへ移動', '跳转到页面', 'Ir a la página'],
  pageList: ['페이지 목록', 'Pages', 'ページ一覧', '页面列表', 'Páginas'],
  segThumbs: ['썸네일', 'Pages', 'ページ', '缩略图', 'Páginas'],
  segBookmarks: ['책갈피', 'Bookmarks', 'しおり', '书签', 'Marcadores'],
  segOutline: ['개요', 'Outline', '目次', '目录', 'Índice'],

  // ---- library data
  demoLecture: ['선형대수 강의 노트', 'Linear Algebra Lecture Notes', '線形代数の講義ノート', '线性代数课堂笔记', 'Apuntes de álgebra lineal'],
  demoPlanner: ['2026 디지털 플래너', '2026 Digital Planner', '2026 デジタルプランナー', '2026 电子手账', 'Agenda digital 2026'],
  folderImported: ['이 기기에서 가져옴', 'Imported on this device', 'この端末から追加', '从本设备导入', 'Importados en este dispositivo'],
  folderSamples: ['샘플 노트', 'Sample notes', 'サンプルノート', '示例笔记', 'Notas de ejemplo'],
  errSampleLoad: ['샘플 파일을 불러오지 못했습니다.', "Couldn't load the sample file.", 'サンプルファイルを読み込めませんでした。', '无法加载示例文件。', 'No se pudo cargar el archivo de ejemplo.'],
  errLocalMissing: ['기기에 저장된 파일을 찾을 수 없습니다.', "Couldn't find the file on this device.", '端末内のファイルが見つかりません。', '在本设备上找不到该文件。', 'No se encontró el archivo en este dispositivo.'],
  staleOnline: ['최신 버전을 받을 수 없어 저장된 버전을 표시합니다', "Couldn't get the latest version — showing the saved copy", '最新版を取得できないため保存済みの版を表示します', '无法获取最新版本，正在显示已保存的版本', 'No se pudo obtener la última versión; se muestra la copia guardada'],
  staleOffline: ['오프라인 · 저장된 버전을 표시합니다', 'Offline — showing the saved copy', 'オフライン · 保存済みの版を表示します', '离线 · 正在显示已保存的版本', 'Sin conexión: se muestra la copia guardada'],
  errOfflineNoCopy: ['오프라인 상태이고 이 노트의 저장된 사본이 없습니다.', "You're offline and this note hasn't been saved on the device.", 'オフラインで、このノートの保存済みコピーがありません。', '当前离线，且此笔记没有已保存的副本。', 'Estás sin conexión y esta nota no está guardada en el dispositivo.'],
  errDriveExpired: ['Google 드라이브 연결이 만료되었습니다. 다시 연결해 주세요.', 'Your Google Drive connection expired. Please reconnect.', 'Google ドライブの接続が切れました。再接続してください。', 'Google 云端硬盘连接已过期，请重新连接。', 'La conexión con Google Drive caducó. Vuelve a conectar.'],
  downloadingNote: ['노트 받는 중 · {name}', 'Downloading · {name}', 'ダウンロード中 · {name}', '正在下载 · {name}', 'Descargando · {name}'],
  offlineNow: ['오프라인 상태입니다', "You're offline", 'オフラインです', '当前处于离线状态', 'Estás sin conexión'],
  wifiTitle: ['Wi‑Fi에 연결되어 있지 않습니다', 'Not connected to Wi‑Fi', 'Wi‑Fi に接続されていません', '未连接到 Wi‑Fi', 'No estás conectado a Wi‑Fi'],
  wifiMsg: ['모바일 데이터로 지금 동기화할까요?', 'Sync now using mobile data?', 'モバイルデータで今すぐ同期しますか？', '要使用移动数据立即同步吗？', '¿Sincronizar ahora con datos móviles?'],
  sync: ['동기화', 'Sync', '同期', '同步', 'Sincronizar'],
  foldersScanned: ['폴더 {n}개 확인함', 'Checked {n} folders', '{n} 個のフォルダを確認', '已检查 {n} 个文件夹', '{n} carpetas revisadas'],
  newVersion: ['이 노트의 새 버전이 있습니다', 'A newer version of this note is available', 'このノートの新しい版があります', '此笔记有新版本', 'Hay una versión más reciente de esta nota'],
  rootChosen: ['‘{name}’ 폴더를 노트 폴더로 선택했습니다', 'Using “{name}” as your notes folder', '「{name}」をノートフォルダに設定しました', '已将“{name}”设为笔记文件夹', 'Se usará «{name}» como carpeta de notas'],
  authDeveloperError: ['앱이 Google Cloud에 등록되지 않았습니다. 설정 방법의 패키지 이름과 SHA-1을 확인하세요.', "This app isn't registered in Google Cloud. Check the package name and SHA-1 in the setup guide.", 'このアプリは Google Cloud に登録されていません。設定ガイドのパッケージ名と SHA-1 を確認してください。', '此应用未在 Google Cloud 中注册。请检查设置指南中的软件包名称和 SHA-1。', 'Esta app no está registrada en Google Cloud. Revisa el nombre del paquete y el SHA-1 en la guía.'],
  authNetworkError: ['네트워크 오류로 연결하지 못했습니다', "Couldn't connect because of a network error", 'ネットワークエラーのため接続できませんでした', '网络错误，无法连接', 'No se pudo conectar por un error de red'],
  authFailed: ['연결하지 못했습니다: {e}', "Couldn't connect: {e}", '接続できませんでした: {e}', '无法连接：{e}', 'No se pudo conectar: {e}'],
  noInternet: ['인터넷에 연결되어 있지 않습니다', 'No internet connection', 'インターネットに接続されていません', '未连接到互联网', 'Sin conexión a internet'],
  driveConnected: ['Google 드라이브에 연결했습니다', 'Connected to Google Drive', 'Google ドライブに接続しました', '已连接到 Google 云端硬盘', 'Conectado a Google Drive'],

  // ---- sync chip
  chipNotSetUp: ['연결 전', 'Not set up', '未設定', '未设置', 'Sin configurar'],
  chipDownloading: ['받는 중', 'Downloading', 'ダウンロード中', '下载中', 'Descargando'],
  chipSyncing: ['동기화 중', 'Syncing', '同期中', '同步中', 'Sincronizando'],
  chipOffline: ['오프라인', 'Offline', 'オフライン', '离线', 'Sin conexión'],
  chipWaitWifi: ['Wi‑Fi 대기', 'Waiting for Wi‑Fi', 'Wi‑Fi 待ち', '等待 Wi‑Fi', 'Esperando Wi‑Fi'],
  chipNotConnected: ['연결 안 됨', 'Not connected', '未接続', '未连接', 'Sin conectar'],
  chipFailed: ['동기화 실패', 'Sync failed', '同期に失敗', '同步失败', 'Error al sincronizar'],
  syncNow: ['지금 동기화', 'Sync now', '今すぐ同期', '立即同步', 'Sincronizar ahora'],

  // ---- banners
  bannerSetupTitle: ['노트 폴더 연결하기', 'Connect your notes folder', 'ノートフォルダを接続', '连接笔记文件夹', 'Conecta tu carpeta de notas'],
  bannerSetupText: ['노트 앱의 PDF 자동 백업(Google 드라이브)을 연결하면 노트가 자동으로 동기화됩니다.', "Connect your note app's PDF auto-backup (Google Drive) and your notes sync automatically.", 'ノートアプリの PDF 自動バックアップ（Google ドライブ）を接続すると、ノートが自動で同期されます。', '连接笔记应用的 PDF 自动备份（Google 云端硬盘）后，笔记会自动同步。', 'Conecta la copia automática en PDF (Google Drive) de tu app de notas y se sincronizarán solas.'],
  bannerConnectTitle: ['Google 드라이브 연결', 'Connect Google Drive', 'Google ドライブを接続', '连接 Google 云端硬盘', 'Conectar Google Drive'],
  bannerConnectText: ['노트가 있는 드라이브 폴더를 읽기 전용으로 가져옵니다.', 'Reads the Drive folder with your notes (read-only).', 'ノートのあるドライブのフォルダを読み取り専用で読み込みます。', '以只读方式读取存放笔记的云端硬盘文件夹。', 'Lee la carpeta de Drive con tus notas (solo lectura).'],
  bannerReauthTitle: ['Google 계정 다시 연결', 'Reconnect your Google account', 'Google アカウントを再接続', '重新连接 Google 账号', 'Vuelve a conectar tu cuenta de Google'],
  bannerReauthText: ['보안을 위해 연결이 만료되었습니다. 저장된 노트는 계속 볼 수 있어요.', 'The connection expired for security. Saved notes are still available.', 'セキュリティのため接続が切れました。保存済みのノートは引き続き見られます。', '出于安全原因，连接已过期。已保存的笔记仍可查看。', 'La conexión caducó por seguridad. Tus notas guardadas siguen disponibles.'],

  // ---- cells
  itemsCount: ['{n}개 항목', '{n} items', '{n} 項目', '{n} 项', '{n} elementos'],
  resumeMeta: ['{p} / {n}페이지 · {ago}', 'p. {p} of {n} · {ago}', '{p}/{n}ページ · {ago}', '第 {p}/{n} 页 · {ago}', 'pág. {p} de {n} · {ago}'],
  notDownloaded: ['아직 받지 않음', 'Not downloaded yet', '未ダウンロード', '尚未下载', 'Aún no descargado'],
  updated: ['업데이트됨', 'Updated', '更新あり', '已更新', 'Actualizado'],
  percentRead: ['{pct}% 읽음', '{pct}% read', '{pct}% 読了', '已读 {pct}%', '{pct}% leído'],
  viewOptions: ['보기 옵션', 'View options', '表示オプション', '显示选项', 'Opciones de vista'],

  // ---- selection / delete / restore
  deselectAll: ['선택 해제', 'Deselect all', '選択を解除', '取消全选', 'Deseleccionar'],
  selectAll: ['전체 선택', 'Select all', 'すべて選択', '全选', 'Seleccionar todo'],
  nSelected: ['{n}개 선택됨', '{n} selected', '{n} 件選択', '已选择 {n} 项', '{n} seleccionados'],
  selectItems: ['항목 선택', 'Select items', '項目を選択', '选择项目', 'Selecciona elementos'],
  favorites: ['즐겨찾기', 'Favorites', 'お気に入り', '收藏', 'Favoritos'],
  onlyNotesFav: ['노트만 즐겨찾기에 추가할 수 있습니다', 'Only notes can be added to favorites', 'お気に入りに追加できるのはノートだけです', '只有笔记可以加入收藏', 'Solo las notas se pueden añadir a favoritos'],
  nFavAdded: ['{n}개를 즐겨찾기에 추가했습니다', 'Added {n} to favorites', '{n} 件をお気に入りに追加しました', '已将 {n} 项加入收藏', 'Se añadieron {n} a favoritos'],
  nFavRemoved: ['{n}개를 즐겨찾기에서 제거했습니다', 'Removed {n} from favorites', '{n} 件をお気に入りから削除しました', '已从收藏中移除 {n} 项', 'Se quitaron {n} de favoritos'],
  delLocalLine: ['휴대폰에서 가져온 PDF는 완전히 삭제됩니다.', 'PDFs imported on this phone will be deleted permanently.', 'このスマホで追加した PDF は完全に削除されます。', '从本机导入的 PDF 将被永久删除。', 'Los PDF importados en este móvil se eliminarán definitivamente.'],
  delDriveLine: ['Google 드라이브 노트는 이 앱 목록에서만 사라지고 드라이브 원본은 그대로 남습니다. (설정 → 삭제한 항목)', 'Google Drive notes are only removed from this app — the originals stay in Drive. (Settings → Deleted items)', 'Google ドライブのノートはこのアプリの一覧から消えるだけで、ドライブの元ファイルは残ります。（設定 → 削除した項目）', 'Google 云端硬盘中的笔记只会从本应用列表中移除，原文件仍保留在云端硬盘中。（设置 → 已删除的项目）', 'Las notas de Google Drive solo desaparecen de esta app; los originales siguen en Drive. (Ajustes → Elementos eliminados)'],
  delOneTitle: ['‘{name}’ 삭제', 'Delete “{name}”', '「{name}」を削除', '删除“{name}”', 'Eliminar «{name}»'],
  delManyTitle: ['{n}개 항목 삭제', 'Delete {n} items', '{n} 項目を削除', '删除 {n} 项', 'Eliminar {n} elementos'],
  deletedItems: ['삭제한 항목', 'Deleted items', '削除した項目', '已删除的项目', 'Elementos eliminados'],
  deletedItemsSub: ['목록에서 삭제한 노트·폴더를 골라서 복구합니다', 'Pick notes and folders to bring back', '一覧から削除したノートやフォルダを選んで復元します', '选择要恢复的笔记和文件夹', 'Elige notas y carpetas para recuperarlas'],
  restoreAll: ['모두 복구', 'Restore all', 'すべて復元', '全部恢复', 'Restaurar todo'],
  nRestored: ['{n}개 항목을 복구했습니다', 'Restored {n} items', '{n} 項目を復元しました', '已恢复 {n} 项', 'Se restauraron {n} elementos'],
  nothingDeleted: ['삭제한 항목 없음', 'No deleted items', '削除した項目はありません', '没有已删除的项目', 'No hay elementos eliminados'],
  allRestored: ['모두 복구되었습니다.', 'Everything has been restored.', 'すべて復元しました。', '已全部恢复。', 'Se restauró todo.'],
  deletedIntro: ['목록에서만 삭제된 항목입니다. Google 드라이브 원본은 그대로 있으며, 복구하면 문서 목록에 다시 나타납니다.', 'These were only removed from the app. The originals are still in Google Drive, and restoring puts them back in your library.', '一覧から削除しただけの項目です。Google ドライブの元ファイルは残っており、復元すると本棚に戻ります。', '这些项目只是从列表中移除，原文件仍在 Google 云端硬盘中，恢复后会重新出现在书架里。', 'Solo se quitaron de la app. Los originales siguen en Google Drive y, al restaurarlos, vuelven a tu biblioteca.'],
  sampleHint: ['연결 전 둘러보기용', 'For trying the app before connecting', '接続前のお試し用', '用于连接前试用', 'Para probar la app antes de conectar'],
  parentAlsoDeleted: ['상위 폴더도 삭제됨', 'parent folder also deleted', '親フォルダも削除済み', '上级文件夹也已删除', 'la carpeta superior también se eliminó'],
  restoredOne: ['‘{name}’ 항목을 복구했습니다', 'Restored “{name}”', '「{name}」を復元しました', '已恢复“{name}”', 'Se restauró «{name}»'],
  restoredNeedParent: ['‘{name}’ 항목을 복구했습니다. 상위 폴더 ‘{parent}’도 복구해야 보입니다', 'Restored “{name}”. Restore its folder “{parent}” too to see it', '「{name}」を復元しました。表示するには親フォルダ「{parent}」も復元してください', '已恢复“{name}”。还需恢复上级文件夹“{parent}”才能看到', 'Se restauró «{name}». Restaura también la carpeta «{parent}» para verlo'],
  deleted: ['삭제했습니다', 'Deleted', '削除しました', '已删除', 'Eliminado'],
  nDeleted: ['{n}개 항목을 삭제했습니다', 'Deleted {n} items', '{n} 項目を削除しました', '已删除 {n} 项', 'Se eliminaron {n} elementos'],

  // ---- home / library
  allNotes: ['모든 노트', 'All notes', 'すべてのノート', '全部笔记', 'Todas las notas'],
  hideFromResume: ['이어 읽기에서 숨기기', 'Remove from Continue reading', '「続きから読む」から外す', '从“继续阅读”中移除', 'Quitar de Seguir leyendo'],
  resumeHiddenToast: ['이어 읽기에서 숨겼어요. 다시 열면 돌아와요', 'Removed from Continue reading. It comes back when you open it again', '「続きから読む」から外しました。もう一度開くと戻ります', '已从“继续阅读”中移除，再次打开后会重新出现', 'Quitada de Seguir leyendo. Vuelve cuando la abras de nuevo'],
  undo: ['되돌리기', 'Undo', '元に戻す', '撤销', 'Deshacer'],
  home: ['홈', 'Home', 'ホーム', '主页', 'Inicio'],
  closeTab: ['탭 닫기', 'Close tab', 'タブを閉じる', '关闭标签页', 'Cerrar pestaña'],
  continueReading: ['이어 읽기', 'Continue reading', '続きから読む', '继续阅读', 'Seguir leyendo'],
  recentlyChanged: ['새로 바뀐 노트', 'Recently changed', '最近更新されたノート', '最近更新', 'Cambios recientes'],
  seeAll: ['모두 보기', 'See all', 'すべて表示', '查看全部', 'Ver todo'],
  emptyFolderTitle: ['빈 폴더', 'Empty folder', '空のフォルダ', '空文件夹', 'Carpeta vacía'],
  emptyFolderText: ['이 폴더에는 노트가 없습니다.', 'There are no notes in this folder.', 'このフォルダにはノートがありません。', '此文件夹中没有笔记。', 'No hay notas en esta carpeta.'],
  loadingNotes: ['노트를 불러오는 중', 'Loading your notes', 'ノートを読み込み中', '正在加载笔记', 'Cargando tus notas'],
  noNotesTitle: ['노트가 없습니다', 'No notes yet', 'ノートがありません', '还没有笔记', 'Aún no hay notas'],
  noNotesText: ['노트 앱에서 Google 드라이브로 자동 백업을 켰는지, 백업 형식이 PDF인지 확인하세요.', 'Check that your note app backs up to Google Drive automatically and that the format is PDF.', 'ノートアプリで Google ドライブへの自動バックアップがオンになっていて、形式が PDF か確認してください。', '请确认笔记应用已开启到 Google 云端硬盘的自动备份，且格式为 PDF。', 'Comprueba que tu app de notas hace copia automática en Google Drive y que el formato es PDF.'],
  noFavTitle: ['즐겨찾기 없음', 'No favorites', 'お気に入りはありません', '没有收藏', 'Sin favoritos'],
  noFavText: ['노트 이름을 누르거나 길게 눌러 즐겨찾기에 추가하세요.', 'Tap a note name, or long-press a note, to add it to favorites.', 'ノート名をタップするか長押ししてお気に入りに追加します。', '点按笔记名称或长按笔记即可加入收藏。', 'Toca el nombre de una nota o mantenla pulsada para añadirla a favoritos.'],

  // ---- search tab
  searchPlaceholder: ['노트 및 폴더 이름 검색', 'Search notes and folders', 'ノート名・フォルダ名を検索', '搜索笔记和文件夹名称', 'Buscar notas y carpetas'],
  recentlyViewed: ['최근에 본 노트', 'Recently viewed', '最近見たノート', '最近查看', 'Vistas recientemente'],
  nameMatches: ['이름 일치 {n}개', '{n} name matches', '名前が一致 {n} 件', '名称匹配 {n} 项', '{n} coincidencias de nombre'],
  noNameMatch: ['이름이 일치하는 항목이 없습니다.', 'No names match.', '名前が一致する項目はありません。', '没有名称匹配的项目。', 'Ningún nombre coincide.'],
  noteContents: ['노트 내용', 'Note contents', 'ノートの内容', '笔记内容', 'Contenido de las notas'],
  searchInSaved: ['저장된 노트 본문에서 ‘{q}’ 검색', 'Search saved notes for “{q}”', '保存済みノートの本文から「{q}」を検索', '在已保存笔记的正文中搜索“{q}”', 'Buscar «{q}» en las notas guardadas'],
  fullTextHint: ['키보드로 입력한 텍스트와 PDF 텍스트만 검색됩니다. 손글씨는 검색되지 않을 수 있어요.', 'Only typed text and PDF text can be searched. Handwriting may not be found.', '検索できるのは入力した文字と PDF のテキストだけです。手書きは見つからないことがあります。', '只能搜索键入的文字和 PDF 文本，手写内容可能无法搜到。', 'Solo se busca texto escrito con teclado y texto del PDF. La escritura a mano puede no encontrarse.'],
  notFoundInText: ['본문에서 찾지 못했습니다.', 'Not found in note text.', '本文には見つかりませんでした。', '正文中未找到。', 'No se encontró en el texto.'],
  searching: ['검색 중…', 'Searching…', '検索中…', '正在搜索…', 'Buscando…'],

  // ---- settings
  googleDrive: ['Google 드라이브', 'Google Drive', 'Google ドライブ', 'Google 云端硬盘', 'Google Drive'],
  connected: ['연결됨', 'Connected', '接続済み', '已连接', 'Conectado'],
  noteFolder: ['노트 폴더', 'Notes folder', 'ノートフォルダ', '笔记文件夹', 'Carpeta de notas'],
  notSelected: ['선택 안 됨', 'Not selected', '未選択', '未选择', 'Sin seleccionar'],
  startSetup: ['연결 설정 시작하기', 'Start setup', '接続の設定を始める', '开始设置连接', 'Empezar la configuración'],
  startSetupSub: ['처음 한 번만 하면 됩니다 (약 5분)', 'Only needed once (about 5 minutes)', '最初に一度だけ（約5分）', '只需设置一次（约 5 分钟）', 'Solo una vez (unos 5 minutos)'],
  syncDownloads: ['동기화 및 다운로드', 'Sync & downloads', '同期とダウンロード', '同步与下载', 'Sincronización y descargas'],
  wifiOnlySync: ['Wi‑Fi에서만 동기화', 'Sync on Wi‑Fi only', 'Wi‑Fi 接続時のみ同期', '仅在 Wi‑Fi 下同步', 'Sincronizar solo con Wi‑Fi'],
  wifiOnlySyncSub: ['모바일 데이터에서는 자동으로 동기화하지 않습니다', "Doesn't sync automatically on mobile data", 'モバイルデータでは自動で同期しません', '使用移动数据时不自动同步', 'No sincroniza automáticamente con datos móviles'],
  autoDownload: ['새 노트 자동 다운로드', 'Download new notes automatically', '新しいノートを自動ダウンロード', '自动下载新笔记', 'Descargar notas nuevas automáticamente'],
  autoDownloadSub: ['오프라인에서도 볼 수 있게 미리 받아 둡니다', 'Keeps them ready for offline reading', 'オフラインでも読めるよう事前に保存します', '提前下载，离线也能阅读', 'Las deja listas para leer sin conexión'],
  wifiOnlyDownload: ['Wi‑Fi에서만 자동 다운로드', 'Auto-download on Wi‑Fi only', 'Wi‑Fi 接続時のみ自動ダウンロード', '仅在 Wi‑Fi 下自动下载', 'Descarga automática solo con Wi‑Fi'],
  bgSync: ['백그라운드 동기화', 'Background sync', 'バックグラウンド同期', '后台同步', 'Sincronización en segundo plano'],
  bgSyncSub: ['앱을 닫아 두어도 바뀐 노트를 미리 받아 둡니다 (약 15분마다)', 'Fetches updated notes even when the app is closed (about every 15 min)', 'アプリを閉じていても更新されたノートを受け取ります（約15分ごと）', '即使关闭应用，也会获取更新的笔记（约每 15 分钟）', 'Descarga las notas actualizadas aunque la app esté cerrada (cada 15 min aprox.)'],
  bgNotify: ['업데이트 알림', 'Update notifications', '更新の通知', '更新通知', 'Avisos de actualización'],
  bgNotifySub: ['드라이브의 노트가 바뀌면 알림으로 알려 드립니다', 'Lets you know when a note changes on Drive', 'ドライブのノートが更新されたら通知します', '云端硬盘中的笔记有更新时通知你', 'Te avisa cuando cambia una nota en Drive'],
  bgNotifTitle: ['노트 {n}개가 업데이트됐어요', 'Notes updated: {n}', 'ノートが{n}件更新されました', '{n} 个笔记已更新', 'Notas actualizadas: {n}'],
  bgChannel: ['노트 업데이트', 'Note updates', 'ノートの更新', '笔记更新', 'Actualizaciones de notas'],
  bgNotifRationale: ['드라이브의 노트가 바뀌면 알림으로 알려 드릴까요? 다음 화면에서 알림을 허용하면 됩니다. 설정에서 언제든 끌 수 있어요.', 'Get a notification when a note changes on Drive? Allow notifications on the next screen. You can turn this off anytime in Settings.', 'ドライブのノートが更新されたら通知しますか？次の画面で通知を許可してください。設定からいつでもオフにできます。', '云端硬盘中的笔记有更新时要通知你吗？请在下一个画面允许通知。可随时在设置中关闭。', '¿Quieres un aviso cuando cambie una nota en Drive? Permite las notificaciones en la siguiente pantalla. Puedes desactivarlo en Ajustes.'],
  bgNotifAllow: ['알림 받기', 'Notify me', '通知を受け取る', '接收通知', 'Avisarme'],
  notNow: ['나중에', 'Not now', '後で', '以后再说', 'Ahora no'],
  storageFull: ['휴대폰 저장 공간이 부족해 오프라인 사본을 저장하지 못했어요. 노트는 계속 볼 수 있어요.', "Not enough storage to keep offline copies. You can still read your notes.", '空き容量が足りずオフラインコピーを保存できませんでした。ノートは引き続き読めます。', '存储空间不足，无法保存离线副本。仍可继续阅读笔记。', 'No hay espacio para guardar copias sin conexión. Puedes seguir leyendo tus notas.'],
  // _one: singular forms used when {n} is 1 (null = the language has none)
  itemsCount_one: [null, '{n} item', null, null, '{n} elemento'],
  pagesCount_one: [null, '{n} page', null, null, '{n} página'],
  foldersScanned_one: [null, 'Checked {n} folder', null, null, '{n} carpeta revisada'],
  nSelected_one: [null, null, null, null, '{n} seleccionado'],
  pagesSelected_one: [null, null, null, null, '{n} seleccionada'],
  exportPages_one: [null, '{n} page · {list}', null, null, '{n} página · {list}'],
  nDeleted_one: [null, 'Deleted {n} item', null, null, 'Se eliminó {n} elemento'],
  nRestored_one: [null, 'Restored {n} item', null, null, 'Se restauró {n} elemento'],
  imagesSaved_one: [null, 'Saved {n} image: {where}', null, null, '{n} imagen guardada: {where}'],
  nResults_one: [null, '{n} result', null, null, '{n} resultado'],
  hintRecentPdfs_one: [null, '{n} recent PDF', null, null, '{n} PDF reciente'],
  menuSubtitle_one: [null, '{n} page · on page {cur}', null, null, '{n} página · en la página {cur}'],
  newTag: ['NEW', 'NEW', '更新', '更新', 'NUEVO'],
  pickAll: ['전체 선택', 'Select all', 'すべて選択', '全选', 'Todo'],
  pickNone: ['선택 해제', 'Deselect all', '選択解除', '取消全选', 'Ninguno'],
  devModeOn: ['개발자 설정을 표시합니다', 'Developer settings shown', '開発者向け設定を表示します', '已显示开发者设置', 'Ajustes de desarrollador visibles'],
  bgNotifDenied: ['알림 권한이 꺼져 있어요. 휴대폰 설정 → 애플리케이션 → 노트 뷰어 → 알림에서 켤 수 있어요', 'Notifications are off for this app. Turn them on in phone Settings → Apps → Note Viewer → Notifications', 'このアプリの通知はオフです。端末の設定 → アプリ → ノートビューア → 通知でオンにできます', '此应用的通知已关闭。可在手机设置 → 应用 → 笔记查看器 → 通知中开启', 'Las notificaciones de esta app están desactivadas. Actívalas en Ajustes → Aplicaciones → Visor de notas → Notificaciones'],
  savedNotes: ['저장된 노트', 'Saved notes', '保存済みノート', '已保存的笔记', 'Notas guardadas'],
  savedCount: ['{n}개 · {size}', '{n} · {size}', '{n}件 · {size}', '{n} 个 · {size}', '{n} · {size}'],
  deleteAllOffline: ['오프라인 사본 모두 삭제', 'Delete all offline copies', 'オフラインコピーをすべて削除', '删除全部离线副本', 'Eliminar todas las copias sin conexión'],
  deleteAllOfflineMsg: ['Google 드라이브의 원본은 삭제되지 않습니다. 가져온 PDF도 함께 삭제됩니다.', 'Originals in Google Drive are not deleted. Imported PDFs are deleted too.', 'Google ドライブの元ファイルは削除されません。追加した PDF も削除されます。', '不会删除 Google 云端硬盘中的原文件。导入的 PDF 也会被删除。', 'Los originales de Google Drive no se eliminan. Los PDF importados también se eliminarán.'],
  thisDevice: ['이 기기', 'This device', 'この端末', '本设备', 'Este dispositivo'],
  importPdf: ['휴대폰의 PDF 가져오기', 'Import a PDF from your phone', 'スマホの PDF を追加', '从手机导入 PDF', 'Importar un PDF del móvil'],
  importPdfSub: ['다른 앱에서 내보낸 PDF를 직접 열 수 있어요', 'Open PDFs exported from other apps', '他のアプリから書き出した PDF を開けます', '可直接打开从其他应用导出的 PDF', 'Abre PDF exportados desde otras apps'],
  display: ['화면', 'Display', '表示', '显示', 'Pantalla'],
  theme: ['테마', 'Theme', 'テーマ', '主题', 'Tema'],
  themeAuto: ['자동', 'Auto', '自動', '自动', 'Auto'],
  themeLight: ['라이트', 'Light', 'ライト', '浅色', 'Claro'],
  themeDark: ['다크', 'Dark', 'ダーク', '深色', 'Oscuro'],
  docView: ['문서 보기', 'Library view', '本棚の表示', '书架视图', 'Vista de la biblioteca'],
  viewGrid: ['격자', 'Grid', 'グリッド', '网格', 'Cuadrícula'],
  viewList: ['목록', 'List', 'リスト', '列表', 'Lista'],
  language: ['언어', 'Language', '言語', '语言', 'Idioma'],
  languageAuto: ['기기 설정 따르기', 'Same as device', '端末の設定に合わせる', '跟随设备', 'Igual que el dispositivo'],
  advanced: ['고급', 'Advanced', '詳細設定', '高级', 'Avanzado'],
  packageName: ['패키지 이름', 'Package name', 'パッケージ名', '软件包名称', 'Nombre del paquete'],
  sha1: ['SHA-1 인증서 지문', 'SHA-1 certificate fingerprint', 'SHA-1 証明書フィンガープリント', 'SHA-1 证书指纹', 'Huella del certificado SHA-1'],
  oauthClientId: ['OAuth 클라이언트 ID', 'OAuth client ID', 'OAuth クライアント ID', 'OAuth 客户端 ID', 'ID de cliente OAuth'],
  redirectUri: ['리디렉션 URI', 'Redirect URI', 'リダイレクト URI', '重定向 URI', 'URI de redirección'],
  howToSetup: ['연결 설정 방법 보기', 'How to set up the connection', '接続の設定方法', '查看连接设置方法', 'Cómo configurar la conexión'],
  about: ['정보', 'About', '情報', '关于', 'Información'],
  privacy: ['개인정보처리방침', 'Privacy policy', 'プライバシーポリシー', '隐私政策', 'Política de privacidad'],
  licenses: ['오픈소스 라이선스', 'Open-source licenses', 'オープンソースライセンス', '开源许可', 'Licencias de código abierto'],
  version: ['버전', 'Version', 'バージョン', '版本', 'Versión'],
  footnote: [
    '노트 뷰어 · 읽기 전용<br>노트는 Google 드라이브와 이 기기에만 저장되며 개발자나 다른 서버로 전송되지 않습니다.<br>GoodNotes, Notability, Noteshelf는 각 소유자의 상표이며, 이 앱은 해당 회사들과 제휴 관계가 없습니다.',
    'Note Viewer · read-only<br>Your notes stay in Google Drive and on this device; nothing is sent to the developer or any other server.<br>GoodNotes, Notability and Noteshelf are trademarks of their owners. This app is not affiliated with them.',
    'ノートビューア · 読み取り専用<br>ノートは Google ドライブとこの端末にのみ保存され、開発者や他のサーバーには送信されません。<br>GoodNotes、Notability、Noteshelf は各所有者の商標であり、本アプリはそれらの企業と提携していません。',
    '笔记查看器 · 只读<br>笔记仅保存在 Google 云端硬盘和本设备中，不会发送给开发者或任何其他服务器。<br>GoodNotes、Notability、Noteshelf 是其各自所有者的商标，本应用与这些公司无关联。',
    'Visor de notas · solo lectura<br>Tus notas se quedan en Google Drive y en este dispositivo; nada se envía al desarrollador ni a otros servidores.<br>GoodNotes, Notability y Noteshelf son marcas de sus respectivos dueños. Esta app no está afiliada a ellos.',
  ],
  disconnectTitle: ['Google 드라이브 연결 해제', 'Disconnect Google Drive', 'Google ドライブの接続を解除', '断开 Google 云端硬盘', 'Desconectar Google Drive'],
  disconnectMsg: ['Google 계정에서 노트 뷰어의 드라이브 접근 권한이 해제됩니다. 이미 받아 둔 노트는 남아 있으며, 설정 → 오프라인 사본 모두 삭제로 지울 수 있어요.', "Note Viewer's access to your Drive is revoked in your Google Account. Notes already downloaded stay on this phone; remove them with Settings → Delete all offline copies.", 'Google アカウントでノートビューアのドライブへのアクセス権が取り消されます。ダウンロード済みのノートは残り、設定 → オフラインコピーをすべて削除で消せます。', '将在 Google 账号中撤销笔记查看器对云端硬盘的访问权限。已下载的笔记会保留，可在设置 → 删除全部离线副本中删除。', 'Se revocará el acceso de Visor de notas a tu Drive en tu cuenta de Google. Las notas ya descargadas se quedan en el teléfono; bórralas en Ajustes → Eliminar todas las copias sin conexión.'],

  // ---- folder picker
  myDrive: ['내 드라이브', 'My Drive', 'マイドライブ', '我的云端硬盘', 'Mi unidad'],
  pickFolderTitle: ['노트 폴더 선택', 'Choose notes folder', 'ノートフォルダを選択', '选择笔记文件夹', 'Elegir carpeta de notas'],
  openFolderFirst: ['노트가 있는 폴더를 열고 선택을 누르세요', 'Open the folder with your notes, then tap Select', 'ノートのあるフォルダを開いてから「選択」をタップしてください', '请打开存放笔记的文件夹，然后点按“选择”', 'Abre la carpeta con tus notas y toca Seleccionar'],
  syncingFolder: ['‘{name}’ 폴더를 동기화합니다', 'Syncing “{name}”', '「{name}」を同期します', '正在同步“{name}”', 'Sincronizando «{name}»'],
  findingSuggestions: ['추천 폴더를 찾는 중…', 'Looking for likely folders…', 'おすすめのフォルダを探しています…', '正在查找推荐的文件夹…', 'Buscando carpetas probables…'],
  suggested: ['추천 폴더', 'Suggested folders', 'おすすめのフォルダ', '推荐的文件夹', 'Carpetas sugeridas'],
  pickerHint: ['노트 앱의 자동 백업은 보통 앱 이름으로 된 폴더(예: <b>GoodNotes</b>)에 저장됩니다. 폴더를 열고 오른쪽 위 <b>선택</b>을 누르세요.', 'Note apps usually back up into a folder named after the app (e.g. <b>GoodNotes</b>). Open it and tap <b>Select</b> at the top right.', 'ノートアプリの自動バックアップは通常、アプリ名のフォルダ（例: <b>GoodNotes</b>）に保存されます。フォルダを開いて右上の<b>選択</b>をタップしてください。', '笔记应用的自动备份通常保存在以应用命名的文件夹中（例如 <b>GoodNotes</b>）。打开该文件夹后点按右上角的<b>选择</b>。', 'Las apps de notas suelen guardar la copia en una carpeta con su nombre (p. ej. <b>GoodNotes</b>). Ábrela y toca <b>Seleccionar</b> arriba a la derecha.'],
  noSubfolders: ['하위 폴더가 없습니다.', 'No subfolders.', 'サブフォルダはありません。', '没有子文件夹。', 'No hay subcarpetas.'],
  hintAppFolder: ['{app} 폴더로 보여요', 'Looks like a {app} folder', '{app} のフォルダのようです', '看起来是 {app} 文件夹', 'Parece una carpeta de {app}'],
  hintRecentPdfs: ['최근 PDF {n}개', '{n} recent PDFs', '最近の PDF {n} 件', '最近的 PDF {n} 个', '{n} PDF recientes'],

  // ---- item & view menus
  addFav: ['즐겨찾기에 추가', 'Add to favorites', 'お気に入りに追加', '加入收藏', 'Añadir a favoritos'],
  removeFav: ['즐겨찾기에서 제거', 'Remove from favorites', 'お気に入りから削除', '从收藏中移除', 'Quitar de favoritos'],
  deleteOffline: ['오프라인 사본 삭제', 'Delete offline copy', 'オフラインコピーを削除', '删除离线副本', 'Eliminar copia sin conexión'],
  offlineDeleted: ['오프라인 사본을 삭제했습니다', 'Offline copy deleted', 'オフラインコピーを削除しました', '已删除离线副本', 'Copia sin conexión eliminada'],
  downloadOffline: ['오프라인용으로 받기', 'Download for offline', 'オフライン用にダウンロード', '下载以供离线使用', 'Descargar para usar sin conexión'],
  favAdded: ['즐겨찾기에 추가했습니다', 'Added to favorites', 'お気に入りに追加しました', '已加入收藏', 'Añadido a favoritos'],
  favRemoved: ['즐겨찾기에서 제거했습니다', 'Removed from favorites', 'お気に入りから削除しました', '已从收藏中移除', 'Quitado de favoritos'],
  reconnectDrive: ['Google 드라이브에 다시 연결해 주세요', 'Please reconnect Google Drive', 'Google ドライブに再接続してください', '请重新连接 Google 云端硬盘', 'Vuelve a conectar Google Drive'],
  downloadingName: ['‘{name}’ 받는 중…', 'Downloading “{name}”…', '「{name}」をダウンロード中…', '正在下载“{name}”…', 'Descargando «{name}»…'],
  availableOffline: ['오프라인에서도 볼 수 있습니다', 'Available offline', 'オフラインでも読めます', '可离线查看', 'Disponible sin conexión'],
  viewTitle: ['보기', 'View', '表示', '显示', 'Vista'],
  sortDate: ['날짜순 정렬', 'Sort by date', '日付順', '按日期排序', 'Ordenar por fecha'],
  sortName: ['이름순 정렬', 'Sort by name', '名前順', '按名称排序', 'Ordenar por nombre'],
  showList: ['목록으로 보기', 'Show as list', 'リストで表示', '以列表显示', 'Ver como lista'],
  showGrid: ['격자로 보기', 'Show as grid', 'グリッドで表示', '以网格显示', 'Ver como cuadrícula'],
  onlyPdf: ['PDF 파일만 가져올 수 있습니다', 'Only PDF files can be imported', '追加できるのは PDF ファイルだけです', '只能导入 PDF 文件', 'Solo se pueden importar archivos PDF'],
  imported: ['가져왔습니다', 'Imported', '追加しました', '已导入', 'Importado'],
  shareFailed: ['‘{name}’ 파일을 열지 못했습니다', 'Couldn’t open “{name}”', '「{name}」を開けませんでした', '无法打开“{name}”', 'No se pudo abrir «{name}»'],

  // ---- opening notes
  redownload: ['최신 버전 다시 받기', 'Download latest version', '最新版を再ダウンロード', '重新下载最新版本', 'Descargar la última versión'],
  noteNotFound: ['노트를 찾을 수 없습니다', 'Note not found', 'ノートが見つかりません', '找不到笔记', 'No se encontró la nota'],
  downloadingFromDrive: ['Google 드라이브에서 받는 중…', 'Downloading from Google Drive…', 'Google ドライブからダウンロード中…', '正在从 Google 云端硬盘下载…', 'Descargando de Google Drive…'],
  cantOpenNote: ['노트를 열 수 없습니다', "Can't open this note", 'ノートを開けません', '无法打开笔记', 'No se puede abrir la nota'],
  checkConnection: ['인터넷 또는 Google 드라이브 연결을 확인해 주세요.', 'Check your internet or Google Drive connection.', 'インターネットまたは Google ドライブの接続を確認してください。', '请检查网络或 Google 云端硬盘连接。', 'Revisa tu conexión a internet o a Google Drive.'],
  downloadingLatest: ['최신 버전 받는 중…', 'Downloading the latest version…', '最新版をダウンロード中…', '正在下载最新版本…', 'Descargando la última versión…'],
  updatedToLatest: ['최신 버전으로 업데이트했습니다', 'Updated to the latest version', '最新版に更新しました', '已更新到最新版本', 'Actualizado a la última versión'],

  // ---- viewer
  tapHint: ['화면을 한 번 탭하면 메뉴가 숨겨집니다', 'Tap the page once to hide the menus', '画面を一度タップするとメニューが隠れます', '点按一下页面即可隐藏菜单', 'Toca la página una vez para ocultar los menús'],
  pageOfN: ['{cur} / {n}페이지', '{cur} of {n}', '{cur} / {n} ページ', '{cur} / {n} 页', '{cur} de {n}'],
  bookmarkAdded: ['{n}페이지에 책갈피를 추가했습니다', 'Bookmarked page {n}', '{n}ページにしおりを追加しました', '已为第 {n} 页添加书签', 'Página {n} marcada'],
  bookmarkRemoved: ['{n}페이지 책갈피를 해제했습니다', 'Removed bookmark on page {n}', '{n}ページのしおりを外しました', '已移除第 {n} 页的书签', 'Se quitó el marcador de la página {n}'],
  modifiedAt: ['수정: {d}', 'Modified: {d}', '更新: {d}', '修改时间：{d}', 'Modificado: {d}'],
  locationAt: ['위치: {p}', 'Location: {p}', '場所: {p}', '位置：{p}', 'Ubicación: {p}'],
  noBookmarksTitle: ['책갈피 없음', 'No bookmarks', 'しおりはありません', '没有书签', 'Sin marcadores'],
  noBookmarksText: ['페이지를 보면서 오른쪽 위 책갈피 버튼을 누르면 여기에 모입니다.', 'Tap the bookmark button at the top right while reading to collect pages here.', '読みながら右上のしおりボタンを押すと、ここに集まります。', '阅读时点按右上角的书签按钮，页面会汇集在这里。', 'Toca el botón de marcador arriba a la derecha mientras lees para reunir páginas aquí.'],
  noOutlineTitle: ['개요 없음', 'No outline', '目次はありません', '没有目录', 'Sin índice'],
  noOutlineText: ['노트 앱에서 개요(목차)를 추가하면 PDF에 포함되어 여기에 표시됩니다.', 'Add an outline in your note app and it will be included in the PDF and shown here.', 'ノートアプリで目次を追加すると PDF に含まれ、ここに表示されます。', '在笔记应用中添加目录后，它会包含在 PDF 中并显示在这里。', 'Si añades un índice en tu app de notas, se incluirá en el PDF y aparecerá aquí.'],
  noResults: ['‘{q}’에 대한 결과가 없습니다.', 'No results for “{q}”.', '「{q}」の検索結果はありません。', '没有“{q}”的结果。', 'No hay resultados para «{q}».'],
  handwritingNote: ['손글씨는 PDF에 텍스트로 저장되지 않아 검색되지 않을 수 있습니다.', "Handwriting isn't stored as text in the PDF, so it may not be found.", '手書きは PDF にテキストとして保存されないため、検索できないことがあります。', '手写内容不会以文本形式保存在 PDF 中，因此可能搜不到。', 'La escritura a mano no se guarda como texto en el PDF, así que puede no encontrarse.'],
  nResults: ['{n}개 결과', '{n} results', '{n} 件の結果', '{n} 个结果', '{n} resultados'],
  menuSubtitle: ['{n}페이지 · 현재 {cur}페이지', '{n} pages · on page {cur}', '{n}ページ · 現在 {cur}ページ', '共 {n} 页 · 当前第 {cur} 页', '{n} páginas · en la página {cur}'],
  goToPageMenu: ['페이지로 이동…', 'Go to page…', 'ページへ移動…', '跳转到页面…', 'Ir a la página…'],
  showPageList: ['페이지 목록 보기', 'Show all pages', 'ページ一覧を表示', '查看页面列表', 'Ver todas las páginas'],
  readingMode: ['페이지 넘기기', 'Page turning', 'ページ送り', '翻页方式', 'Paso de página'],
  modeScroll: ['스크롤', 'Scroll', 'スクロール', '滚动', 'Desplazar'],
  modeSingle: ['한 쪽씩', 'One page', '1ページずつ', '单页', 'Una página'],
  singlePageView: ['한 페이지씩 보기', 'View one page at a time', '1ページずつ表示', '单页浏览', 'Ver página por página'],
  scrollView: ['스크롤로 보기', 'Scroll through pages', 'スクロールで表示', '滚动浏览', 'Desplazar las páginas'],
  fitHeight: ['화면 높이에 맞추기', 'Fit to height', '画面の高さに合わせる', '适应高度', 'Ajustar al alto'],
  fitHeightLandscape: ['가로 화면에서 높이에 맞추기', 'Fit to height in landscape', '横向きでは高さに合わせる', '横屏时适应高度', 'Ajustar al alto en horizontal'],
  fitHeightLandscapeSub: ['가로로 볼 때 페이지 전체가 한 화면에 보입니다', 'Shows the whole page when the phone is sideways', '横向きのときページ全体が画面に収まります', '横屏时整页显示在屏幕上', 'Muestra la página completa con el teléfono en horizontal'],
  resetZoom: ['원래 크기로', 'Reset zoom', '元のサイズに戻す', '恢复原始大小', 'Restablecer zoom'],
  singleHint: ['화면 오른쪽을 탭하면 다음 페이지, 왼쪽을 탭하면 이전 페이지예요. 옆으로 밀어서 넘길 수도 있어요', 'Tap the right side for the next page and the left side for the previous one, or swipe sideways', '右側をタップで次のページ、左側で前のページ。横にスワイプしてもめくれます', '点按右侧翻到下一页，左侧翻到上一页，也可以左右滑动', 'Toca la derecha para la página siguiente y la izquierda para la anterior, o desliza de lado'],
  fitWidth: ['화면 너비에 맞추기', 'Fit to width', '画面幅に合わせる', '适应宽度', 'Ajustar al ancho'],
  extract: ['추출', 'Export', '書き出し', '导出', 'Exportar'],
  exportTitle: ['페이지 추출', 'Export pages', 'ページを書き出す', '导出页面', 'Exportar páginas'],
  pagesSelected: ['{n}페이지 선택됨', '{n} selected', '{n}ページ選択', '已选择 {n} 页', '{n} seleccionadas'],
  pickPages: ['페이지 선택', 'Select pages', 'ページを選択', '选择页面', 'Selecciona páginas'],
  exportPages: ['{n}페이지 · {list}', '{n} pages · {list}', '{n}ページ · {list}', '{n} 页 · {list}', '{n} páginas · {list}'],
  exportFormat: ['형식', 'Format', '形式', '格式', 'Formato'],
  formatImage: ['이미지', 'Image', '画像', '图片', 'Imagen'],
  fileName: ['파일 이름', 'File name', 'ファイル名', '文件名', 'Nombre del archivo'],
  zipImages: ['ZIP 파일 하나로 묶기', 'Bundle into one ZIP file', '1つのZIPファイルにまとめる', '打包为一个 ZIP 文件', 'Agrupar en un archivo ZIP'],
  zipImagesSub: ['이미지 여러 장을 한 파일로 저장합니다', 'Saves all the images as a single file', '複数の画像を1つのファイルに保存します', '将多张图片保存为一个文件', 'Guarda todas las imágenes en un solo archivo'],
  imagesFolderHint: ['다운로드/{folder} 폴더에 저장돼요', 'Saved in Downloads/{folder}', 'ダウンロード/{folder} に保存されます', '保存到“下载/{folder}”', 'Se guardan en Descargas/{folder}'],
  exportGo: ['내보내기', 'Export', '書き出す', '导出', 'Exportar'],
  exportingPdf: ['PDF 만드는 중…', 'Making the PDF…', 'PDF を作成中…', '正在生成 PDF…', 'Creando el PDF…'],
  exportingImages: ['이미지 만드는 중… {i}/{n}', 'Making images… {i}/{n}', '画像を作成中… {i}/{n}', '正在生成图片… {i}/{n}', 'Creando imágenes… {i}/{n}'],
  exportingSave: ['저장하는 중…', 'Saving…', '保存中…', '正在保存…', 'Guardando…'],
  imagesSaved: ['이미지 {n}장을 저장했습니다: {where}', 'Saved {n} images: {where}', '{n}枚の画像を保存しました: {where}', '已保存 {n} 张图片：{where}', '{n} imágenes guardadas: {where}'],
  downloadsFolder: ['다운로드/{folder}', 'Downloads/{folder}', 'ダウンロード/{folder}', '下载/{folder}', 'Descargas/{folder}'],
  exportFailed: ['내보내지 못했습니다: {e}', 'Export failed: {e}', '書き出せませんでした: {e}', '导出失败：{e}', 'No se pudo exportar: {e}'],
  savePdf: ['PDF로 저장', 'Save as PDF', 'PDF として保存', '另存为 PDF', 'Guardar como PDF'],
  info: ['정보', 'Info', '情報', '信息', 'Información'],
  savedToDownloads: ['다운로드 폴더에 저장했습니다: {name}', 'Saved to Downloads: {name}', 'ダウンロードに保存しました: {name}', '已保存到“下载”：{name}', 'Guardado en Descargas: {name}'],
  saveFailed: ['저장하지 못했습니다', "Couldn't save", '保存できませんでした', '无法保存', 'No se pudo guardar'],

  // ---- web sign-in results / drive errors
  authDenied: ['권한 요청이 거부되었습니다', 'Permission was denied', '権限のリクエストが拒否されました', '权限请求被拒绝', 'Se denegó el permiso'],
  authScopeDenied: ['Google 드라이브 읽기 권한을 허용해야 노트를 가져올 수 있습니다', 'Allow read access to Google Drive to load your notes', 'ノートを読み込むには Google ドライブの読み取り権限を許可してください', '需要允许读取 Google 云端硬盘才能加载笔记', 'Permite el acceso de lectura a Google Drive para cargar tus notas'],
  authStateMismatch: ['로그인 응답이 올바르지 않습니다. 다시 시도해 주세요', 'Unexpected sign-in response. Please try again', 'ログインの応答が正しくありません。もう一度お試しください', '登录响应异常，请重试', 'Respuesta de inicio de sesión inesperada. Inténtalo de nuevo'],
  authFailedWeb: ['연결 실패: {e}', 'Connection failed: {e}', '接続に失敗しました: {e}', '连接失败：{e}', 'Error de conexión: {e}'],
  errNoClientId: ['클라이언트 ID가 설정되지 않았습니다.', 'No client ID is set.', 'クライアント ID が設定されていません。', '未设置客户端 ID。', 'No hay un ID de cliente configurado.'],
  errDrive: ['Google 드라이브 오류: {msg}', 'Google Drive error: {msg}', 'Google ドライブのエラー: {msg}', 'Google 云端硬盘错误：{msg}', 'Error de Google Drive: {msg}'],
  clientIdInvalid: ['클라이언트 ID는 …apps.googleusercontent.com 으로 끝나야 합니다', 'The client ID must end with …apps.googleusercontent.com', 'クライアント ID は …apps.googleusercontent.com で終わる必要があります', '客户端 ID 必须以 …apps.googleusercontent.com 结尾', 'El ID de cliente debe terminar en …apps.googleusercontent.com'],

  // ---- setup guides (developer-facing: Korean and English)
  setupTitle: ['연결 설정', 'Connection setup', '接続の設定', '连接设置', 'Configurar conexión'],
  guideLead: ['처음 한 번만 설정하면, 이후에는 태블릿에서 필기한 내용이 자동으로 이 휴대폰에 나타납니다.', 'Set this up once; after that, what you write on your tablet shows up on this phone automatically.', '一度設定すれば、その後はタブレットで書いた内容が自動でこのスマホに表示されます。', '只需设置一次，之后在平板上写的内容会自动出现在这部手机上。', 'Configúralo una vez; después, lo que escribas en la tableta aparecerá automáticamente en este teléfono.'],
  guideBackupTitle: ['노트 앱에서 PDF 자동 백업 켜기', 'Turn on PDF auto-backup in your note app', 'ノートアプリで PDF 自動バックアップをオンにする', '在笔记应用中开启 PDF 自动备份', 'Activa la copia automática en PDF en tu app de notas'],
  guideBackupSteps: ['<li>태블릿의 노트 앱 설정에서 <b>자동 백업</b>을 켭니다</li><li>백업 위치는 <b>Google 드라이브</b>, 파일 형식은 <b>PDF</b>로 선택합니다</li>', "<li>In your tablet note app's settings, turn on <b>auto-backup</b></li><li>Choose <b>Google Drive</b> as the location and <b>PDF</b> as the format</li>", '<li>タブレットのノートアプリの設定で<b>自動バックアップ</b>をオンにします</li><li>保存先は<b>Google ドライブ</b>、形式は<b>PDF</b>を選びます</li>', '<li>在平板笔记应用的设置中开启<b>自动备份</b></li><li>备份位置选择<b>Google 云端硬盘</b>，格式选择<b>PDF</b></li>', '<li>En los ajustes de la app de notas de tu tableta, activa la <b>copia de seguridad automática</b></li><li>Elige <b>Google Drive</b> como ubicación y <b>PDF</b> como formato</li>'],
  guideBackupNote: ['예: GoodNotes는 <b>설정 → 클라우드 및 백업 → 자동 백업</b>에 있습니다. 노트를 수정하면 앱이 드라이브에 PDF를 다시 올리고, 이 뷰어가 그 PDF를 읽어 옵니다.', 'Example: in GoodNotes it is under <b>Settings → Cloud & Backup → Auto-Backup</b>. When you edit a note, the app re-uploads the PDF to Drive and this viewer picks it up.', '例: GoodNotes では<b>設定 → クラウドとバックアップ → 自動バックアップ</b>にあります。ノートを編集するとアプリがドライブに PDF を再アップロードし、このビューアがそれを読み込みます。', '例如：GoodNotes 位于<b>设置 → 云和备份 → 自动备份</b>。修改笔记后，应用会将 PDF 重新上传到云端硬盘，本查看器会读取它。', 'Ejemplo: en GoodNotes está en <b>Ajustes → Nube y copia de seguridad → Copia automática</b>. Al editar una nota, la app vuelve a subir el PDF a Drive y este visor lo recoge.'],
  guideCloudTitle: ['Google Cloud에 이 앱 등록하기 (무료)', 'Register this app in Google Cloud (free)'],
  guideCloudTitleWeb: ['Google OAuth 클라이언트 ID 만들기 (무료)', 'Create a Google OAuth client ID (free)'],
  guideStepProject: ['<a href="https://console.cloud.google.com/projectcreate" target="_blank" rel="noopener">Google Cloud 콘솔</a>에서 새 프로젝트 만들기', 'Create a new project in the <a href="https://console.cloud.google.com/projectcreate" target="_blank" rel="noopener">Google Cloud console</a>'],
  guideStepApi: ['<a href="https://console.cloud.google.com/apis/library/drive.googleapis.com" target="_blank" rel="noopener">Google Drive API</a> → <b>사용</b>', '<a href="https://console.cloud.google.com/apis/library/drive.googleapis.com" target="_blank" rel="noopener">Google Drive API</a> → <b>Enable</b>'],
  guideStepConsent: ['<a href="https://console.cloud.google.com/auth/branding" target="_blank" rel="noopener">OAuth 동의 화면</a> 구성 → 대상 <b>외부</b>', 'Configure the <a href="https://console.cloud.google.com/auth/branding" target="_blank" rel="noopener">OAuth consent screen</a> → audience <b>External</b>'],
  guideStepTesters: ['<a href="https://console.cloud.google.com/auth/audience" target="_blank" rel="noopener">대상(Audience)</a> → <b>테스트 사용자 → + Add users</b> → 휴대폰에서 쓰는 Gmail 주소 추가 → 저장 <b>(빠뜨리면 “Access blocked” 오류)</b>', '<a href="https://console.cloud.google.com/auth/audience" target="_blank" rel="noopener">Audience</a> → <b>Test users → + Add users</b> → add the Gmail address you use on your phone → Save <b>(otherwise you get “Access blocked”)</b>'],
  guideStepClientAndroid: ['<a href="https://console.cloud.google.com/auth/clients" target="_blank" rel="noopener">클라이언트</a> → <b>클라이언트 만들기</b> → 유형 <b>Android</b>', '<a href="https://console.cloud.google.com/auth/clients" target="_blank" rel="noopener">Clients</a> → <b>Create client</b> → type <b>Android</b>'],
  guideStepClientWeb: ['<a href="https://console.cloud.google.com/auth/clients" target="_blank" rel="noopener">클라이언트</a> → <b>클라이언트 만들기</b> → 유형 <b>웹 애플리케이션</b>', '<a href="https://console.cloud.google.com/auth/clients" target="_blank" rel="noopener">Clients</a> → <b>Create client</b> → type <b>Web application</b>'],
  guideStepCreateDone: ['<b>만들기</b>를 누르면 끝 (클라이언트 ID를 복사할 필요 없음)', "Tap <b>Create</b> and you're done (no need to copy the client ID)"],
  guideStepOrigin: ['승인된 JavaScript 원본', 'Authorized JavaScript origin'],
  guideStepRedirect: ['승인된 리디렉션 URI', 'Authorized redirect URI'],
  guideStepPasteId: ['만들어진 <b>클라이언트 ID</b>를 아래에 붙여넣기', 'Paste the new <b>client ID</b> below'],
  guideCloudNote: ['코드를 누르면 복사됩니다. 콘솔은 PC에서 여는 것이 편합니다. 앱은 ‘테스트’ 상태 그대로 두세요. 7일쯤 지나 연결이 풀리면 앱에서 <b>연결</b>만 다시 누르면 됩니다.', "Tap a code to copy it. The console is easier on a computer. Leave the app in “Testing”; if the connection drops after about 7 days, just tap <b>Connect</b> again."],
  guideCloudNoteWeb: ['앱은 ‘테스트’ 상태 그대로 두세요. 7일쯤 지나 로그인이 풀리면 <b>연결</b>만 다시 누르면 됩니다.', 'Leave the app in “Testing”; if you get signed out after about 7 days, just tap <b>Connect</b> again.'],
  guideConnectTitle: ['연결', 'Connect', '接続', '连接', 'Conectar'],
  guideConnectBtn: ['Google 드라이브 연결', 'Connect Google Drive', 'Google ドライブに接続', '连接 Google 云端硬盘', 'Conectar Google Drive'],
  guideSaveConnectBtn: ['저장하고 Google 드라이브 연결', 'Save and connect Google Drive', '保存して Google ドライブに接続', '保存并连接 Google 云端硬盘', 'Guardar y conectar Google Drive'],
  guideAutoPick: ['노트 백업 폴더를 찾아 자동으로 선택합니다. 여러 개면 직접 고를 수 있어요.', "Your notes backup folder is found and selected automatically; if there are several, you can choose.", 'ノートのバックアップフォルダを見つけて自動で選びます。複数ある場合は自分で選べます。', '会自动找到并选择笔记备份文件夹；如有多个，可以自己选择。', 'La carpeta de copias de tus notas se encuentra y se elige automáticamente; si hay varias, puedes elegir.'],
  guideHomeTitle: ['홈 화면에 추가', 'Add to home screen', 'ホーム画面に追加', '添加到主屏幕', 'Añadir a la pantalla de inicio'],
  guideHome: ['Chrome 메뉴(⋮) → <b>홈 화면에 추가</b> (또는 <b>앱 설치</b>)를 누르면 앱처럼 전체 화면으로 열립니다.', 'Chrome menu (⋮) → <b>Add to Home screen</b> (or <b>Install app</b>) opens it full-screen like an app.', 'Chrome のメニュー(⋮) → <b>ホーム画面に追加</b>（または<b>アプリをインストール</b>）でアプリのように全画面で開けます。', 'Chrome 菜单(⋮) → <b>添加到主屏幕</b>（或<b>安装应用</b>），即可像应用一样全屏打开。', 'Menú de Chrome (⋮) → <b>Añadir a pantalla de inicio</b> (o <b>Instalar app</b>) para abrirlo a pantalla completa como una app.'],
  guideDemo: ['지금은 샘플 노트로 둘러보기', 'Look around with sample notes for now', 'まずはサンプルノートで試す', '先用示例笔记看看', 'Explorar ahora con notas de ejemplo'],
};

let lang = 'en';

/** The language in effect: the user's choice, else the first supported device language, else English. */
export function resolveLang() {
  const chosen = settings.lang;
  if (chosen && chosen !== 'auto' && ORDER.includes(chosen)) return chosen;
  for (const l of navigator.languages || [navigator.language]) {
    const base = String(l || '').toLowerCase().split('-')[0];
    if (ORDER.includes(base)) return base;
  }
  return 'en';
}

export function applyLang() {
  lang = resolveLang();
  document.documentElement.lang = lang === 'zh' ? 'zh-CN' : lang;
  return lang;
}

export function currentLang() { return lang; }
export function locale() { return LOCALES[lang]; }

export function t(key, vars) {
  let row = M[key];
  const idx = ORDER.indexOf(lang);
  if (vars && Number(vars.n) === 1) {
    const one = M[key + '_one'];
    if (one && one[idx] != null) row = one;
  }
  let s = row ? (row[idx] ?? row[1] ?? row[0]) : key;
  if (vars) s = s.replace(/\{(\w+)\}/g, (_, k) => (vars[k] ?? ''));
  return s;
}

applyLang();
