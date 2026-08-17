(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.AuthSecurity = api;
})(typeof window !== 'undefined' ? window : globalThis, function () {
  'use strict';

  const PHONE_PATTERN = /^1[3-9]\d{9}$/;
  const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  const ALLOWED_REDIRECT_FILES = new Set([
    'index.html', 'home.html', 'dashboard.html', 'profile.html',
    'collection.html', 'my-assets.html', 'my-listings.html',
    'my-orders.html', 'my-reservations.html', 'scan-history.html',
    'marketplace.html', 'market.html', 'publish.html', 'sell.html'
  ]);

  function normalizeChinaPhone(value) {
    const digits = String(value || '').replace(/\D/g, '');
    const local = digits.startsWith('86') && digits.length === 13 ? digits.slice(2) : digits;
    if (!PHONE_PATTERN.test(local)) throw new Error('Enter a valid mainland China mobile number.');
    return '+86' + local;
  }

  function normalizeEmail(value) {
    const email = String(value || '').trim().toLowerCase();
    if (!EMAIL_PATTERN.test(email) || email.length > 254) throw new Error('Enter a valid email address.');
    return email;
  }

  function validatePassword(password) {
    const value = String(password || '');
    const valid = value.length >= 12 && /[a-z]/.test(value) && /[A-Z]/.test(value) && /\d/.test(value) && /[^A-Za-z0-9]/.test(value);
    return { valid, message: valid ? '' : 'Use at least 12 characters with upper/lowercase letters, a number, and a symbol.' };
  }

  function safeRedirect(value, fallback = 'index.html') {
    if (!value) return fallback;
    try {
      const url = new URL(String(value), 'https://cardrealm.local/');
      if (url.origin !== 'https://cardrealm.local') return fallback;
      const file = url.pathname.replace(/^\//, '') || fallback;
      return ALLOWED_REDIRECT_FILES.has(file) ? file + url.search + url.hash : fallback;
    } catch (_) {
      return fallback;
    }
  }

  function createCooldown(seconds = 60) {
    let availableAt = 0;
    return {
      start(now = Date.now()) { availableAt = now + seconds * 1000; },
      remaining(now = Date.now()) { return Math.max(0, Math.ceil((availableAt - now) / 1000)); },
      ready(now = Date.now()) { return now >= availableAt; }
    };
  }

  function publicError(error) {
    const message = String(error && error.message || '');
    if (/rate|too many|security purposes/i.test(message)) return 'Too many attempts. Please wait and try again.';
    if (/invalid login credentials/i.test(message)) return 'Email or password is incorrect.';
    if (/expired|token/i.test(message)) return 'The verification code is invalid or expired.';
    return 'Authentication could not be completed. Please try again.';
  }

  return { normalizeChinaPhone, normalizeEmail, validatePassword, safeRedirect, createCooldown, publicError };
});
