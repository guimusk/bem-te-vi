// The page's demos. Everything runs on made-up people and projects, and follows the app's own rules and words.
import { LENGTH, NOTES, REST, SING, face, glyph, pose } from './bird.js';
import { BarIcon, STYLES } from './bar.js';

const $ = (id) => document.getElementById(id);
const all = (selector) => document.querySelectorAll(selector);
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const seconds = () => performance.now() / 1000;

// Icons of the panel, in the spirit of the system symbols the app uses.

const drawn = (color, inner) =>
  `<svg class="${color}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"` +
  ` stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${inner}</svg>`;
const disc = (color, sign) =>
  drawn(color, `<circle cx="12" cy="12" r="10" fill="currentColor" stroke="none"/><path d="${sign}" stroke="Canvas"/>`);
const SYMBOLS = {
  merge: drawn(
    'merge',
    '<circle cx="7" cy="5.5" r="2.3"/><circle cx="7" cy="18.5" r="2.3"/><circle cx="17.5" cy="13.5" r="2.3"/>' +
      '<path d="M7 8v8M7 8c.6 3.4 3.8 5.3 8.2 5.5"/>',
  ),
  pull: drawn(
    'good',
    '<circle cx="6.5" cy="5.5" r="2.3"/><circle cx="6.5" cy="18.5" r="2.3"/><circle cx="17.5" cy="18.5" r="2.3"/>' +
      '<path d="M6.5 8v8M17.5 16V9.5a3 3 0 0 0-3-3H11M13.2 4l-2.5 2.5L13.2 9"/>',
  ),
  push: drawn('quiet', '<circle cx="12" cy="12" r="9"/><path d="M12 16.5v-9M8.5 11 12 7.5l3.5 3.5"/>'),
  passed: disc('good', 'm7.5 12.4 3 3 6-6.5'),
  failed: disc('bad', 'm8.7 8.7 6.6 6.6m0-6.6-6.6 6.6'),
  queued: disc('wait', 'M12 7v5l3 2'),
};

// The team's news.

const ACTIONS = { push: 'subiu commit', pull: 'abriu um PR', merge: 'fez merge' };
let news = [
  { who: 'joao', kind: 'pull', title: 'Limite de tentativas no login', repo: 'aurora-api', age: 9 },
  { who: 'gabriel', kind: 'push', title: 'Troca de idioma sem reiniciar', repo: 'aurora-ios', age: 18 },
  { who: 'davi', kind: 'push', title: 'Corrige link quebrado no guia', repo: 'aurora-docs', age: 42 },
  { who: 'lia', kind: 'pull', title: 'Botão de compra no celular', repo: 'aurora-web', age: 58 },
];
const COMING = [
  { who: 'lia', kind: 'merge', title: 'Carrinho lembra os itens ao voltar', repo: 'aurora-web' },
  { who: 'davi', kind: 'pull', title: 'Guia de primeiros passos', repo: 'aurora-docs' },
  { who: 'joao', kind: 'merge', title: 'Limite de tentativas no login', repo: 'aurora-api' },
  { who: 'gabriel', kind: 'push', title: 'Animação ao abrir o menu', repo: 'aurora-ios' },
];
let arrived = 0;

// The run everybody on the page follows: `moment` goes from 0 to 100.

const STEPS = ['Preparar', 'Dependências', 'Tipos', 'Testes', 'Build'];
const QUEUE = 10;
const STEP = 16.4;
const FAILED_STEP = 3;
let moment = 40;
let fails = false;
let lastFailed = false;
let playing = !calm.matches;

const end = () => QUEUE + STEP * (fails ? FAILED_STEP + 0.5 : STEPS.length);
const duration = (value) => {
  const s = Math.round(value);
  if (s < 60) return `${s} s`;
  return s % 60 ? `${Math.floor(s / 60)} min ${s % 60} s` : `${s / 60} min`;
};
const ago = (minutes) => (minutes < 1 ? 'agora' : `há ${minutes} min`);

