// The page's demos. Everything runs on made-up people and projects, and follows the app's own rules and words.
import { NOTES, REST, face, glyph, pose } from './bird.js';
import { BarIcon, STYLES } from './bar.js';
import { mountDay } from './day.js';
import { addNews, clock, copyText, mountPanel, paintPanels } from './panel.js';
import { makeRail } from './rail.js';
import { STEPS, run } from './run.js';
import { CUES, hush, perform } from './sounds.js';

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

let style = 'ring';
const icons = new Map();
const inSight = new Set();
const watcher = new IntersectionObserver((entries) => {
  for (const { target, isIntersecting } of entries) inSight[isIntersecting ? 'add' : 'delete'](target);
  if (calm.matches) paintIcons();
});

/** `scene` says what an icon shows: a function for the live ones, or a fixed situation. */
function addIcon(place, scene, itsStyle, { roomy = false } = {}) {
  icons.set(place, { scene, itsStyle, roomy });
  watcher.observe(place);
}

let lastFailed = false;
function liveScene() {
  const { state, step } = run.now;
  if (state === 'idle') return { runs: [], mark: lastFailed ? 'failed' : null };
  const share = 1 / (STEPS.length - 1);
  const it = { id: 'run', done: Math.max(0, step - 1) * share, step: 0 };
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
    const html = entry.icon.svg(now, { still: calm.matches, width: entry.roomy ? STYLES[wanted].width : 0 });
    if (entry.html !== html) {
      entry.html = html;
      place.innerHTML = html;
    }
  }
}

const half = { id: 'a', done: 0.5, step: 1 / 6 };
const SITUATIONS = [
  ['Nada rodando', [], null],
  ['Na fila', [{ id: 'a', done: 0, step: 0, queued: true }], null],
  ['1 rodando', [half], null],
  ['2 rodando', [half, { id: 'b', done: 0.17, step: 1 / 6 }], null],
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
  $('time').textContent = time;
  // While it is held, the handle is where the finger is, and the drawing goes after it.
  if (!run.held) $('moment').value = run.at;
  $('moment').setAttribute('aria-valuetext', title);
  $('play').textContent = run.playing ? 'Pausar' : 'Tocar';
  $('passes').setAttribute('aria-pressed', !run.fails);
  $('fails').setAttribute('aria-pressed', run.fails);
  if (inSight.has($('scene'))) drawRail(railWidth, now, calm.matches);

  if (state === before) return;
  const isOver = state === 'passed' || state === 'failed';
  if (isOver) lastFailed = run.fails;
  if (isOver && before === 'running' && run.playing) announce(`aurora-web: ${run.fails ? 'falhou' : 'passou'} em ${time}`);
  if (state === 'running' && before === 'queued' && run.playing) announce('aurora-web: começou a rodar');
  before = state;
}

function goTo(moment) {
  run.playing = false;
  run.go(moment);
}
$('moment').oninput = ({ target }) => goTo(Number(target.value));
$('moment').onpointerdown = () => (run.held = true);
for (const name of ['pointerup', 'pointercancel']) addEventListener(name, () => (run.held = false));
// A tenth at a time is right for a finger and too little for a key.
$('moment').onkeydown = (event) => {
  const way = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[event.key];
  if (!way) return;
  event.preventDefault();
  goTo(Math.min(run.want, run.end) + 2 * way);
};
$('play').onclick = () => {
  run.playing = !run.playing;
  if (run.playing && run.want >= run.end) run.go(0);
};
const choose = (fails) => () => {
  // Before the tests, where both stories are still the same.
  run.go(Math.min(run.want, 56));
  run.fails = fails;
};
$('passes').onclick = choose(false);
$('fails').onclick = choose(true);

let last = 0;
let lastIcons = 0;
function tick(ms) {
  requestAnimationFrame(tick);
  // Without movement, everything changes at once, twice a second.
  if (calm.matches && ms - last < 500) return;
  run.tick(Math.min(calm.matches ? 0.5 : 0.1, (ms - last) / 1000));
  if (calm.matches) run.jump();
  last = ms;
  paintRun(ms / 1000);
  paintPanels();
  if (ms - lastIcons < 1000 / 31) return;
  lastIcons = ms;
  paintIcons();
}

// The bird and its sounds: in the opening, on the bar and where each sound can be heard.

const isLoud = () => $('sound').getAttribute('aria-pressed') === 'true';
const words = [...$('song').children];
const drawOpening = (isSong) => (p, t) => {
  $('face').firstElementChild.innerHTML = face(p);
  $('glyph').innerHTML = glyph(p);
  words.forEach((word, i) => {
    const since = t === null ? -1 : t - NOTES[i][0];
    word.classList.toggle('on', isSong && since > -0.02 && since < NOTES[i][1] + 0.05);
  });
};
const drawOnBar = (p) => ($('bird').firstElementChild.innerHTML = glyph(p));

