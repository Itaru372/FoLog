// Matches WebAuthenticationChallenge in the iOS app. No persisted sessions.
export const encode = value => {
  const bytes = value instanceof Uint8Array ? value : new Uint8Array(value);
  return btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
};
export const decode = value => {
  if (!/^[A-Za-z0-9_-]+$/.test(value)) throw new Error('invalid_encoding');
  return Uint8Array.from(atob(value.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0));
};
export function readAttempt(url) {
  const params = url.searchParams;
  if (params.getAll('state').length !== 1 || params.getAll('key').length !== 1 || params.getAll('mode').length !== 1 ||
      params.getAll('lang').length > 1 ||
      [...params.keys()].some(key => !['state', 'key', 'mode', 'lang'].includes(key))) throw new Error('invalid_attempt');
  const state = params.get('state'), key = params.get('key'), mode = params.get('mode'), lang = params.get('lang');
  if (lang !== null && !['en', 'ja'].includes(lang)) throw new Error('invalid_attempt');
  if (!/^[A-Fa-f0-9-]{72}$/.test(state) || !['signin', 'reauth'].includes(mode)) throw new Error('invalid_attempt');
  const publicKey = decode(key);
  if (publicKey.length !== 65 || publicKey[0] !== 4) throw new Error('invalid_attempt');
  return { state, publicKey, mode, lang };
}
export async function encryptedCallback(attempt, session) {
  if (!session?.access_token || !session?.refresh_token || !session?.user?.id) throw new Error('invalid_session');
  const peer = await crypto.subtle.importKey('raw', attempt.publicKey, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  const local = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'ECDH', public: peer }, local.privateKey, 256);
  const secret = await crypto.subtle.importKey('raw', bits, 'HKDF', false, ['deriveKey']);
  const text = new TextEncoder(), salt = text.encode(attempt.state);
  const key = await crypto.subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt, info: text.encode('FoLog web auth v1') }, secret, { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const plaintext = text.encode(JSON.stringify({ access_token: session.access_token, refresh_token: session.refresh_token, expires_at: session.expires_at, expires_in: session.expires_in, user: { id: session.user.id } }));
  const encrypted = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce, additionalData: salt }, key, plaintext));
  const combined = new Uint8Array(nonce.length + encrypted.length); combined.set(nonce); combined.set(encrypted, nonce.length);
  const envelope = { key: encode(await crypto.subtle.exportKey('raw', local.publicKey)), box: encode(combined) };
  return `folog://auth/callback?state=${encodeURIComponent(attempt.state)}#${encode(text.encode(JSON.stringify(envelope)))}`;
}
export function credentialJSON(credential) {
  if (!credential) throw new Error('cancelled');
  const r = credential.response;
  const result = { id: credential.id, type: credential.type, rawId: encode(credential.rawId), clientExtensionResults: credential.getClientExtensionResults(), response: { clientDataJSON: encode(r.clientDataJSON) } };
  if (r.attestationObject) {
    result.response.attestationObject = encode(r.attestationObject);
    result.response.transports = r.getTransports?.() ?? [];
  } else {
    result.response.authenticatorData = encode(r.authenticatorData);
    result.response.signature = encode(r.signature);
    result.response.userHandle = r.userHandle ? encode(r.userHandle) : null;
  }
  if (credential.authenticatorAttachment) result.authenticatorAttachment = credential.authenticatorAttachment;
  return result;
}
export function credentialOptions(options, registration) {
  const publicKey = structuredClone(options);
  publicKey.challenge = decode(publicKey.challenge);
  if (registration) publicKey.user.id = decode(publicKey.user.id);
  for (const name of ['allowCredentials', 'excludeCredentials']) if (publicKey[name]) publicKey[name] = publicKey[name].map(item => ({ ...item, id: decode(item.id) }));
  // Account deletion and passkey login require explicit local verification.
  if (!registration) publicKey.userVerification = 'required';
  else publicKey.authenticatorSelection = { ...publicKey.authenticatorSelection, residentKey: 'required', userVerification: 'required' };
  return publicKey;
}
