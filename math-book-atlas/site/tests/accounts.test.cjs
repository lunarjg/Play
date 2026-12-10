// Two independent browser sessions against the real local API and an in-memory database.
// NODE_PATH=$(npm root -g) node math-book-atlas/site/tests/accounts.test.cjs
'use strict';
const assert = require('node:assert/strict');
const { once } = require('node:events');
const { chromium } = require('playwright');

async function main() {
  const { createAtlasServer } = await import('../../server/index.mjs');
  const port = Number(process.env.ATLAS_ACCOUNT_TEST_PORT || 36338);
  const origin = 'http://127.0.0.1:' + port;
  const registrationMode = process.env.ATLAS_REGISTRATION || 'invite';
  const server = createAtlasServer({ database: ':memory:', origin, registrationMode });
  server.listen(port, '127.0.0.1');
  await once(server, 'listening');
  let browser;
  try {
    browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH });
    const alice = await browser.newPage({ viewport: { width: 1440, height: 900 } });
    const bob = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
    const requests = [];
    alice.on('request', req => { if (req.url().includes('/api/')) requests.push(req) });
    const btn = (page, name) => page.getByRole('button', { name, exact: true });
    const online = page => page.locator('section[aria-label="온라인 친구"]');
    const expectText = (page, text) => online(page).getByText(text, { exact: true }).first().waitFor();
    async function open(page) {
      await page.goto(origin);
      await page.locator('body[data-ready]').waitFor();
      await page.click('#btnFriends');
    }
    await Promise.all([open(alice), open(bob)]);
    assert.equal(requests.length, 0, 'opening offline friend cards makes no account requests');
    await btn(alice, '계정으로 친구 연결').click();
    if (registrationMode === 'invite') {
      await expectText(alice,'새 계정은 운영자에게 받은 초대 링크에서 만들 수 있어요.');
      assert.equal(await btn(alice, '가입하기').count(),0);
    }
    const password = 'synthetic-Account-149';
    async function signup(page, user) {
      if (registrationMode === 'public') {
        if (page === bob) await btn(page, '계정으로 친구 연결').click();
        await btn(page, '새 계정 만들기').click();
      } else {
        await page.goto(server.issueInvite());
        if (user === 'test_bob') await page.reload();
      }
      await page.getByLabel('계정 아이디').fill(user);
      await page.getByLabel('비밀번호').fill(password);
      await btn(page, '가입하기').click();
      await expectText(page, '가입했어요.');
      assert.equal(new URL(page.url()).hash, '');
    }
    await Promise.all([signup(alice, 'test_alice'), signup(bob, 'test_bob')]);
    const send = async () => {
      await alice.getByLabel('친구의 계정 아이디').fill('test_bob');
      await btn(alice, '친구 요청 보내기').click();
      await expectText(alice, '보낸 요청 (1)');
    };
    const refresh = page => btn(page, '새로고침').click();
    await send();
    await btn(alice, '요청 취소').click();
    await expectText(alice, '보낸 요청 (0)');
    await send();
    await refresh(bob);
    await btn(bob, '거절').click();
    await expectText(bob, '받은 요청 (0)');
    await refresh(alice);
    await expectText(alice, '보낸 요청 (0)');
    await send();
    await refresh(bob);
    await btn(bob, '수락').click();
    await expectText(bob, '온라인 친구 목록 (1)');
    await expectText(bob, '공유한 학습 요약이 없어요.');
    assert.equal(requests.filter(r => r.url().endsWith('/api/profile')).length, 0);
    await refresh(alice);
    await btn(alice, '이 요약 공유하기').click();
    await expectText(alice, '친구에게 학습 요약을 공유했어요.');
    const shared = requests.find(r => r.method() === 'PUT' && r.url().endsWith('/api/profile')).postDataJSON();
    assert.deepEqual(Object.keys(shared).sort(), ['level', 'nick', 'title', 'totalXP']);
    await refresh(bob);
    await bob.locator('.online-person small', { hasText: '0 XP' }).waitFor();
    await btn(alice, '공유 중단').click();
    await expectText(alice, '공유를 중단했어요.');
    await refresh(bob);
    await expectText(bob, '공유한 학습 요약이 없어요.');
    await btn(alice, '로그아웃').click();
    await expectText(alice, '로그아웃했어요.');
    await alice.getByLabel('계정 아이디').fill('test_alice');
    await alice.getByLabel('비밀번호').fill(password);
    await btn(alice, '로그인').click();
    await expectText(alice, '온라인 친구 목록 (1)');
    await open(alice);
    await btn(alice, '계정으로 친구 연결').click();
    await expectText(alice, '온라인 친구 목록 (1)');
    const saved = await alice.evaluate(() => JSON.stringify(localStorage));
    assert.ok(!saved.includes(password) && !saved.includes('test_alice') && !saved.includes('test_bob'));
    await btn(bob, '친구 삭제').click();
    await bob.locator('[role=dialog]').getByRole('button', { name: '삭제', exact: true }).click();
    await expectText(bob, '온라인 친구 목록 (0)');
    await refresh(alice);
    await expectText(alice, '온라인 친구 목록 (0)');
    await alice.route('**/api/session', route => route.abort());
    await refresh(alice);
    await expectText(alice, '계정 서버가 응답하지 않아요. 연결을 확인하고 다시 시도해 주세요.');
    assert.ok(await alice.locator('#friendCode').isVisible());
    console.log('PASS real signup/login, session reload, pending/rejected/accepted/removed friendships, explicit profile sharing and network failure in two Chromium sessions.');
  } finally {
    if (browser) await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
}
main().catch(error => { console.error(error); process.exitCode = 1 });
