// 웹판(js/)의 그림 · 소리 · 수치 · 대본을 Godot 프로젝트에 쓸 파일로 뽑아냅니다. 웹판 파일은 읽기만 합니다.
//   node godot/tools/export_assets.mjs [--force]        (playwright 와 ffmpeg 필요)
// 이미 있는 그림 · 소리 · 대본은 건드리지 않습니다 (바꿔 넣은 것이 지워지지 않게). 모두 새로 뽑으려면 --force
// data/game.json 과 tools/stages.json 은 늘 새로 씁니다.
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const HERE = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.join(HERE, '..'), ROOT = path.join(OUT, '..');

const FORCE = process.argv.includes('--force');

// 게임에 나오는 것. 웹판에 장면 · 인물을 더했으면 여기에도 더합니다.
const CHAPTERS = ['ch0', 'ch1', 'ch2', 'ch3', 'ch4', 'ch5'];
const ENDS = ['A', 'B', 'C', 'D1', 'D2', 'E']; // js/story/endings.js 를 엔딩마다 story/ending_<이름>.txt 로 나눔
const SCENES = ['title', 'dock', 'village', 'village_dawn', 'wood', 'wood_ruin', 'camp', 'riverroad', 'saltford', 'chapel', 'clinic', 'warehouse', 'pier', 'manor', 'pass', 'abbey', 'crypt', 'grey_edge', 'grey', 'memory', 'grey_heart', 'faraway',
  'capital_gate', 'lower', 'study', 'safehouse', 'plaza', 'tower', 'chamber', 'lake_night', 'lake_dawn', 'capital_ash', 'capital_dawn'];
const LOOKS = ['ian', 'mira0', 'mira', 'bran', 'corwin', 'eda', 'tobi', 'godwin', 'smith', 'villager_f', 'villager_m', 'serin', 'sol', 'rebel', 'archer',
  'petro', 'ilsa', 'fin', 'hamel', 'guard', 'merc', 'physician', 'kas', 'oren', 'isak', 'garret', 'ela', 'teo', 'knight', 'varek', 'nia', 'miel', 'line'];
const ASHED = ['ian', 'mira0', 'mira', 'bran', 'corwin', 'serin']; // 전투에서 재가 묻는 동료
const GHOSTS = ['sol', 'hamel', 'oren', 'isak', 'garret', 'ela', 'teo', 'corwin', 'miel', 'line']; // 재그림자가 된 사람 (kind=ghost)
const MONSTERS = ['shade', 'shade_big', 'shade_girl', 'hound', 'bound', 'colossus', 'lamp_guard', 'heart'];
const EXPRS = ['neutral', 'soft', 'smile', 'sad', 'angry', 'surprised', 'hurt', 'serious', 'cry', 'smirk', 'flustered'];
const MUSIC = { title: 128, night: 64, tension: 64, battle: 128, boss: 64, sad: 128, wood: 64, camp: 64, calm: 64, grey: 64, memory: 128, capital: 64, final: 128, hope: 128 }; // 한 바퀴(16분음표)
const AMB = ['water', 'wind', 'fire', 'hum', 'crowd'];
const SFX = ['step', 'whoosh', 'bell', 'tick', 'click', 'confirm', 'cancel', 'deny', 'choice', 'trustUp', 'trustDown', 'item', 'card', 'page', 'hit', 'crit',
  'slash', 'heal', 'light', 'lightUp', 'lampFire', 'ashBurst', 'ash', 'guard', 'stun', 'death', 'miss', 'victory', 'defeat', 'boom', 'move', 'xp', 'levelUp', 'name', 'lamp', 'door'];