function arrive(silent) {
  const { who, kind, title, repo } = addNews();
  perform(kind, {
    silent: silent || !isLoud(),
    draw: drawOpening(kind === 'commit'),
    onStart() {
      const { name } = CUES[kind];
      $('news-title').textContent = `${who} ${{ Commit: 'subiu commit', Merge: 'fez merge' }[name] ?? 'abriu um PR'}`;
      $('news-body').textContent = `${title} · ${repo}`;
      $('news').classList.add('in-sight');
      clearTimeout(newsTimer);
      newsTimer = setTimeout(() => $('news').classList.remove('in-sight'), 4300);
    },
  });
}
let newsTimer = 0;

// Once, without a sound, for who is still at the top of the page.
const greeting = calm.matches ? 0 : setTimeout(() => !document.hidden && scrollY < 300 && arrive(true), 1800);
$('push').onclick = () => {
  clearTimeout(greeting);
  arrive(false);
};
$('face').onclick = () => {
  clearTimeout(greeting);
  perform('commit', { silent: !isLoud(), draw: drawOpening(true) });
};
$('bird').onclick = () => {
  clearTimeout(greeting);
  perform('commit', { draw: drawOnBar });
};
$('sound').onclick = () => {
  $('sound').setAttribute('aria-pressed', !isLoud());
  if (!isLoud()) hush();
};

const PLAY = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 4.5v15l12.5-7.5z"/></svg>';
$('cues').innerHTML = Object.entries(CUES)
  .map(
    ([id, { name, does, wave }]) =>
      `<li><button type="button" data-cue="${id}">${PLAY}<span><b>${name}</b><small>${does}</small></span>` +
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

const paintClocks = () => all('[data-clock]').forEach((place) => (place.textContent = clock()));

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
all('[data-panel]').forEach((box) =>
  mountPanel(box, {
    say,
    open: { team: 'n1', english: 'en' }[box.dataset.panel] ?? null,
    onSettings() {
      openPanel(false);
      $('styles').closest('.stage').scrollIntoView({ block: 'center' });
      $('styles').querySelector(':checked').focus({ preventScroll: true });
      say('No app, são os Ajustes. Aqui, escolha o seu ícone');
    },
  }),
);

mountDay($('day'), $('day-form'));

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

const picture = (p) => `<svg viewBox="0 0 100 100" aria-hidden="true">${face(p)}</svg>`;
const FILM = [
  [0, 'Olha para você'],
  [0.22, 'Percebe e inclina a cabeça'],
  [0.44, 'Vira o rosto de lado'],
  [0.62, '“Bem”'],
  [1.12, '“Vi”, de topete em pé'],
  [1.9, 'Volta a olhar para você'],
];
$('film').innerHTML = FILM.map(([t, text]) => `<li>${picture(t ? pose(t) : REST)}<p>${text}</p></li>`).join('');
all('[data-face]').forEach((place) => (place.innerHTML = face()));

// Five minutes of reads: every 30 seconds, and every 12 from the middle on.
const reads = [0, 30, 60, 90, 120].map((at) => [at, '']);
for (let at = 150; at <= 282; at += 12) reads.push([at, 'busy']);
$('beat').innerHTML = reads.map(([at, kind]) => `<i class="${kind}" style="left:${at / 2.9}%"></i>`).join('');

const styles = Object.entries(STYLES);
$('styles').innerHTML = styles
  .map(
    ([id, { name, summary }]) =>
      `<label><input type="radio" name="style" value="${id}"${id === style ? ' checked' : ''}><span class="icon"></span>` +
      `<span><b>${name}</b><small>${summary}</small></span></label>`,
  )
  .join('');
$('four').innerHTML = styles.map(([, { name }]) => `<div><span class="icon"></span>${name}</div>`).join('');
$('situations').innerHTML = SITUATIONS.map(([name]) => `<div>${name}<span class="icon"></span></div>`).join('');

all('[data-icon]').forEach((place) => addIcon(place, liveScene));
for (const list of ['styles', 'four'])
  $(list)
    .querySelectorAll('.icon')
    .forEach((place, i) => addIcon(place, liveScene, styles[i][0], { roomy: true }));
$('situations')
  .querySelectorAll('.icon')
  .forEach((place, i) => addIcon(place, { runs: SITUATIONS[i][1], mark: SITUATIONS[i][2] }));

function pick(chosen) {
  style = chosen;
  $('summary').textContent = `Aqui, no estilo ${STYLES[style].name}.`;
  if (calm.matches) paintIcons();
}
$('styles').onchange = ({ target }) => pick(target.value);

pick(style);
paintClocks();
setInterval(paintClocks, 15_000);
drawOpening(false)(REST, null);
drawOnBar(REST);
$('perch').innerHTML = face();
markLink();
document.fonts.ready.then(markLink);

watcher.observe($('scene'));
new ResizeObserver(([{ contentRect }]) => (railWidth = contentRect.width)).observe($('scene'));
// It starts under way, so the first look already shows something.
run.playing = !calm.matches;
run.go(24);
run.jump();
requestAnimationFrame(tick);
