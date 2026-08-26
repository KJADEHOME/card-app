const fs = require('fs');
const path = require('path');

const source = fs.readFileSync(path.join(__dirname, '..', 'sw.js'), 'utf8');

const assertions = [
  ['GET-only boundary', /e\.request\.method\s*!==\s*['"]GET['"]/.test(source)],
  ['same-origin boundary', /requestUrl\.origin\s*!==\s*self\.location\.origin/.test(source)],
  ['successful response boundary', /response\.ok/.test(source)],
  ['basic response boundary', /response\.type\s*===\s*['"]basic['"]/.test(source)],
  ['cache write is awaited', /e\.waitUntil\s*\(/.test(source)],
  ['third-party Supabase CDN is not precached', !source.includes('cdn.jsdelivr.net')],
];

for (const [name, passed] of assertions) {
  if (!passed) throw new Error(`FAIL: ${name}`);
  console.log(`PASS: ${name}`);
}

console.log(`SERVICE_WORKER_CACHE_BOUNDARY ${assertions.length}/${assertions.length} PASS`);