const AUDIO_PATCH = `
export async function __render(kind, id, sec, opt = {}) {
  const AC = window.AudioContext, SI = window.setInterval;
  const off = new OfflineAudioContext(2, Math.ceil(44100 * sec), 44100);
  off.resume = async () => {};
  window.AudioContext = function () { return off; };
  window.setInterval = () => 0;
  ctx = null; vkit = null; cur = null; fading = []; wantTrack = wantAmb = null; amb = null; lastTouch = -1e9;
  for (const k in last) delete last[k];
  vol.music = 0.8; vol.sfx = 0.7; vol.voice = 1;
  initAudio();
  if (kind === 'music') {
    const gain = off.createGain();
    gain.gain.value = TRIM[id] || 1;
    gain.connect(musicBus);
    const tr = (cur = { id, T: TRACKS[id], gain, step: 0, next: 0 }), spb = 60 / tr.T.bpm / 4;
    for (; tr.step * spb < sec; tr.step++) {
      const bar = Math.floor(tr.step / 16) % tr.T.prog.length;
      for (const v of tr.T.voices) v(tr, bar, tr.step % 16, tr.step * spb, spb);
    }
    cur = null;
  } else if (kind === 'amb') playAmb(id);
  else if (kind === 'sfx') sfx(id);
  else if (kind === 'touch') touchSound(false);
  else if (kind === 'voice') makeVoiceKit(off, voiceBus).blip(id, 0.004, opt);
  window.AudioContext = AC; window.setInterval = SI;
  const b = await off.startRendering();
  const L = b.getChannelData(0), R = b.getChannelData(1), o = new Float32Array(L.length * 2);
  for (let i = 0; i < L.length; i++) { o[i * 2] = L[i]; o[i * 2 + 1] = R[i]; }
  const u = new Uint8Array(o.buffer);
  let s = '';
  for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768));
  return btoa(s);
}
export const __bpm = (id) => TRACKS[id].bpm;
`;
// 소품을 하나씩 따로 그림 (난수 순서는 게임과 같게 → 그림이 똑같음)
const BG_PATCH = `
export function __split(S) {
  const T = TIMES[S.time || 'night'], R = rng(S.id), SS = { ...S, dyn: [] };
  const out = [], lights = [];
  (THEMES[S.theme] || THEMES.village)(SS, T, R, out, lights);
  const props = S.props || [], res = [];
  for (const p of [...props.filter((p) => !p.front), ...props.filter((p) => p.front)]) {
    const L = [];
    const l = layer(SS, 1, (g) => PROPS[p.t](g, R, p, L, p.base || GROUND));
    res.push({ t: p.t, front: !!p.front, c: l.c, lights: L });
  }
  for (const p of props) if (p.t === 'campfire' || p.t === 'fireplace') SS.dyn.push({ type: 'fire', x: p.x, y: (p.base || GROUND) - 4, small: p.t === 'fireplace' });
  // 이야기에 따라 나타나고 사라지는 소품
  const cond = (S.condProps || []).map((p) => { const [c, g] = makeCanvas(S.width, H); drawProp(g, p, 0); return { t: p.t, when: p.when, c }; });
  return { layers: out, props: res, cond, lights, dyn: SS.dyn, moon: !!T.moon };
}
export const __fog = () => fogTextures('#ffffff');
`;
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.woff2': 'font/woff2', '.png': 'image/png' };

const put = (rel, data, always) => {
  const f = path.join(OUT, rel);
  if (fs.existsSync(f) && !FORCE && !always) return;
  fs.mkdirSync(path.dirname(f), { recursive: true });
  fs.writeFileSync(f, data);
};
const json = (o) => JSON.stringify(o, null, 1) + '\n';
const png = (url) => Buffer.from(url.split(',')[1], 'base64');

const br = await chromium.launch();
const page = await br.newPage();
await page.route('http://game.local/**', (r) => {
  const p = new URL(r.request().url()).pathname;
  if (p === '/blank.html') return r.fulfill({ status: 200, contentType: 'text/html', body: '<!doctype html><title>x</title>' });
  let body = fs.readFileSync(path.join(ROOT, p));
  if (p === '/js/audio.js') body = body.toString() + AUDIO_PATCH;
  if (p === '/js/bg.js') body = body.toString() + BG_PATCH;
  r.fulfill({ status: 200, contentType: TYPES[path.extname(p)] || 'application/octet-stream', body });
});
page.on('pageerror', (e) => console.error('페이지 오류', e.message));
await page.goto('http://game.local/blank.html');

