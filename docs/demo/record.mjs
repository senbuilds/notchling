// Records the demo scenes frame by frame and encodes them with gifski.
//
//   swift docs/demo/export-symbols.swift          # once: SF Symbols → docs/demo/symbols/
//   npm i -g playwright-core && brew install gifski
//   node docs/demo/record.mjs [scene[:lang] …] [--frames-only] [--at=seconds]
//
// Uses the installed Google Chrome. The page runs on a virtual clock, so every
// frame is exact no matter how slow the screenshots are.

import { chromium } from 'playwright-core';
import { execFileSync } from 'node:child_process';
import { mkdirSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const outDir = join(here, '..', 'media');
const FPS = 30;
// output width per scene ('social' renders docs/media/social-preview.png instead) (the page is captured at 2x and scaled down by gifski)
const WIDTH = { hero: 1200, states: 1100, approve: 1100, question: 1100, sessions: 1100, ambient: 1100, pill: 1100 };

const args = process.argv.slice(2);
const framesOnly = args.includes('--frames-only');
const atArg = args.find(a => a.startsWith('--at='));
const jobs = args.filter(a => !a.startsWith('--'));
const list = jobs.length ? jobs : ['hero', 'hero:zh', 'states', 'approve', 'question', 'sessions', 'ambient', 'pill'];

mkdirSync(outDir, { recursive: true });
const browser = await chromium.launch({ channel: 'chrome' });

for (const job of list) {
  const [scene, lang = 'en'] = job.split(':');
  const name = lang === 'en' ? scene : `${scene}-${lang}`;
  const page = await browser.newPage({ deviceScaleFactor: 2, viewport: { width: 1600, height: 1000 } });
  await page.goto(`file://${join(here, 'index.html')}?scene=${scene}&lang=${lang}&record=1`);
  await page.waitForFunction(() => window.demo && window.demo.ready);
  const view = await page.evaluate(() => window.demo.view());
  await page.setViewportSize({ width: view.w, height: view.h });
  const clip = { x: 0, y: 0, width: view.w, height: view.h };
  // the first capture after a resize can come back tiled; throw one away
  await page.waitForTimeout(300);
  await page.screenshot({ clip });

  if (atArg) { // single still frames for checking: --at=1.5,7.8
    for (const t of atArg.slice(5).split(',').map(Number)) {
      await page.evaluate(t => { const d = 1 / 60; while (window.__t === undefined || window.__t + d <= t) { window.__t = (window.__t || 0) + d; window.demo.step(d); } }, t);
      const f = join(outDir, '..', 'demo', 'stills', `${name}@${t}.png`);
      mkdirSync(dirname(f), { recursive: true });
      await page.screenshot({ path: f, clip });
      console.log(f);
    }
    await page.close();
    continue;
  }

  const duration = await page.evaluate(() => window.demo.duration());
  if (scene === 'social') { // a still, not a GIF
    for (let i = 0; i < duration * FPS; i++) await page.evaluate(dt => window.demo.step(dt), 1 / FPS);
    const png = join(outDir, 'social-preview.png');
    await page.screenshot({ path: png, clip });
    execFileSync('sips', ['-Z', '1280', png], { stdio: 'ignore' });
    console.log('social-preview.png');
    await page.close();
    continue;
  }
  const frames = join(tmpdir(), `notchling-${name}`);
  rmSync(frames, { recursive: true, force: true });
  mkdirSync(frames, { recursive: true });
  const n = Math.round(duration * FPS);
  for (let i = 0; i < n; i++) {
    await page.evaluate(dt => window.demo.step(dt), 1 / FPS);
    await page.screenshot({ path: join(frames, `f${String(i).padStart(4, '0')}.png`), clip });
  }
  await page.close();
  if (framesOnly) { console.log(name, n, 'frames →', frames); continue; }

  const gif = join(outDir, `${name}.gif`);
  const files = Array.from({ length: n }, (_, i) => join(frames, `f${String(i).padStart(4, '0')}.png`));
  execFileSync('gifski', ['--fps', String(FPS), '--width', String(WIDTH[scene] || 1000), '--quality', '90', '-o', gif, ...files], { stdio: 'ignore' });
  console.log(`${name}.gif  ${(statSync(gif).size / 1e6).toFixed(1)} MB  ${n} frames`);
}
await browser.close();
