import { readAttempt, encryptedCallback, credentialOptions, credentialJSON } from './protocol.js';
const BASE = 'https://ddqlwppzooxegasphucm.supabase.co';
const PUBLIC_KEY = 'sb_publishable_p9Z1hZcYmiJM0i21nRZNmg_fdBp0mPS';
const element = id => document.getElementById(id);
let attempt, session, busy = false;
const messages = {
  passkey_disabled: 'ログインの準備中です。少し待ってから、もう一度試してね。',
  email_address_not_authorized: '現在、このメールアドレスへの送信を準備中です。',
  over_email_send_rate_limit: 'メールの送信間隔をあけて、もう一度試してね。',
  over_request_rate_limit: '少し待ってから、もう一度試してね。',
  webauthn_credential_not_found: 'パスキーが見つかりませんでした。メールでアカウントを確認できます。',
  webauthn_challenge_expired: '確認の時間が切れました。もう一度試してね。',
  webauthn_credential_exists: 'このパスキーは登録済みです。メール認証で続けるか、別の保存先を選んでね。'
};
function showError(error) {
  element('error').textContent = error.name === 'NotAllowedError' || error.message === 'cancelled'
    ? '認証をキャンセルしました。もう一度試せます。'
    : messages[error.code] ?? '認証できませんでした。接続を確認して、もう一度試してね。';
  element('error').hidden = false;
}
async function action(work) {
  if (busy) return;
  busy = true; element('error').hidden = true; element('status').textContent = '';
  document.querySelectorAll('button').forEach(button => button.disabled = true);
  try { await work(); } catch (error) { showError(error); }
  finally { busy = false; document.querySelectorAll('button').forEach(button => button.disabled = false); }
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
  element('signin').hidden = true; element('enroll').hidden = true; element('complete').hidden = false;
  element('success').textContent = attempt.mode === 'reauth' ? '本人確認できました。FoLogに戻ると、アカウントを削除します。' : 'ログインできました。';
  session = null;
}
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
    element('email-details').querySelector('summary').textContent = 'メールで本人確認する';
  }
  if (fragment.has('access_token')) {
    const access = fragment.get('access_token'), refresh = fragment.get('refresh_token');
    if (!refresh || fragment.get('token_type') !== 'bearer') throw new Error('invalid_session');
    const response = await fetch(`${BASE}/auth/v1/user`, { headers: { apikey: PUBLIC_KEY, Authorization: `Bearer ${access}` }, cache: 'no-store', credentials: 'omit' });
    if (!response.ok) throw new Error('invalid_session');
    session = { access_token: access, refresh_token: refresh, expires_in: Number(fragment.get('expires_in')) || 3600, expires_at: Number(fragment.get('expires_at')) || Math.floor(Date.now()/1000)+3600, user: await response.json() };
    if (attempt.mode === 'reauth') await complete();
    else { element('signin').hidden = true; element('enroll').hidden = false; }
  } else if (fragment.has('error')) { throw new Error('email_expired'); }
} catch {
  history.replaceState(null, '', location.pathname);
  element('signin').hidden = true;
  element('error').hidden = false;
  element('error').textContent = 'FoLogからログインをやり直してください。メールのリンクは10分以内に開いてね。';
}
element('passkey').addEventListener('click', () => action(async () => {
  const start = await api('/passkeys/authentication/options', {});
  const credential = await navigator.credentials.get({ publicKey: credentialOptions(start.options, false) });
  session = await api('/passkeys/authentication/verify', { challenge_id: start.challenge_id, credential: credentialJSON(credential) });
  await complete();
}));
element('email-form').addEventListener('submit', event => {
  event.preventDefault();
  action(async () => {
    if (!attempt) throw new Error('invalid_attempt');
    const redirect = new URL(location.href); redirect.hash = '';
    const email = element('email').value.trim();
    await api(`/otp?redirect_to=${encodeURIComponent(redirect.href)}`, { email, create_user: attempt.mode !== 'reauth' });
    element('status').textContent = '確認メールを送信しました。メール内のリンクを開いて、ログインを続けてね。';
  });
});
element('register').addEventListener('click', () => action(async () => {
  const start = await api('/passkeys/registration/options', {}, session.access_token);
  const credential = await navigator.credentials.create({ publicKey: credentialOptions(start.options, true) });
  await api('/passkeys/registration/verify', { challenge_id: start.challenge_id, credential: credentialJSON(credential) }, session.access_token);
  await complete();
}));
element('email-continue').addEventListener('click', () => action(complete));
