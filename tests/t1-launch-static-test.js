const assert = require('assert');
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

const launch = read('t1-launch.html');
const index = read('index.html');
const shop = read('shop.html');
const manifest = JSON.parse(read('manifest.json'));

for (const asset of [
  'assets/t1/homeground-2026.png',
  'assets/t1/dual-dynasty-2026.png'
]) {
  assert(fs.existsSync(path.join(root, asset)), `missing launch asset: ${asset}`);
  assert(launch.includes(asset), `launch page does not reference: ${asset}`);
}

assert(index.includes('href="t1-launch.html"'), 'homepage launch entry missing');
assert(shop.includes('href="t1-launch.html"'), 'shop launch entry missing');
assert(launch.includes('发布预告'), 'announcement status missing');
assert(launch.includes('暂未开放购买'), 'purchase-disabled disclosure missing');
assert(launch.includes('尚未开放预约、购买或付款'), 'transaction-disabled disclosure missing');
assert(launch.includes('不是每盒必出'), 'autograph odds disclosure missing');
assert(!/(仅剩|全网最低|绝对升值|每盒必出签名)/.test(launch), 'prohibited scarcity/value claim found');
assert(!/[¥￥]\s*999/.test(launch + shop), 'preview must not publish a sale price');
assert.strictEqual(manifest.start_url, '/', 'PWA start_url must target Vercel root');
assert.strictEqual(manifest.scope, '/', 'PWA scope must target Vercel root');

console.log('T1_LAUNCH_STATIC_TEST PASS');
