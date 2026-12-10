// Account sessions live in the server's HttpOnly cookie. The offline progress and friend
// cards have their own storage. This panel only sends a learning summary on an explicit share.
'use strict';
MA.accounts = (() => {
  const inviteToken = () => /^#invite=([0-9a-f]{64})$/.exec(location.hash)?.[1];
  async function api(path, method = 'GET', data) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 15000);
    try {
      const res = await fetch('/api/' + path, {
        method, mode: 'same-origin', credentials: 'same-origin', cache: 'no-store', redirect: 'error',
        headers: data === undefined ? { Accept: 'application/json' } : { Accept: 'application/json', 'Content-Type': 'application/json' },
        body: data === undefined ? undefined : JSON.stringify(data),
        signal: controller.signal,
      });
      if (!res.headers.get('Content-Type')?.includes('application/json')) {
        throw Error('계정 서버에 연결할 수 없어요. 인터넷 연결과 사이트 주소를 확인해 주세요.');
      }
      const result = await res.json();
      if (!res.ok) {
        const error = Error(result.error || '요청을 처리하지 못했어요. 다시 시도해 주세요.');
        error.status = res.status;
        throw error;
      }
      return result;
    } catch (err) {
      if (err.name === 'TypeError' || err.name === 'AbortError') throw Error('계정 서버가 응답하지 않아요. 연결을 확인하고 다시 시도해 주세요.');
      throw err;
    } finally {
      clearTimeout(timeout);
    }
  }

  function panel(A) {
    const { h, confirmBox } = MA.ui;
    const section = h('section', { 'aria-label': '온라인 친구' });
    const body = h('div', { class: 'online-body' });
    const status = h('p', { role: 'status', 'aria-live': 'polite', class: 'online-status' });
    section.append(h('h3', null, '온라인 친구'), body, status);
    if (!['https:', 'http:'].includes(location.protocol) || !window.isSecureContext) {
      body.append(h('p', null, '계정 친구는 HTTPS로 열린 Math Atlas에서 이용할 수 있어요. 이 기기에서는 아래의 친구 코드를 사용할 수 있어요.'));
      return section;
    }

    let session = null, lists = null;
    let publicSignup = false;
    const button = (label, onClick) => h('button', { type: 'button', class: 'px-btn', onclick: onClick }, label);
    const submit = label => h('button', { type: 'submit', class: 'px-btn primary' }, label);
    function usernameInput(label, props) {
      return h('label', { class: 'online-field' }, label, h('input', {
        name: 'username', type: 'text', required: true, minlength: '3', maxlength: '32',
        pattern: '[A-Za-z0-9_]{3,32}', title: '영문, 숫자, 밑줄 3~32자', autocapitalize: 'none', spellcheck: 'false', ...props,
      }));
    }

    let pending = false;
    async function run(action) {
      if (pending) return;
      pending = true;
      body.inert = true;
      section.setAttribute('aria-busy', 'true');
      status.textContent = '연결 중…';
      try {
        status.textContent = await action() || '';
      } catch (error) {
        if (error.status === 401 && session?.user) { session = null; lists = null; auth(false) }
        status.textContent = error.message;
      } finally {
        body.inert = false;
        section.removeAttribute('aria-busy');
        pending = false;
      }
    }

    async function connect() {
      session = await api('session');
      publicSignup = session.registrationMode === 'public';
      return showSession();
    }
    async function showSession() {
      if (!session.user) { auth(Boolean(inviteToken())); return }
      lists = null;
      account();
      lists = await api('friends');
      account();
    }
    function auth(signup) {
      const form = h('form', { class: 'online-form' },
        usernameInput('계정 아이디', { autocomplete: 'username' }),
        h('label', { class: 'online-field' }, '비밀번호', h('input', {
          type: 'password', name: 'password', required: true, minlength: '10', maxlength: '128',
          autocomplete: signup ? 'new-password' : 'current-password',
        })),
        signup ? h('small', null, '아이디는 영문·숫자·밑줄 3~32자, 비밀번호는 10~128자예요. 친구는 이 아이디로 요청을 보낼 수 있어요.') : null,
        h('div', { class: 'row' }, submit(signup ? '가입하기' : '로그인'),
          (publicSignup || inviteToken()) ? button(signup ? '로그인으로' : (publicSignup ? '새 계정 만들기' : '초대로 가입'), () => { status.textContent = ''; auth(!signup) })
            : h('small', null, '새 계정은 운영자에게 받은 초대 링크에서 만들 수 있어요.')));
      form.addEventListener('submit', e => {
        e.preventDefault();
        run(async () => {
          session = await api(signup ? 'signup' : 'login', 'POST', {
            username: form.elements.username.value.trim(), password: form.elements.password.value,
            ...(signup ? { invite: inviteToken() } : {}),
          });
          if (signup) history.replaceState(history.state, '', location.pathname + location.search);
          form.elements.password.value = '';
          await showSession();
          return signup ? '가입했어요.' : '로그인했어요.';
        });
      });
      body.replaceChildren(form);
    }

    function friendAction(label, path, method, username, confirmRemove = false) {
      return button(label, () => run(async () => {
        if (confirmRemove && !await confirmBox('친구 삭제', '@' + username + ' 님을 온라인 친구에서 삭제할까요?', '삭제')) return '';
        lists = await api(path, method, { username });
        account();
        return '@' + username + ' · ' + label + ' 완료';
      }));
    }

    function describe(profile) {
      if (!profile) return '공유한 학습 요약이 없어요.';
      return [profile.nick, profile.title, 'Lv ' + profile.level, profile.totalXP + ' XP'].filter(Boolean).join(' · ');
    }
    function account() {
      const id = session.user.username;
      const profile = MA.friends.profileOf(A.progress);
      const snapshot = { nick: profile.nick || '탐험가', title: A.map.game.titles.includes(A.progress.title) ? A.progress.title : '', level: A.map.level.level, totalXP: A.map.level.total };
      const search = h('form', { class: 'online-form' },
        usernameInput('친구의 계정 아이디', { autocomplete: 'off' }), submit('친구 요청 보내기'));
      search.addEventListener('submit', e => {
        e.preventDefault();
        run(async () => {
          lists = await api('friends/requests', 'POST', { username: search.elements.username.value.trim() });
          account();
          return '친구 요청을 보냈어요.';
        });
      });
      const nodes = [
        h('div', { class: 'row' }, h('strong', null, '@' + id),
          button('새로고침', () => run(connect)),
          button('로그아웃', () => run(async () => {
            await api('logout', 'POST', {}); session = null; lists = null; auth(false);
            return '로그아웃했어요.';
          }))),
        search,
      ];
      if (lists) {
        for (const [key, title] of [['incoming', '받은 요청'], ['outgoing', '보낸 요청'], ['friends', '온라인 친구 목록']]) {
          nodes.push(h('h4', null, title + ' (' + lists[key].length + ')'));
          for (const entry of lists[key]) {
            const user = entry.username;
            const row = h('div', { class: 'row online-person' }, h('span', null, '@' + user,
              key === 'friends' ? h('small', null, describe(entry.profile)) : null));
            if (key === 'incoming') row.append(friendAction('수락', 'friends/accept', 'POST', user), friendAction('거절', 'friends/reject', 'POST', user));
            if (key === 'outgoing') row.append(friendAction('요청 취소', 'friends/requests', 'DELETE', user));
            if (key === 'friends') row.append(friendAction('친구 삭제', 'friends', 'DELETE', user, true));
            nodes.push(row);
          }
        }
      }
      nodes.push(h('h4', null, '친구에게 공유할 학습 요약'),
        h('p', null, '이 기기의 책과 장별 진도는 기기에 저장돼요. 아래 요약만 수락한 친구와 공유할 수 있어요.'),
        h('p', null, describe(snapshot)),
        h('button', { type: 'button', class: 'px-btn', onclick: () => run(async () => {
          await api('profile', 'PUT', snapshot);
          session.profile = snapshot;
          account();
          return '친구에게 학습 요약을 공유했어요.';
        }) }, session.profile ? '현재 요약으로 갱신' : '이 요약 공유하기'));
      if (session.profile) {
        nodes.push(h('p', null, '마지막으로 공유한 요약 · ' + describe(session.profile)),
          button('공유 중단', () => run(async () => {
            await api('profile', 'DELETE', {}); session.profile = null; account();
            return '공유를 중단했어요.';
          })));
      }
      body.replaceChildren(...nodes);
    }

    body.append(button('계정으로 친구 연결', () => run(connect)));
    if (inviteToken()) run(connect);
    return section;
  }
  return { panel, inviteToken };
})();
