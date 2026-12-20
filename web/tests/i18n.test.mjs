import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolveLanguage, translations } from '../auth/i18n.js';

const JA_RE = /[\u3040-\u30ff\u4e00-\u9fff\u3000-\u303f\uff01-\uff5e]/;
const LATIN_WORD_RE = /[A-Za-z]{2,}/g;
const ALLOWED_JA_LATIN = new Set(['FoLog']);

function flatten(obj, prefix = '') {
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    const key = prefix ? `${prefix}.${k}` : k;
    if (v && typeof v === 'object') Object.assign(out, flatten(v, key));
    else out[key] = v;
  }
  return out;
}

test('resolveLanguage prioritizes query param then browser languages and falls back to en', () => {
  assert.equal(resolveLanguage(new URL('https://example.com/?lang=ja'), ['en-US']), 'ja');
  assert.equal(resolveLanguage(new URL('https://example.com/?lang=en'), ['ja-JP']), 'en');
  assert.equal(resolveLanguage(new URL('https://example.com/?lang=fr'), ['ja-JP']), 'ja');
  assert.equal(resolveLanguage(new URL('https://example.com/'), ['ja-JP', 'en-US']), 'ja');
  assert.equal(resolveLanguage(new URL('https://example.com/'), ['en-GB', 'ja-JP']), 'en');
  assert.equal(resolveLanguage(new URL('https://example.com/'), ['fr-FR', 'ko-KR']), 'en');
  assert.equal(resolveLanguage(new URL('https://example.com/'), []), 'en');
});

test('en and ja dictionaries match keys and keep languages strictly separated', () => {
  const en = flatten(translations.en);
  const ja = flatten(translations.ja);
  assert.deepEqual(Object.keys(en).sort(), Object.keys(ja).sort());
  for (const [key, value] of Object.entries(en)) {
    assert.equal(typeof value, 'string');
    assert.ok(!JA_RE.test(value), `Japanese character leaked into en.${key}: ${value}`);
  }
  for (const [key, value] of Object.entries(ja)) {
    assert.equal(typeof value, 'string');
    const bad = (value.match(LATIN_WORD_RE) ?? []).filter(w => !ALLOWED_JA_LATIN.has(w));
    assert.deepEqual(bad, [], `Unexpected English word leaked into ja.${key}: ${value}`);
  }
});

test('index.html references only defined translation keys', () => {
  const html = readFileSync(new URL('../auth/index.html', import.meta.url), 'utf8');
  assert.match(html, /<html lang="en">/);
  const keys = [...html.matchAll(/data-i18n(?:-aria|-busy)?="([^"]+)"/g)].map(m => m[1]);
  assert.ok(keys.length > 0);
  for (const key of keys) assert.ok(key in translations.en && key in translations.ja, `Missing key: ${key}`);
});
