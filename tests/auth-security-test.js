const assert = require('assert');
const security = require('../js/auth-security');
const fs = require('fs');

assert.strictEqual(security.normalizeChinaPhone('13800138000'), '+8613800138000');
assert.throws(() => security.normalizeChinaPhone('12345678901'));
assert.strictEqual(security.normalizeEmail(' User@Example.COM '), 'user@example.com');
assert.throws(() => security.normalizeEmail('not-an-email'));
assert.strictEqual(security.validatePassword('weakpass').valid, false);
assert.strictEqual(security.validatePassword('Strong!Pass123').valid, true);
assert.strictEqual(security.safeRedirect('dashboard.html'), 'dashboard.html');
assert.strictEqual(security.safeRedirect('https://evil.example/steal'), 'index.html');
assert.strictEqual(security.safeRedirect('admin.html'), 'index.html');

const cooldown = security.createCooldown(60);
cooldown.start(1000);
assert.strictEqual(cooldown.ready(1000), false);
assert.strictEqual(cooldown.remaining(1000), 60);
assert.strictEqual(cooldown.ready(61000), true);

const login = fs.readFileSync('login.html', 'utf8');
assert(login.includes("signInWithOtp({ phone"), 'phone authentication must use OTP');
assert(login.includes("verifyOtp({ phone"), 'phone authentication must verify OTP');
assert(!login.includes("password: phone"), 'phone number must never be used as a password');
assert(!login.includes("@cardrealm.top"), 'synthetic phone email accounts must not be used');
assert(login.includes('AuthSecurity.safeRedirect'), 'post-login redirect must be validated');
assert(login.includes('data.session'), 'successful authentication must require a session');

const collection = fs.readFileSync('collection.html', 'utf8');
assert(collection.includes('db.auth.getSession()'), 'collection identity must come from the authenticated session');
assert(!/let uid = localStorage\.getItem/.test(collection), 'collection must not trust a locally stored uid');
assert(collection.includes('uid = session.user.id'), 'collection queries must bind to the session user');

console.log('Authentication security tests passed');