/** Where the run is, in the words of the panel. */
function situation() {
  const past = Math.min(moment, end()) - QUEUE;
  const time = duration(moment < QUEUE ? moment : past * 3.64);
  if (moment < 1) return { state: 'idle', done: 0, step: 'Nada rodando', time: '' };
  if (moment < QUEUE) return { state: 'queued', done: 0, step: 'Na fila', time };
  if (moment < end()) {
    const done = Math.floor(past / STEP);
    return { state: 'running', done, step: STEPS[done], time };
  }
  if (fails) return { state: 'failed', done: FAILED_STEP, step: `Falhou em ${STEPS[FAILED_STEP]}`, time };
  return { state: 'passed', done: STEPS.length, step: 'Passou', time };
}

// The app's panel, in the opening, in the CI section and under the site's own bar.

const row = (symbol, first, time, lines, extra = '') =>
  `<div class="row ${extra}">${symbol}<div><div class="sides"><span>${first}</span><time>${time}</time></div>${lines}</div></div>`;

const newsRow = ({ who, kind, title, repo, age }, isNew) =>
  row(
    SYMBOLS[kind],
    `<b>${who}</b> ${ACTIONS[kind]}`,
    ago(age),
    `<p>${title}</p><small>${repo}</small>`,
    isNew ? 'new' : '',
  );

const finishedRow = (result, repo, branch, time) =>
  row(
    SYMBOLS[result],
    `<b>${repo}</b>`,
    time,
    `<p>${branch}</p><small>${result === 'passed' ? 'Passou' : 'Falhou'} · CI · ubuntu-latest</small>`,
  );

function runRow({ state, done, step, time }) {
  const arc = (from, to, extra) =>
    `<circle cx="12" cy="12" r="9" pathLength="100" stroke-width="3.2" transform="rotate(-90 12 12)"` +
    ` stroke-dasharray="${(to - from) * 100} 100" stroke-dashoffset="${-from * 100}" ${extra}/>`;
  const share = done / STEPS.length;
  // The current step stops short of the end: a closed ring means it is over.
  const current = Math.min(0.94, share + 1 / STEPS.length);
  const ring = drawn('run', arc(0, 1, 'opacity=".25"') + arc(share, current, 'class="breathe"') + (done ? arc(0, share, '') : ''));
  const running = state === 'running';
  const progress = running
    ? `<span class="count">${done} de ${STEPS.length} etapas</span></div><div class="track"><i style="width:${share * 100}%"></i></div>`
    : '</div>';
  return row(
    running ? ring : SYMBOLS.queued,
    '<b>aurora-web</b>',
    time,
    `<p>feat/carrinho</p><div class="sides"><b>${step}</b>${progress}<small>CI${running ? ' · ubuntu-latest' : ''}</small>`,
    'job',
  );
}

function panel(parts, isNew) {
  const now = situation();
  const active = parts.includes('run') && (now.state === 'queued' || now.state === 'running');
  const ended = parts.includes('run') && (now.state === 'passed' || now.state === 'failed');
  const title = !active ? 'Nada rodando' : now.state === 'queued' ? '1 na fila' : '1 rodando';
  const section = (name, rows) => `<small class="title">${name}</small>${rows}`;
  return (
    `<div class="top"><svg viewBox="0 0 100 100" aria-hidden="true">${face()}</svg><div><b>${title}</b>` +
    `<small>Lido às ${clock()}</small></div></div>` +
    (parts.includes('team') ? section('Equipe', news.map((item, i) => newsRow(item, isNew && !i)).join('')) : '') +
    (active ? section('Rodando e na fila', runRow(now)) : '') +
    section(
      'Últimas terminadas',
      (ended ? finishedRow(now.state, 'aurora-web', 'feat/carrinho', `${now.time}, agora`) : '') +
        finishedRow('passed', 'aurora-api', 'main', '3 min 40 s, há 21 min') +
        (parts === 'run' ? finishedRow('failed', 'aurora-docs', 'fix/link', '1 min 12 s, há 42 min') : ''),
    ) +
    '<div class="foot"><span>Atualizar</span><span>Ajustes</span><span>Sair</span></div>'
  );
}

