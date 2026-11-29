import { readAttempt, encryptedCallback, credentialOptions, credentialJSON } from './protocol.js';
const BASE = 'https://ddqlwppzooxegasphucm.supabase.co';
const PUBLIC_KEY = 'sb_publishable_p9Z1hZcYmiJM0i21nRZNmg_fdBp0mPS';
const element = id => document.getElementById(id);
const stage = document.querySelector('main'), notice = element('error');
let attempt, session, busy = false;
const messages = {
  passkey_disabled: 'ログインの準備中です。少し待ってからもう一度試してください。',
  email_address_not_authorized: '現在、このメールアドレスへの送信を準備中です。',
  over_email_send_rate_limit: '少し時間をあけてからもう一度送ってください。',
  over_request_rate_limit: '少し待ってからもう一度試してください。',
  webauthn_credential_not_found: 'パスキーが見つかりませんでした。メールでアカウントを確認できます。',
  webauthn_challenge_expired: '確認の時間が切れました。もう一度試してください。',
  webauthn_credential_exists: 'このパスキーは登録済みです。メールで続けるか別の保存先を選んでください。'
};
function show(view, focus) {
  notice.hidden = true;
  document.querySelectorAll('.view').forEach(section => section.hidden = section.id !== view);
  stage.dataset.view = view;
  element(view).querySelector('.actions')?.prepend(notice);
  (focus ?? element(view).querySelector('h1')).focus({ preventScroll: true });
}
function showError(error) {
  notice.textContent = error.name === 'NotAllowedError' || error.message === 'cancelled'
    ? '認証をキャンセルしました。もう一度試せます。'
    : messages[error.name === 'InvalidStateError' ? 'webauthn_credential_exists' : error.code] ?? '認証できませんでした。接続を確認してもう一度試してください。';
  notice.hidden = false;
}
async function action(button, work) {
  if (busy) return;
  const label = button.textContent, view = stage.dataset.view, buttons = document.querySelectorAll('button');
  busy = true; notice.hidden = true; stage.dataset.busy = '';
  buttons.forEach(button => button.disabled = true);
  button.dataset.loading = ''; button.textContent = element('status').textContent = button.dataset.busy ?? label;
  try { await work(); } catch (error) { showError(error); }
  finally {
    busy = false; delete stage.dataset.busy; delete button.dataset.loading;
    button.textContent = label; element('status').textContent = '';
    buttons.forEach(button => button.disabled = false);
    if (stage.dataset.view === view) button.focus({ preventScroll: true });
  }
}
async function api(path, body, accessToken) {
  const response = await fetch(`${BASE}/auth/v1${path}`, {
    method: 'POST', headers: { apikey: PUBLIC_KEY, 'Content-Type': 'application/json', ...(accessToken ? { Authorization: `Bearer ${accessToken}` } : {}) },
    body: JSON.stringify(body), cache: 'no-store', credentials: 'omit', referrerPolicy: 'no-referrer'
  });
  const value = await response.json();
  if (!response.ok) throw Object.assign(new Error('auth_failed'), { code: value.code ?? value.error_code });
  return value;
}
async function complete() {
  const callback = await encryptedCallback(attempt, session);
  element('return').href = callback;
  if (attempt.mode === 'reauth') { element('success').textContent = '本人確認できました'; element('success-note').hidden = false; }
  show('complete');
  session = null;
}
const sendEmail = button => action(button, async () => {
  if (!attempt) throw new Error('invalid_attempt');
  const redirect = new URL(location.href); redirect.hash = '';
  const email = element('email').value.trim();
  await api(`/otp?redirect_to=${encodeURIComponent(redirect.href)}`, { email, create_user: attempt.mode !== 'reauth' });
  element('sent-to').textContent = email;
  show('sent');
});
try {
  const url = new URL(location.href);
  attempt = readAttempt(url);
  // Email links land here with a Supabase session in the fragment. Remove it
  // immediately, before any interaction, storage, logging or network request.
  const fragment = new URLSearchParams(url.hash.slice(1));
  history.replaceState(null, '', `${url.pathname}${url.search}`);
  if (!window.isSecureContext || !window.PublicKeyCredential) throw new Error('unsupported');
  if (attempt.mode === 'reauth') {
    element('title').textContent = 'アカウントの本人確認';
    element('description').textContent = '削除するアカウントでログインしてください。';
    element('passkey').textContent = 'パスキーで本人確認';
    element('passkey').dataset.busy = '確認中…';
    element('to-mail').textContent = 'メールで本人確認する';
    element('mail-hint').hidden = true;
    element('mail-title').textContent = 'メールで本人確認';
    element('mail-description').textContent = '登録したメールアドレスに確認リンクを送ります。';
  }
  if (fragment.has('access_token')) {
    const access = fragment.get('access_token'), refresh = fragment.get('refresh_token');
    if (!refresh || fragment.get('token_type') !== 'bearer') throw new Error('invalid_session');
    element('signin').hidden = true;
    stage.dataset.view = 'verifying';
    stage.dataset.busy = '';
    element('status').textContent = 'メールを確認中…';
    const response = await fetch(`${BASE}/auth/v1/user`, { headers: { apikey: PUBLIC_KEY, Authorization: `Bearer ${access}` }, cache: 'no-store', credentials: 'omit' });
    if (!response.ok) throw new Error('invalid_session');
    session = { access_token: access, refresh_token: refresh, expires_in: Number(fragment.get('expires_in')) || 3600, expires_at: Number(fragment.get('expires_at')) || Math.floor(Date.now()/1000)+3600, user: await response.json() };
    if (attempt.mode === 'reauth') await complete();
    else show('enroll');
  } else if (fragment.has('error')) { throw new Error('email_expired'); }
} catch {
  history.replaceState(null, '', location.pathname);
  show('blocked');
} finally {
  delete stage.dataset.busy; element('status').textContent = '';
}
element('passkey').addEventListener('click', event => action(event.currentTarget, async () => {
  const start = await api('/passkeys/authentication/options', {});
  const credential = await navigator.credentials.get({ publicKey: credentialOptions(start.options, false) });
  session = await api('/passkeys/authentication/verify', { challenge_id: start.challenge_id, credential: credentialJSON(credential) });
  await complete();
}));
element('to-mail').addEventListener('click', () => show('mail', element('email')));
element('back').addEventListener('click', () => stage.dataset.view === 'sent' ? show('mail', element('email')) : show('signin', element('to-mail')));
element('email-form').addEventListener('submit', event => {
  event.preventDefault();
  sendEmail(element('send-email'));
});
element('resend').addEventListener('click', event => sendEmail(event.currentTarget));
element('register').addEventListener('click', event => action(event.currentTarget, async () => {
  const start = await api('/passkeys/registration/options', {}, session.access_token);
  const credential = await navigator.credentials.create({ publicKey: credentialOptions(start.options, true) });
  await api('/passkeys/registration/verify', { challenge_id: start.challenge_id, credential: credentialJSON(credential) }, session.access_token);
  await complete();
}));
element('email-continue').addEventListener('click', event => action(event.currentTarget, complete));
