'use strict';

const fs = require('fs');
const login = fs.readFileSync('login.html', 'utf8');

const checks = [
  ['Chinese default language', login.includes('<html lang="zh">')],
  ['persistent shared language key', login.includes("cardrealm_lang")],
  ['Chinese and English dictionaries', /zh:\s*\{/.test(login) && /en:\s*\{/.test(login)],
  ['language controls', login.includes('data-lang="zh"') && login.includes('data-lang="en"')],
  ['auth methods preserved', ['signInWithOtp', 'verifyOtp', 'signInWithPassword', 'signUp'].every((value) => login.includes(value))],
];

for (const [name, passed] of checks) {
  if (!passed) throw new Error(`FAIL: ${name}`);
  console.log(`PASS: ${name}`);
}

console.log(`LOGIN_I18N_CONTRACT ${checks.length}/${checks.length} PASS`);
