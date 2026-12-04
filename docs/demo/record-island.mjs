// Records docs/demo/island.html into the README's island GIFs.
//
//   cd docs/demo && npm i --no-save playwright-core     # uses the installed Google Chrome
//   brew install gifski
//   node record-island.mjs [scene …] [--at=1.5,7.8]      # --at: still frames to docs/demo/stills/
//
// The page runs on a virtual clock, so every frame is exact however slow the
// screenshots are.

import { chromium } from 'playwright-core';
import { execFileSync } from 'node:child_process';
import { mkdirSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const outDir = join(here, '..', 'media');
const FPS = 25;
const args = process.argv.slice(2);
const atArg = args.find(a => a.startsWith('--at='));
const list = args.filter(a => !a.startsWith('--'));
const scenes = list.length ? list : ['hero', 'agents', 'states', 'aside'];

const browser = await chromium.launch({ channel: 'chrome' });
for (const scene of scenes) {
  const page = await browser.newPage({ deviceScaleFactor: 2, viewport: { width: 1000, height: 400 } });
  await page.goto(`file://${join(here, 'island.html')}?scene=${scene}&record=1`);
  await page.waitForFunction(() => window.demo && window.demo.ready);
  const view = await page.evaluate(() => window.demo.view());
  await page.setViewportSize({ width: view.w, height: view.h });
  await page.waitForTimeout(300);
  const clip = { x: 0, y: 0, width: view.w, height: view.h };
  await page.screenshot({ clip });                    // the first capture after a resize can be stale

  const advance = async t => page.evaluate(t => {
    window.demo.reset();
    const d = 1 / 100; let n = Math.round(t / d);
    while (n-- > 0) window.demo.step(d);
  }, t);

  if (atArg) {
    for (const t of atArg.slice(5).split(',').map(Number)) {
      await advance(t);
      const f = join(here, 'stills', `${scene}@${t}.png`);
      mkdirSync(dirname(f), { recursive: true });
      await page.screenshot({ path: f, clip });
      console.log(f);
    }
    await page.close();
    continue;
  }

  const duration = await page.evaluate(() => window.demo.duration());
  const frames = join(tmpdir(), `notchling-${scene}`);
  rmSync(frames, { recursive: true, force: true });
  mkdirSync(frames, { recursive: true });
  await advance(0);
  const n = Math.round(duration * FPS);
  for (let i = 0; i < n; i++) {
    await page.evaluate(dt => { for (let k = 0; k < 4; k++) window.demo.step(dt / 4); }, 1 / FPS);
    await page.screenshot({ path: join(frames, `f${String(i).padStart(4, '0')}.png`), clip });
  }
  const gif = join(outDir, `island-${scene}.gif`);
  execFileSync('gifski', ['--fps', String(FPS), '--width', String(view.w), '--quality', '82', '-o', gif,
    ...Array.from({ length: n }, (_, i) => join(frames, `f${String(i).padStart(4, '0')}.png`))], { stdio: 'ignore' });
  console.log(`✓ ${gif} ${(statSync(gif).size / 1024 / 1024).toFixed(1)} MB, ${n} frames`);
  rmSync(frames, { recursive: true, force: true });
  await page.close();
}
await browser.close();
