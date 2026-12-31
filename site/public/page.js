// The page's demos. Everything runs on made-up people and projects, and follows the app's own rules and words.
import { REST, face, glyph } from './bird.js';
import { BarIcon, STYLES } from './bar.js';
import { mountInsights } from './insights.js';
import { macSign } from './load.js';
import { clock, copyText, mountPanel, paintPanels } from './panel.js';
import { makeMac } from './mac.js';
import { makeRail } from './rail.js';
import { STEPS, run } from './run.js';
import { CUES, hush, perform } from './sounds.js';
import { limitSign } from './usage.js';

const $ = (id) => document.getElementById(id);
const all = (selector) => document.querySelectorAll(selector);
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const seconds = () => performance.now() / 1000;

let sayTimer = 0;
/** A few words in passing, at the foot of the window. */
function say(text) {
  $('says').textContent = text;
  $('says').classList.add('on');
  clearTimeout(sayTimer);
  sayTimer = setTimeout(() => $('says').classList.remove('on'), 2400);
}

// The menu bar icon, wherever it shows up. Only what is on the screen is drawn.

let style = 'rail';
const icons = new Map();
const inSight = new Set();
const watcher = new IntersectionObserver((entries) => {
  for (const { target, isIntersecting } of entries) inSight[isIntersecting ? 'add' : 'delete'](target);
  if (calm.matches) paintIcons();
});

/** `scene` says what an icon shows: a function for the live ones, or a fixed situation. */
function addIcon(place, scene, itsStyle, { roomy = false, song = () => null } = {}) {
  icons.set(place, { scene, itsStyle, roomy, song });
  watcher.observe(place);
}

let lastFailed = false;
const liveScene = () => sceneOf(run, lastFailed);
function sceneOf({ now: { state, step } }, lastFailed = false) {
  if (state === 'idle') return { runs: [], mark: lastFailed ? 'failed' : null };
  const share = 1 / (STEPS.length - 1);
  const it = { id: 'run', done: Math.max(0, step - 1) * share, step: 0, steps: STEPS.length - 1 };
  if (state === 'queued') it.queued = true;
  else if (state === 'running') it.step = share;
  else Object.assign(it, { done: 1, end: state });
  return { runs: [it], mark: null };
}

function paintIcons() {
  const now = seconds();
  for (const [place, entry] of icons) {
    if (!inSight.has(place)) continue;
    const wanted = entry.itsStyle ?? style;
    const isFresh = entry.icon?.style !== wanted;
    if (isFresh) entry.icon = new BarIcon(wanted);
    const scene = typeof entry.scene === 'function' ? entry.scene() : entry.scene;
    const key = JSON.stringify(scene);
    if (isFresh || entry.key !== key) {
      entry.key = key;
      // A new icon starts already settled, instead of appearing on the screen.
      entry.icon.show(scene.runs, scene.mark, isFresh ? now - 9 : now);
    }
    const html = entry.icon.svg(now, { still: calm.matches, width: entry.roomy ? STYLES[wanted].width : 0, song: entry.song() });
    if (entry.html !== html) {
      entry.html = html;
      place.innerHTML = html;
    }
  }
}

const half = { id: 'a', done: 0.5, step: 1 / 6, steps: 6 };
const SITUATIONS = [
  ['Nada rodando', [], null],
  ['Na fila', [{ id: 'a', done: 0, step: 0, steps: 6, queued: true }], null],
  ['1 rodando', [half], null],
  ['2 rodando', [half, { id: 'b', done: 1 / 6, step: 1 / 6, steps: 6 }], null],
  ['Passou', [{ id: 'a', done: 1, end: 'passed' }], null],
  ['Falhou', [{ id: 'a', done: 1, end: 'failed' }], null],
  ['A última falhou', [], 'failed'],
  ['Sem saber', [], 'unknown'],
];

// The run: the rail, its controls and the notices when it starts and ends.

const drawRail = makeRail($('rail'));
let railWidth = 0;
let before = 'idle';
let noticeTimer = 0;

function announce(title) {
  $('told-title').textContent = title;
  $('told').classList.add('in-sight');
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => $('told').classList.remove('in-sight'), 3600);
}

function paintRun(now) {
  const { state, title, time } = run.now;
  if ($('step').textContent !== title) $('step').textContent = title;
  $('step').className = { passed: 'good', failed: 'bad' }[state] ?? '';
  $('time').textContent = run.held ? 'Pausado' : time;
  if (inSight.has($('scene'))) drawRail(railWidth, now, calm.matches);

  if (state === before) return;
  const isOver = state === 'passed' || state === 'failed';
  if (isOver) lastFailed = run.fails;
  if (isOver && before === 'running' && run.playing && !run.held) announce(`aurora-web: ${run.fails ? 'falhou' : 'passou'} em ${time}`);
  if (state === 'running' && before === 'queued' && run.playing && !run.held) announce('aurora-web: começou a rodar');
  before = state;
}