const shownPanels = new WeakMap();
function paintPanels(isNew = false) {
  for (const place of all('[data-panel]')) {
    const html = panel(place.dataset.panel, isNew);
    if (shownPanels.get(place) === html) continue;
    shownPanels.set(place, html);
    place.innerHTML = html;
  }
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

function liveScene() {
  const { state, done } = situation();
  const mark = state === 'idle' && lastFailed ? 'failed' : null;
  if (state === 'idle') return { runs: [], mark };
  const run = { id: 'run', done: done / STEPS.length, step: 0 };
  if (state === 'queued') run.queued = true;
  else if (state === 'running') run.step = 1 / STEPS.length;
  else run.end = state;
  return { runs: [run], mark };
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

let lastFrame = 0;
function tick(ms) {
  if (!calm.matches && inSight.size && ms - lastFrame > 1000 / 31) {
    lastFrame = ms;
    paintIcons();
  }
  requestAnimationFrame(tick);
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

// The run: the timeline, its controls and the notice at the end.

const stretch = (i) => (i === 0 ? [0, QUEUE] : i <= STEPS.length ? [QUEUE + STEP * (i - 1), STEP] : [92, 8]);
const COLORS = { passed: 'var(--good)', failed: 'var(--bad)' };
let before = '';
let noticeTimer = 0;

function paintRun() {
  const { state, step, time } = situation();
  $('step').textContent = step;
  $('time').textContent = time;
  $('moment').value = moment;
  $('moment').setAttribute('aria-valuetext', step);
  [...$('stretches').children].forEach(({ firstChild: bar }, i) => {
    const [start, length] = stretch(i);
    const reached = state === 'failed' ? end() : moment;
    bar.style.width = `${Math.min(1, Math.max(0, (reached - start) / length)) * 100}%`;
    const isCulprit = state !== 'failed' || i === FAILED_STEP + 1;
    bar.style.background = i === 0 ? 'var(--wait)' : isCulprit ? (COLORS[state] ?? '') : '';
  });
  $('play').textContent = playing ? 'Pausar' : 'Tocar';
  $('passes').setAttribute('aria-pressed', !fails);
  $('fails').setAttribute('aria-pressed', fails);

  const isOver = state === 'passed' || state === 'failed';
  if (isOver) lastFailed = fails;
  if (isOver && before === 'running' && playing) {
    $('ended-title').textContent = `aurora-web: ${fails ? 'falhou' : 'passou'} em ${time}`;
    $('ended').classList.add('in-sight');
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => $('ended').classList.remove('in-sight'), 3600);
  }
  before = state;
  paintPanels();
  if (calm.matches) paintIcons();
}

let rest = 0;
function advance() {
  if (!playing || document.hidden) return;
  // A pause to see the result, and another one with nothing running.
  if (moment >= end() || moment === 0) {
    if (++rest < (moment ? 27 : 14)) return;
    if (moment) fails = !fails;
  }
  const isBack = rest && moment;
  rest = 0;
  moment = isBack ? 0 : moment + 1;
  paintRun();
}

$('moment').oninput = ({ target }) => {
  playing = false;
  moment = Number(target.value);
  paintRun();
};
$('play').onclick = () => {
  playing = !playing;
  if (playing && moment >= end()) moment = 0;
  paintRun();
};
const choose = (value) => () => {
  if (moment >= QUEUE + STEP * FAILED_STEP) moment = 58;
  fails = value;
  paintRun();
};
$('passes').onclick = choose(false);
$('fails').onclick = choose(true);

// The song: the drawing follows the clock of the sound. Without sound, the clock of the page.

const words = [...$('song').children];
let turn = 0;
let audio;
let recording;
let source;
let volume;
const isLoud = () => $('sound').getAttribute('aria-pressed') === 'true';
const within = (promise, ms) => Promise.race([promise, new Promise((_, no) => setTimeout(no, ms))]);

function show(p, isLit) {
  $('face').firstElementChild.innerHTML = face(p);
  $('glyph').innerHTML = glyph(p);
  words.forEach((word, i) => word.classList.toggle('on', isLit(i)));
}
const draw = (t) =>
  show(t <= 0 || t >= LENGTH ? REST : pose(t), (i) => {
    const since = t - SING - NOTES[i][0];
    return since > -0.02 && since < NOTES[i][1] + 0.05;
  });

function hush() {
  if (!source) return;
  // A short fade: stopping at once would click.
  volume.gain.setValueAtTime(1, audio.currentTime);
  volume.gain.linearRampToValueAtTime(0, audio.currentTime + 0.03);
  source.stop(audio.currentTime + 0.04);
  source = undefined;
}

/** Starts the song and returns its clock. The file is only downloaded the first time. */
async function play(isCurrent) {
  audio ??= new AudioContext();
  if (audio.state !== 'running') await within(audio.resume(), 400);
  recording ??= await within(
    fetch('/song.wav')
      .then((answer) => answer.arrayBuffer())
      .then((data) => audio.decodeAudioData(data)),
    1500,
  );
  if (!isCurrent() || !isLoud()) return null;
  source = audio.createBufferSource();
  source.buffer = recording;
  volume = audio.createGain();
  source.connect(volume).connect(audio.destination);
  const start = audio.currentTime + 0.03;
  source.start(start);
  return () => audio.currentTime - start - (audio.outputLatency || 0);
}

async function sing({ silent = false, onStart } = {}) {
  const mine = ++turn;
  const isCurrent = () => mine === turn;
  hush();
  $('news').classList.remove('in-sight');
  let clock = null;
  // Without the sound the bird sings all the same, only silently.
  if (!silent && isLoud()) clock = await play(isCurrent).catch(() => null);
  if (!isCurrent()) return;
  onStart?.();

  const finish = () => {
    if (!isCurrent()) return;
    draw(0);
    setTimeout(() => isCurrent() && $('news').classList.remove('in-sight'), 1600);
  };
  if (calm.matches) {
    show({ turn: 1, open: 1, nod: 0.6, crest: 1, roll: 0, blink: 0 }, () => true);
    setTimeout(finish, LENGTH * 1000);
    return;
  }
  let start = seconds();
  const frame = () => {
    if (!isCurrent()) return;
    const wall = seconds() - start;
    let t = clock ? Math.max(0, clock()) : wall;
    if (clock && t === 0 && wall > 0.6) {
      // The sound didn't move, as may happen when a call takes over: go on without it.
      clock = null;
      start = seconds();
    }
    if (t >= LENGTH || wall > LENGTH + 1) return finish();
    draw(t);
    requestAnimationFrame(frame);
  };
  frame();
}

function arrive(silent) {
  const item = { ...COMING[arrived++ % COMING.length], age: 0 };
  news = [item, ...news.map((old) => ({ ...old, age: old.age + 2 }))].slice(0, 4);
  paintPanels(true);
  sing({
    silent,
    onStart() {
      $('news-title').textContent = `${item.who} ${ACTIONS[item.kind]}`;
      $('news-body').textContent = `${item.title} · ${item.repo}`;
      $('news').classList.add('in-sight');
    },
  });
}

// Once, without a sound, for who is still at the top of the page.
const greeting = calm.matches ? 0 : setTimeout(() => !document.hidden && scrollY < 300 && arrive(true), 1800);
$('push').onclick = () => {
  clearTimeout(greeting);
  arrive(false);
};
$('face').onclick = () => {
  clearTimeout(greeting);
  sing();
};
$('sound').onclick = () => {
  $('sound').setAttribute('aria-pressed', !isLoud());
  if (!isLoud()) hush();
};

// The rest of the page.

function clock() {
  return new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
}
const paintClocks = () => all('[data-clock]').forEach((place) => (place.textContent = clock()));

const tray = $('tray');
function openPanel(isOpen) {
  $('drop').hidden = !isOpen;
  tray.setAttribute('aria-expanded', isOpen);
}
tray.onclick = () => openPanel($('drop').hidden);
document.addEventListener('click', ({ target }) => !target.closest('#drop, #tray') && openPanel(false));
document.addEventListener('keydown', ({ key }) => {
  if (key !== 'Escape' || $('drop').hidden) return;
  openPanel(false);
  tray.focus();
});

$('copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText($('commands').textContent);
    $('copy').textContent = 'Copiado';
  } catch {
    getSelection().selectAllChildren($('commands'));
    $('copy').textContent = 'Selecionado';
  }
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

const spans = (list) => list.map((text) => `<span>${text}</span>`).join('');
$('stretches').innerHTML = spans(Array(STEPS.length + 2).fill('<i></i>'));
$('names').innerHTML = spans(['Fila', ...STEPS, 'Fim']);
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
draw(0);
paintRun();
setInterval(advance, 170);
requestAnimationFrame(tick);
