const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { mkdtempSync, readFileSync, readdirSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

test('published DMsgBox routes only serve maintenance content', (t) => {
  const temp = mkdtempSync(join(tmpdir(), 'dmb-maintenance-build-'));
  t.after(() => rmSync(temp, { recursive: true, force: true }));
  const output = join(temp, 'site');
  const result = spawnSync('python3', ['scripts/build-pages.py', output], {
    cwd: join(__dirname, '..'),
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, result.stderr);
  const pages = readdirSync(join(output, 'DMB'))
    .filter((file) => file.endsWith('.html') && file !== 'privacy-policy.html');
  assert.equal(pages.length, 11);
  for (const page of pages) {
    const html = readFileSync(join(output, 'DMB', page), 'utf8');
    assert.match(html, /DMsgBox is temporarily offline/, page);
    assert.doesNotMatch(html, /<script\b|<form\b/i, page);
  }
  const home = readFileSync(join(output, 'index.html'), 'utf8');
  assert.doesNotMatch(home, /DMsgBox is temporarily offline/);
});