// Holding the bar pauses the run, dragging it goes to another moment, and letting go carries on from there.
let grip;
$('hold').onpointerdown = (event) => {
  if (event.button) return;
  event.target.setPointerCapture(event.pointerId);
  grip = { x: event.clientX, at: Math.min(run.at, run.end) };
  run.hold();
};
$('hold').onpointermove = ({ clientX }) => {
  // A finger is never quite still.
  if (!run.held || !grip || (run.frozen && Math.abs(clientX - grip.x) < 6)) return;
  run.drag(Math.min(run.end, grip.at + ((clientX - grip.x) / railWidth) * 100));
};
$('hold').onkeydown = ({ key }) => {
  if (key === ' ' || key === 'Enter') run.hold();
};
for (const name of ['lostpointercapture', 'pointercancel', 'keyup', 'blur']) {
  $('hold').addEventListener(name, () => {
    grip = null;
    run.release();
  });
}
// A long press on a phone would open a menu.
$('hold').oncontextmenu = (event) => event.preventDefault();

let last = 0;
let lastIcons = 0;
function tick(ms) {
  requestAnimationFrame(tick);
  // Without movement, everything changes at once, twice a second.
  if (calm.matches && ms - last < 500) return;
  const dt = Math.min(calm.matches ? 0.5 : 0.1, (ms - last) / 1000);
  run.tick(dt);
  if (calm.matches) run.jump();
  last = ms;
  // The Mac's story only goes on while somebody can see it.
  if (inSight.has($('mac'))) {
    mac.tick(dt);
    chapters[mac.chapter]?.style.setProperty('--done', mac.progress);
  }
  paintRun(ms / 1000);
  paintPanels();
  if (ms - lastIcons < 1000 / 31) return;
  lastIcons = ms;
  paintIcons();
}

// The bird and its sounds: in the opening's Mac, on the bar and where each sound can be heard.

const isLoud = () => $('sound').getAttribute('aria-pressed') === 'true';
const drawOnBar = (p) => ($('bird').firstElementChild.innerHTML = glyph(p));
$('bird').onclick = () => perform('commit', { draw: drawOnBar });

const chapters = [...$('chapters').querySelectorAll('button')];
const openStyles = () => {
  openPanel(false);
  $('styles').closest('.stage').scrollIntoView({ block: 'center' });
  $('styles').querySelector(':checked').focus({ preventScroll: true });
  say('No app, são os Ajustes. Aqui, escolha o seu ícone');
};
const mac = makeMac($('mac'), {
  say,
  onSettings: openStyles,
  calm: () => calm.matches,
  sing: (kind) =>
    perform(kind, { silent: !isLoud(), draw: (p) => (mac.song = p), onEnd: () => (mac.song = null) }),
  onChange() {
    $('show').textContent = mac?.playing ? 'Pausar' : 'Continuar';
    chapters.forEach((it, i) => it.toggleAttribute('aria-current', i === mac?.chapter));
  },
});
chapters.forEach((it, i) => (it.onclick = () => mac.go(i)));
$('show').onclick = () => mac.play(!mac.playing);
$('sound').onclick = () => {
  $('sound').setAttribute('aria-pressed', !isLoud());
  if (!isLoud()) hush();
};

const PLAY = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 4.5v15l12.5-7.5z"/></svg>';
$('cues').innerHTML = Object.entries(CUES)
  .map(
    ([id, { name, wave }]) =>
      `<li><button type="button" data-cue="${id}">${PLAY}<b>${name}</b>` +
      `<span class="wave" aria-hidden="true">${wave.map((height) => `<i style="height:${height}%"></i>`).join('')}</span></button></li>`,
  )
  .join('');

let leaving;
function hear(id) {
  const { title, body, seconds: length, length: gesture } = CUES[id];
  const bars = [...$('cues').querySelectorAll(`[data-cue="${id}"] .wave i`)];
  perform(id, {
    draw(p, t) {
      $('perch').innerHTML = face(p);
      bars.forEach((bar, i) => bar.classList.toggle('on', t !== null && t < length + 0.15 && i / bars.length < t / length));
    },
    onStart() {
      clearTimeout(leaving);
      $('heard-title').textContent = title;
      $('heard-body').textContent = body;
      $('heard').classList.add('in-sight');
    },
    // The short gestures are over before anyone could read the notification.
    onEnd() {
      clearTimeout(leaving);
      leaving = setTimeout(() => $('heard').classList.remove('in-sight'), Math.max(0, 2.4 - gesture) * 1000);
    },
  });
}
$('cues').onclick = ({ target }) => {
  const button = target.closest('[data-cue]');
  if (button) hear(button.dataset.cue);
};

// The rest of the page.

