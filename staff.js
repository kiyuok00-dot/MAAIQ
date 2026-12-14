// 人事サイト・運営サイト共通：ログイン・パスワード設定・ログアウト
// パスワードや相談内容は console.log に出さないこと。
(function () {
  'use strict';

  function escapeHtml(str) {
    return String(str ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  function showToast(msg) {
    const t = document.getElementById('toast');
    if (!t) return;
    t.textContent = msg;
    t.classList.add('show');
    setTimeout(() => t.classList.remove('show'), 3200);
  }

  function formatDate(value) {
    if (!value) return '';
    const d = new Date(value);
    if (Number.isNaN(d.getTime())) return '';
    return `${d.getFullYear()}/${String(d.getMonth() + 1).padStart(2, '0')}/${String(d.getDate()).padStart(2, '0')}`;
  }

  const STATUS_LABELS = { unused: '未使用', used: '使用済み', expired: '期限切れ', revoked: '停止' };
  function statusBadge(status) {
    const s = STATUS_LABELS[status] ? status : 'unused';
    return `<span class="status ${s}">${STATUS_LABELS[s]}</span>`;
  }

  // 招待メール・再設定メールのリンクから来たかどうか（ライブラリが URL を消す前に読む）
  const hashParams = new URLSearchParams(location.hash.replace(/^#/, ''));
  const linkType = hashParams.get('type'); // invite / recovery
  const linkError = hashParams.get('error_code') || hashParams.get('error');

  const cfg = window.MAAIQ_CONFIG || {};
  const configured = !!(cfg.SUPABASE_ANON_KEY && cfg.SUPABASE_ANON_KEY !== 'YOUR_SUPABASE_ANON_KEY' && window.supabase);
  const client = configured ? window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY) : null;

  const authView = () => document.getElementById('authView');
  const appView = () => document.getElementById('appView');

  function setMsg(text, isError) {
    const el = document.getElementById('authMsg');
    if (!el) return;
    el.textContent = text || '';
    el.className = 'msg' + (isError ? ' error' : '');
  }

  function renderLogin() {
    authView().innerHTML = `
      <div class="panel-box narrow">
        <h3>ログイン</h3>
        <p class="panel-note">MAAIQ からお送りした招待メールで設定したメールアドレスとパスワードを入れてください。</p>
        <form id="loginForm">
          <div class="form-group"><label for="loginEmail">メールアドレス</label>
            <input type="email" id="loginEmail" autocomplete="username" required /></div>
          <div class="form-group"><label for="loginPassword">パスワード</label>
            <input type="password" id="loginPassword" autocomplete="current-password" required /></div>
          <button class="btn-pill primary" type="submit">ログイン</button>
        </form>
        <p style="margin-top: 14px;"><button class="link-btn" type="button" id="forgotBtn">パスワードを忘れたとき</button></p>
        <p class="msg" id="authMsg"></p>
      </div>`;
    document.getElementById('loginForm').addEventListener('submit', async e => {
      e.preventDefault();
      setMsg('確認しています…');
      const { error } = await client.auth.signInWithPassword({
        email: document.getElementById('loginEmail').value.trim(),
        password: document.getElementById('loginPassword').value
      });
      if (error) setMsg('メールアドレスかパスワードがちがうようです。もう一度お試しください。', true);
      else start();
    });
    document.getElementById('forgotBtn').addEventListener('click', async () => {
      const email = document.getElementById('loginEmail').value.trim();
      if (!email) { setMsg('先にメールアドレスを入れてください。', true); return; }
      await client.auth.resetPasswordForEmail(email, { redirectTo: location.href.split('#')[0] });
      // 登録の有無がわからないよう、結果にかかわらず同じ案内を出す
      setMsg('登録されているアドレスなら、パスワードを設定し直すメールが届きます。');
    });
  }

  function renderSetPassword(onDone) {
    authView().innerHTML = `
      <div class="panel-box narrow">
        <h3>パスワードを決める</h3>
        <p class="panel-note">これからログインに使うパスワードを入れてください（10文字以上）。ほかのサービスと同じものは避けてください。</p>
        <form id="pwForm">
          <div class="form-group"><label for="newPassword">新しいパスワード</label>
            <input type="password" id="newPassword" autocomplete="new-password" minlength="10" required /></div>
          <div class="form-group"><label for="newPassword2">もう一度</label>
            <input type="password" id="newPassword2" autocomplete="new-password" minlength="10" required /></div>
          <button class="btn-pill primary" type="submit">決定する</button>
        </form>
        <p class="msg" id="authMsg"></p>
      </div>`;
    document.getElementById('pwForm').addEventListener('submit', async e => {
      e.preventDefault();
      const p1 = document.getElementById('newPassword').value;
      const p2 = document.getElementById('newPassword2').value;
      if (p1.length < 10) { setMsg('10文字以上にしてください。', true); return; }
      if (p1 !== p2) { setMsg('2つのパスワードが同じになっていません。', true); return; }
      const { error } = await client.auth.updateUser({ password: p1 });
      if (error) { setMsg('設定できませんでした。時間をおいてもう一度お試しください。', true); return; }
      showToast('パスワードを設定しました。');
      onDone();
    });
  }

  function renderNotice(html) {
    authView().innerHTML = `<div class="panel-box narrow">${html}</div>`;
  }

  let options = null;

  async function start() {
    const { data: { session } } = await client.auth.getSession();
    if (!session) {
      appView().hidden = true;
      authView().hidden = false;
      renderLogin();
      return;
    }
    const { data, error } = await client.rpc('maaiq_whoami');
    const me = !error && Array.isArray(data) ? data[0] : null;
    if (!me || me.role !== options.role) {
      appView().hidden = true;
      authView().hidden = false;
      renderNotice(`
        <h3>このページは使えません</h3>
        <p class="panel-note">${escapeHtml(options.wrongRoleText)}</p>
        <button class="btn-pill" type="button" id="wrongLogout">ログアウト</button>`);
      document.getElementById('wrongLogout').addEventListener('click', logout);
      return;
    }
    const whoEl = document.getElementById('whoName');
    if (whoEl) whoEl.textContent = options.role === 'hr' ? `${me.company_name || ''} 人事ご担当者さま` : 'MAAIQ 運営';
    document.getElementById('whoBox').hidden = false;
    authView().hidden = true;
    appView().hidden = false;
    options.onReady(me);
  }

  async function logout() {
    if (client) await client.auth.signOut();
    document.getElementById('whoBox').hidden = true;
    start();
  }

  // options: { role: 'hr' | 'admin', wrongRoleText, onReady(me) }
  async function init(opts) {
    options = opts;
    document.getElementById('logoutBtn').addEventListener('click', logout);
    if (!configured) {
      renderNotice(`
        <h3>準備中です</h3>
        <p class="panel-note">まだデータベースとつながっていません。MAAIQ 運営が設定を終えると使えるようになります。</p>`);
      return;
    }
    if (linkError) {
      history.replaceState(null, '', location.pathname + location.search);
      renderLogin();
      setMsg('メールのリンクの有効期限が切れているようです。「パスワードを忘れたとき」から、もう一度メールを受け取ってください。', true);
      return;
    }
    if (linkType === 'invite' || linkType === 'recovery') {
      // ライブラリが URL のログイン情報を読み取るのを待つ
      await client.auth.getSession();
      history.replaceState(null, '', location.pathname + location.search);
      renderSetPassword(start);
      return;
    }
    start();
  }

  window.MaaiqStaff = { init, client, escapeHtml, showToast, formatDate, statusBadge };
})();