// ───── 그림 ─────
const art = await page.evaluate(async ({ SCENES, LOOKS, EXPRS, ASHED, GHOSTS, MONSTERS }) => {
  const A = await import('/js/art.js'), BG = await import('/js/bg.js');
  const { SCENES: DEF } = await import('/js/data/scenes.js');
  const { LOOKS: LK } = await import('/js/data/looks.js');
  const cv = (w, h) => { const c = document.createElement('canvas'); c.width = w; c.height = h; return [c, c.getContext('2d')]; };
  const crop = (c) => {
    const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
    let x0 = c.width, y0 = c.height, x1 = -1, y1 = -1;
    for (let y = 0; y < c.height; y++) for (let x = 0; x < c.width; x++) if (d[(y * c.width + x) * 4 + 3]) {
      x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
    }
    if (x1 < 0) return null;
    const [o, g] = cv(x1 - x0 + 1, y1 - y0 + 1);
    g.drawImage(c, -x0, -y0);
    return { x: x0, y: y0, w: o.width, h: o.height, url: o.toDataURL() };
  };
  const scenes = {};
  for (const id of SCENES) {
    const B = BG.__split(DEF[id]);
    scenes[id] = {
      def: DEF[id], moon: B.moon, dyn: B.dyn, lights: B.lights,
      layers: B.layers.map((l) => ({ f: l.f, w: l.c.width, h: l.c.height, url: l.c.toDataURL() })),
      props: B.props.map((p) => ({ t: p.t, front: p.front, lights: p.lights, ...crop(p.c) })),
      cond: B.cond.map((p) => ({ t: p.t, when: p.when, ...crop(p.c) })),
    };
  }
  const chars = {};
  for (const id of LOOKS) {
    const P = A.POSE_NAMES, [c, g] = cv(A.SPR_W * P.length, A.SPR_H), light = {}, ash = [];
    const s0 = A.sprite(id, 'idle0');
    P.forEach((p, i) => {
      const s = A.sprite(id, p);
      if (s.c.width !== A.SPR_W || s.c.height !== A.SPR_H || s.ax !== A.SPR_AX || s.foot !== A.SPR_FOOT) throw new Error('크기가 다름 ' + id + p);
      g.drawImage(s.c, i * A.SPR_W, 0);
      if (s.meta && s.meta.light) light[p] = [s.meta.light[0] - s.ax, s.meta.light[1] - s.foot];
    });
    if (ASHED.includes(id)) for (const k of [0.5, 1]) {
      const [c2, g2] = cv(c.width, c.height);
      P.forEach((p, i) => g2.drawImage(A.ashOverlay(A.sprite(id, p), k, id), i * A.SPR_W, 0));
      ash.push(c2.toDataURL());
    }
    const [pc, pg] = cv(64 * EXPRS.length, 64);
    EXPRS.forEach((e, i) => pg.drawImage(A.portrait(id, e), i * 64, 0));
    chars[id] = { url: c.toDataURL(), port: pc.toDataURL(), light, ash, top: A.spriteTop(s0), theme: LK[id].theme };
  }
  const ghosts = {};
  for (const id of GHOSTS) {
    const P = A.POSE_NAMES, [c, g] = cv(A.SPR_W * P.length, A.SPR_H);
    P.forEach((p, i) => g.drawImage(A.ghostSprite(id, p).c, i * A.SPR_W, 0));
    ghosts[id] = c.toDataURL();
  }
  const mons = {};
  for (const id of MONSTERS) {
    const m = [0, 1, 2, 3].map((f) => A.monster(id, f)), [c, g] = cv(m[0].c.width * 4, m[0].c.height);
    m.forEach((s, i) => g.drawImage(s.c, i * s.c.width, 0));
    mons[id] = { url: c.toDataURL(), w: m[0].c.width, h: m[0].c.height, ax: m[0].ax, foot: m[0].foot, eye: m[0].eye, top: A.spriteTop(m[0]) };
  }
  const [fc, fg] = cv(220 * 6, 96);
  BG.__fog().forEach((c, i) => fg.drawImage(c, i * 220, 0));
  return { scenes, chars, poses: A.POSE_NAMES, ghosts, mons, fog: fc.toDataURL() };
}, { SCENES, LOOKS, EXPRS, ASHED, GHOSTS, MONSTERS });

const stages = {};
for (const [id, s] of Object.entries(art.scenes)) {
  s.layers = s.layers.map((l, i) => { put(`assets/bg/${id}/layer${i}.png`, png(l.url)); return { ...l, url: `assets/bg/${id}/layer${i}.png` }; });
  const n = {};
  const prop = (p) => {
    n[p.t] = (n[p.t] || 0) + 1;
    const rel = `assets/bg/${id}/${p.t}${n[p.t]}.png`;
    put(rel, png(p.url));
    return { ...p, name: p.t + n[p.t], url: rel };
  };
  s.props = s.props.filter((p) => p.url).map(prop);
  s.cond = s.cond.map(prop);
  stages[id] = s;
}
const chars = {};
for (const [id, c] of Object.entries(art.chars)) {
  put(`assets/chars/${id}.png`, png(c.url));
  put(`assets/portraits/${id}.png`, png(c.port));
  c.ash.forEach((u, i) => put(`assets/chars/${id}_ash${i + 1}.png`, png(u)));
  chars[id] = { light: c.light, top: c.top, theme: c.theme, ash: c.ash.length };
}
for (const [id, url] of Object.entries(art.ghosts)) put(`assets/chars/${id}_ghost.png`, png(url));
for (const [id, m] of Object.entries(art.mons)) {
  put(`assets/chars/${id}.png`, png(m.url));
  delete m.url;
}
put('assets/fx/fog.png', png(art.fog));
put('tools/stages.json', json({ stages, poses: art.poses, chars, ghosts: GHOSTS, mons: art.mons }), true);

