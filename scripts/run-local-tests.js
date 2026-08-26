'use strict';

const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const root = path.resolve(__dirname, '..');
const testRoots = ['test', 'tests'];
const remoteOnly = new Set([
  path.normalize('tests/e2e/test_cr0101_endpoint_boundaries.js'),
]);

function collectFiles(dir) {
  const absolute = path.join(root, dir);
  if (!fs.existsSync(absolute)) return [];
  return fs.readdirSync(absolute, { withFileTypes: true }).flatMap((entry) => {
    const relative = path.join(dir, entry.name);
    if (entry.isDirectory()) return collectFiles(relative);
    return /\.(?:js|mjs)$/.test(entry.name) ? [relative] : [];
  });
}

const files = testRoots
  .flatMap(collectFiles)
  .filter((file) => !remoteOnly.has(path.normalize(file)))
  .sort();

let failed = 0;
for (const file of files) {
  console.log(`\n=== ${file} ===`);
  const result = spawnSync(process.execPath, [file], {
    cwd: root,
    encoding: 'utf8',
    stdio: 'inherit',
  });
  if (result.status !== 0) failed += 1;
}

console.log(`\nLOCAL_TESTS ${files.length - failed}/${files.length} PASS`);
if (failed > 0) process.exit(1);
