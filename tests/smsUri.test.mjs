import test from 'node:test';
import assert from 'node:assert/strict';
import { buildSmsUri, buildWhatsAppUri, buildDeviceUri, isMobileDevice } from '../src/lib/smsUri.ts';

function withUserAgent(userAgent, fn) {
  const previous = Object.getOwnPropertyDescriptor(globalThis, 'navigator');
  Object.defineProperty(globalThis, 'navigator', { value: { userAgent }, configurable: true });
  try { fn(); } finally {
    if (previous) Object.defineProperty(globalThis, 'navigator', previous);
    else delete globalThis.navigator;
  }
}

test('SMS URI encodes body delimiters, Unicode and line breaks as data', () => {
  const body = 'Hi & bye? #1 + 50%\n😀';
  const uri = buildSmsUri('+1 (202) 555-0142', body);
  assert.equal(uri, `sms:+12025550142?&body=${encodeURIComponent(body)}`);
  assert.equal(decodeURIComponent(uri.split('body=')[1]), body);
  assert.equal(buildDeviceUri('sms', '+12025550142', body), uri);
});

test('WhatsApp links encode text and choose platform-specific targets', () => {
  const body = 'A&B #😀';
  const text = encodeURIComponent(body);
  withUserAgent('iPhone', () => {
    assert.equal(isMobileDevice(), true);
    assert.equal(buildWhatsAppUri('+12025550142', body), `whatsapp://send?phone=12025550142&text=${text}`);
  });
  withUserAgent('Android', () => {
    assert.equal(isMobileDevice(), true);
    assert.equal(buildDeviceUri('whatsapp', '+12025550142', body), `intent://send?phone=12025550142&text=${text}#Intent;package=com.whatsapp;end;`);
  });
  withUserAgent('Desktop', () => {
    assert.equal(isMobileDevice(), false);
    assert.equal(buildWhatsAppUri('+12025550142', body), `https://web.whatsapp.com/send?phone=12025550142&text=${text}`);
  });
});