// ───── 소리 ─────
const SR = 44100;
const render = async (...a) => {
  const b = Buffer.from(await page.evaluate(async (a) => (await import('/js/audio.js')).__render(...a), a), 'base64');
  return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength));
};
const have = (rel) => !FORCE && fs.existsSync(path.join(OUT, rel));
const encode = (rel, f, ogg) => {
  const file = path.join(OUT, rel);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const r = spawnSync('ffmpeg', ['-y', '-v', 'error', '-f', 'f32le', '-ar', SR, '-ac', 2, '-i', '-', ...(ogg ? ['-c:a', 'libvorbis', '-q:a', 5] : ['-c:a', 'pcm_s16le']), '-map_metadata', -1, file].map(String), { input: Buffer.from(f.buffer, f.byteOffset, f.byteLength) });
  if (r.status) throw new Error(String(r.stderr));
};
// 끝의 조용한 부분을 잘라 내고 살짝 흐리게 끝냄
const trim = (f) => {
  let n = f.length;
  while (n > 2 && Math.abs(f[n - 1]) < 0.0012 && Math.abs(f[n - 2]) < 0.0012) n -= 2;
  const o = f.slice(0, Math.max(n, 882)), k = Math.min(1764, o.length);
  for (let i = 0; i < k; i++) o[o.length - 1 - i] *= i / k;
  return o;
};
for (const [id, steps] of Object.entries(MUSIC)) {
  if (have(`assets/audio/music/${id}.ogg`)) continue;
  const bpm = await page.evaluate(async (id) => (await import('/js/audio.js')).__bpm(id), id);
  const L = steps * 60 / bpm / 4, f = await render('music', id, L * 2 + 0.1);
  const a = Math.round(L * SR) * 2; // 두 바퀴째만 씀 → 앞 바퀴의 여운이 이어져 이음매가 없음
  encode(`assets/audio/music/${id}.ogg`, f.slice(a, a * 2), true);
}
for (const id of AMB) {
  if (have(`assets/audio/amb/${id}.ogg`)) continue;
  // 처음과 끝을 겹쳐 이음매를 없앰
  const f = await render('amb', id, 22), a = 5 * SR * 2, n = 15 * SR * 2, x = SR * 2, o = f.slice(a, a + n);
  for (let i = 0; i < x; i++) { const k = Math.floor(i / 2) / SR; o[i] = f[a + i] * Math.sqrt(k) + f[a + n + i] * Math.sqrt(1 - k); }
  encode(`assets/audio/amb/${id}.ogg`, o, true);
}
for (const id of SFX) if (!have(`assets/audio/sfx/${id}.wav`)) encode(`assets/audio/sfx/${id}.wav`, trim(await render('sfx', id, id === 'bell' || id === 'card' ? 6 : 4)));
for (let i = 1; i <= 3; i++) if (!have(`assets/audio/sfx/touch${i}.wav`)) encode(`assets/audio/sfx/touch${i}.wav`, trim(await render('touch', '', 1)));
const V = await import(path.join(ROOT, 'js/voice.js'));
const voices = {};
for (const id of LOOKS) {
  const key = V.ALIAS[id] || id;
  if (voices[key]) continue;
  voices[key] = { gap: V.voiceOf(id).gap };
  if (have(`assets/audio/voice/${key}.wav`)) continue;
  encode(`assets/audio/voice/${key}.wav`, trim(await render('voice', id, 0.8, {})));
  encode(`assets/audio/voice/${key}_think.wav`, trim(await render('voice', id, 0.8, { think: true })));
}
await br.close();

// ───── 글꼴 · 대본 · 수치 ─────
for (const c of CHAPTERS) put(`story/${c}.txt`, (await import(path.join(ROOT, `js/story/${c}.js`))).default.trimStart());
const ends = (await import(path.join(ROOT, 'js/story/endings.js'))).default;
for (const e of ENDS) put(`story/ending_${e}.txt`, ends.slice(ends.indexOf(`== ending_${e}\n`)).split('\n// ─────')[0].trimEnd() + '\n');
const B = await import(path.join(ROOT, 'js/data/battle.js')), ST = await import(path.join(ROOT, 'js/state.js')), LK = await import(path.join(ROOT, 'js/data/looks.js'));
put('data/game.json', json({
  heroes: B.HEROES, base_skills: B.BASE_SKILLS, skills: B.SKILLS, traits: B.TRAITS, tree: B.TREE, branch: B.BRANCH,
  enemies: B.ENEMIES, acts: B.EACTS, encounters: B.ENCOUNTERS, xp_gain: B.XP_GAIN, xp_at: B.XP_AT, lv_floor: B.LV_FLOOR,
  items: ST.ITEMS, trust: ST.TRUST, names: ST.NAMES, endings: (await import(path.join(ROOT, 'js/data/endings.js'))).ENDINGS,
  speakers: Object.fromEntries(Object.entries(LK.SPEAKERS).filter(([, v]) => LOOKS.includes(v))), expr: LK.EXPR, expr_order: EXPRS, voices,
  chars, mons: art.mons,
}), true);
console.log('끝');