const day = (options) => new Date().toLocaleDateString('pt-BR', options).replace(/\./g, '');
function paintClocks() {
  const fill = (name, text) => all(`[data-${name}]`).forEach((place) => (place.textContent = text));
  fill('clock', clock());
  fill('date', day({ weekday: 'short', day: 'numeric', month: 'short' }).replace(',', ''));
  fill('weekday', day({ weekday: 'short' }));
  fill('day-number', new Date().getDate());
}

const tray = $('tray');
function openPanel(isOpen) {
  $('drop').hidden = !isOpen;
  tray.setAttribute('aria-expanded', isOpen);
  paintPanels();
}
tray.onclick = () => openPanel($('drop').hidden);
document.addEventListener('pointerdown', ({ target }) => !target.closest('#drop, #tray') && openPanel(false));
document.addEventListener('keydown', ({ key }) => {
  if (key !== 'Escape' || $('drop').hidden) return;
  openPanel(false);
  tray.focus();
});
for (const box of all('[data-panel]:not(#mac-panel)')) {
  const { panel: parts } = box.dataset;
  // What the menu bar above it says beside the bird.
  const sign = box.parentElement.querySelector('[data-sign]');
  const panel = mountPanel(box, {
    say,
    onMac: (mac) => sign && (sign.innerHTML = macSign(mac) || limitSign(mac.limits)),
    open: { english: 'en', load: 'tests' }[parts] ?? null,
    page: { usage: 'usage', load: 'load' }[parts],
    onSettings: openStyles,
  });
  // The choice above the panel changes it.
  const form = box.closest('.in')?.querySelector('form.seg');
  if (!form) continue;
  const choose = () => {
    const { limits = 'plenty', heat } = Object.fromEntries(new FormData(form));
    panel.set({ limits, isHot: heat === 'hot' });
  };
  form.addEventListener('change', choose);
  choose();
}

mountInsights($('studio'), $('sight'), $('day'), $('whisper'));

// A highlight on the bar slides to the part being read.
const links = [...$('links').children];
function markLink() {
  const read = links.findLast(({ hash }) => $(hash.slice(1)).getBoundingClientRect().top < innerHeight * 0.4);
  for (const it of links) it.toggleAttribute('aria-current', it === read);
  $('links').style.setProperty('--shown', read ? 1 : 0);
  if (!read) return;
  $('links').style.setProperty('--x', `${read.offsetLeft}px`);
  $('links').style.setProperty('--w', `${read.offsetWidth}px`);
}
addEventListener('scroll', markLink, { passive: true });
addEventListener('resize', markLink);

$('copy').onclick = async () => {
  const isDone = await copyText($('commands').textContent);
  if (!isDone) getSelection().selectAllChildren($('commands'));
  $('copy').textContent = isDone ? 'Copiado' : 'Selecionado';
  setTimeout(() => ($('copy').textContent = 'Copiar'), 1600);
};

all('[data-face]').forEach((place) => (place.innerHTML = face()));

const styles = Object.entries(STYLES);
$('styles').innerHTML = styles
  .map(
    ([id, { name }]) =>
      `<label><input type="radio" name="style" value="${id}"${id === style ? ' checked' : ''}><span class="icon"></span>` +
      `<b>${name}</b></label>`,
  )
  .join('');
$('situations').innerHTML = SITUATIONS.map(([name]) => `<div>${name}<span class="icon"></span></div>`).join('');

all('[data-icon]').forEach((place) => addIcon(place, liveScene));
addIcon($('mac').querySelector('[data-mac="icon"]'), () => sceneOf(mac.ci), undefined, { song: () => mac.song });
$('styles')
  .querySelectorAll('.icon')
  .forEach((place, i) => addIcon(place, liveScene, styles[i][0], { roomy: true }));
$('situations')
  .querySelectorAll('.icon')
  .forEach((place, i) => addIcon(place, { runs: SITUATIONS[i][1], mark: SITUATIONS[i][2] }));

function pick(chosen) {
  style = chosen;
  if (calm.matches) paintIcons();
}
$('styles').onchange = ({ target }) => pick(target.value);

pick(style);
paintClocks();
setInterval(paintClocks, 15_000);
drawOnBar(REST);
$('perch').innerHTML = face();
markLink();
document.fonts.ready.then(markLink);

watcher.observe($('scene'));
new ResizeObserver(([{ contentRect }]) => (railWidth = contentRect.width)).observe($('scene'));
// The run waits for somebody to get to it, and starts under way: the first look already shows something.
run.playing = false;
const starter = new IntersectionObserver((entries) => {
  if (!entries.some(({ isIntersecting }) => isIntersecting)) return;
  starter.disconnect();
  run.playing = !calm.matches;
  run.draw();
  run.go(24);
  run.jump();
});
for (const place of [$('scene'), $('styles')]) starter.observe(place);
watcher.observe($('mac'));
mac.go(0);
requestAnimationFrame(tick);
