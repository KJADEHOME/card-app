'use strict';

const fs = require('fs');
const source = fs.readFileSync('js/payment-client.js', 'utf8');

const checks = [
  ['no localhost fallback', !source.includes("'http://localhost:3001'")],
  ['runtime URL is explicit', source.includes('window.PAYMENT_SERVER_URL')],
  ['HTTPS is required', /\^https:\\\/\\\//.test(source)],
  ['missing config fails closed', source.includes('支付服务尚未配置')],
  ['authorization token remains required', source.includes("'Authorization': 'Bearer ' + token")],
];

for (const [name, passed] of checks) {
  if (!passed) throw new Error(`FAIL: ${name}`);
  console.log(`PASS: ${name}`);
}

console.log(`PAYMENT_CLIENT_FAIL_CLOSED ${checks.length}/${checks.length} PASS`);
