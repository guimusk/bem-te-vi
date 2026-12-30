// The app's panel, working: rows open in place, a pull request can be copied, projects picked, and it reads again.
// The same words and rules as the app's PanelView.swift, on made-up people and projects.
import { REST, face } from './bird.js';
import { STEPS, run as pageRun } from './run.js';

// Icons in the spirit of the system symbols the app uses.

const drawn = (color, inner, width = 2) =>
  `<svg class="${color}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${width}"` +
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
  commit: drawn('quiet', '<circle cx="12" cy="12" r="9"/><path d="M12 16.5v-9M8.5 11 12 7.5l3.5 3.5"/>'),
  passed: disc('good', 'm7.5 12.4 3 3 6-6.5'),
  failed: disc('bad', 'm8.7 8.7 6.6 6.6m0-6.6-6.6 6.6'),
  queued: disc('wait', 'M12 7v5l3 2'),
  running: drawn('run', '<circle cx="12" cy="12" r="9" stroke-dasharray="3 4"/>', 2.6),
  chevron: drawn('chevron', '<path d="m8 4 8 8-8 8"/>', 3.4),
  copy: drawn(
    '',
    '<rect x="9" y="9" width="11" height="11" rx="2.5"/>' +
      '<path d="M5.5 15A1.5 1.5 0 0 1 4 13.5v-8A1.5 1.5 0 0 1 5.5 4h8A1.5 1.5 0 0 1 15 5.5"/>',
  ),
  done: drawn('', '<path d="m5 12.5 4.5 4.5L19 7.5" pathLength="1"/>', 2.6),
  again: drawn('', '<path d="M20 12a8 8 0 1 1-2.5-5.8M20 3.5v4.5h-4.5"/>'),
  folder: drawn('', '<path d="M3 7.5a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'),
  bars: drawn('', '<path d="M4 20h16M7 16.5v-5M12 16.5v-11M17 16.5v-7.5"/>'),
  sliders: drawn('', '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>'),
  ring:
    '<svg class="run" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.2" stroke-linecap="round" aria-hidden="true">' +
    '<circle cx="12" cy="12" r="9" opacity=".25"/><circle data-ring cx="12" cy="12" r="9" pathLength="100" transform="rotate(-90 12 12)"/></svg>',
  translate: drawn('quiet', '<path d="M3 6h11M8.5 3.500V6M12 6c-1 4.500-4 7.500-8 9M5.500 9c1.200 2.600 3.500 4.600 6.500 5.600M12.500 21l4.300-10 4.200 10M14 17.700h5.600"/>'),
  // GitHub's own mark, untouched, from its Octicons.
  github: '<svg class="mark" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><path d="M6.766 11.328c-2.063-.25-3.516-1.734-3.516-3.656 0-.781.281-1.625.75-2.188-.203-.515-.172-1.609.063-2.062.625-.078 1.468.25 1.968.703.594-.187 1.219-.281 1.985-.281.765 0 1.39.094 1.953.265.484-.437 1.344-.765 1.969-.687.218.422.25 1.515.046 2.047.5.593.766 1.39.766 2.203 0 1.922-1.453 3.375-3.547 3.64.531.344.89 1.094.89 1.954v1.625c0 .468.391.734.86.547C13.781 14.359 16 11.53 16 8.03 16 3.61 12.406 0 7.984 0 3.563 0 0 3.61 0 8.031a7.88 7.88 0 0 0 5.172 7.422c.422.156.828-.125.828-.547v-1.25c-.219.094-.5.156-.75.156-1.031 0-1.64-.562-2.078-1.609-.172-.422-.36-.672-.719-.719-.187-.015-.25-.093-.25-.187 0-.188.313-.328.625-.328.453 0 .844.281 1.25.86.313.452.64.655 1.031.655s.641-.14 1-.5c.266-.265.47-.5.657-.656"/></svg>',
};

const ACTIONS = { commit: 'subiu commit', pull: 'abriu um PR', merge: 'fez merge' };
const PROJECTS = ['aurora-web', 'aurora-api', 'aurora-ios', 'aurora-docs'];
const followed = new Set(PROJECTS);
/** As many as the app shows. */
const SHOWN = 4;

const NEWS = [
  {
    id: 'n1', number: 128, who: 'joao', kind: 'pull', title: 'Limite de tentativas no login', repo: 'aurora-api', age: 9,
    facts: 'Aberto · feat/limite-no-login → main', text: 'Depois de cinco senhas erradas, pede para esperar um minuto.', commits: 3,
    files: [['src/login/limite.ts', 88, 3], ['tests/limite.test.ts', 54, 0]],
  },
  {
    id: 'n2', who: 'gabriel', kind: 'commit', title: 'feat(idiomas): trocar de idioma sem reiniciar', repo: 'aurora-ios', age: 18,
    facts: 'feat/idiomas', text: 'A tela muda na hora, sem fechar o app.',
    english: ['feat(idiomas): switch languages without a restart', 'The screen changes at once, without closing the app.'],
    files: [['App/Idioma.swift', 41, 12], ['App/Ajustes.swift', 9, 6]],
  },
  {
    id: 'n3', who: 'davi', kind: 'commit', title: 'Corrige link quebrado no guia', repo: 'aurora-docs', age: 42,
    facts: 'fix/link', files: [['guia/primeiros-passos.md', 1, 1]],
  },
  {
    id: 'n4', number: 209, who: 'lia', kind: 'pull', title: 'Botão de compra no celular', repo: 'aurora-web', age: 58,
    facts: 'Aberto · fix/botao-de-compra → main', text: 'Ele ficava atrás do teclado.', commits: 1,
    files: [['src/compra/botao.css', 12, 4]],
  },
];
/** The one in the section about the translation. */
const TRANSLATED = {
  id: 'en', number: 128, who: 'joao', kind: 'merge', title: 'fix(login): pedir para esperar depois de cinco tentativas (#128)', repo: 'aurora-api', age: 6,
  facts: 'Com merge · fix/login → main', text: 'Uma senha errada podia ser testada para sempre. Depois da quinta vez, o login agora pede para esperar um minuto.', commits: 3,
  english: [
    'fix(login): ask to wait after five attempts (#128)',
    'A wrong password could be tried forever. After the fifth time, the login now asks to wait for a minute.',
  ],
  files: [['src/login/limite.ts', 88, 3], ['src/login/tela.tsx', 14, 11], ['tests/limite.test.ts', 54, 0]],
};
const COMING = [
  {
    who: 'gabriel', kind: 'commit', title: 'Animação ao abrir o menu', repo: 'aurora-ios', facts: 'feat/menu',
    text: 'O menu cresce a partir do botão tocado.', files: [['App/Menu.swift', 63, 18]],
  },
  {
    number: 37, who: 'davi', kind: 'pull', title: 'Guia de primeiros passos', repo: 'aurora-docs',
    facts: 'Aberto · docs/guia → main', text: 'Do zero à primeira execução, em cinco minutos.', commits: 2,
    files: [['guia/comece-aqui.md', 120, 0]],
  },
  {
    number: 214, who: 'lia', kind: 'merge', title: 'Carrinho lembra os itens ao voltar', repo: 'aurora-web',
    facts: 'Com merge · feat/carrinho → main', text: 'Quem fecha a página e volta mais tarde encontra o carrinho como deixou.', commits: 3,
    files: [['src/carrinho/guardar.ts', 96, 4], ['src/carrinho/lista.tsx', 38, 21], ['tests/carrinho.test.ts', 57, 0]],
  },
  {
    number: 128, who: 'joao', kind: 'merge', title: 'Limite de tentativas no login', repo: 'aurora-api',
    facts: 'Com merge · feat/limite-no-login → main', text: 'Depois de cinco senhas erradas, pede para esperar um minuto.', commits: 3,
    files: [['src/login/limite.ts', 88, 3], ['tests/limite.test.ts', 54, 0]],
  },
];
const FINISHED = [
  {
    id: 'f1', result: 'passed', repo: 'aurora-api', branch: 'main', time: '3 min 40 s, há 21 min',
    jobs: [['passed', 'Formato e tipos', '48 s'], ['passed', 'Testes', '2 min 52 s']],
  },
  {
    id: 'f2', result: 'failed', repo: 'aurora-docs', branch: 'fix/link', time: '1 min 12 s, há 42 min',
    jobs: [['passed', 'Formato', '9 s'], ['failed', 'Links', '1 min 3 s', 'Parou em: Conferir endereços']],
  },
];

/** What a panel shows about the team. The panels share one list, but for the opening, which tells its own story. */
export const makeNews = (list) => ({ list, arrived: 0 });
const shared = makeNews(NEWS);

/** Something a teammate has just done. It goes to the top of the list. */
export function addNews(news = shared, coming = COMING[news.arrived % COMING.length]) {
  const item = { ...coming, id: `c${news.arrived++}`, age: 0, isNew: true };
  news.list = [item, ...news.list.map((old) => ({ ...old, age: old.age + 2, isNew: false }))].slice(0, 12);
  paintPanels();
  return item;
}

/** The pull request of the opening arrives while somebody watches; the others were already there. */
export const [ARRIVING, ...EARLIER] = NEWS;

// What goes to the clipboard: the same as Clip.swift.

const total = ({ files }, i) => files.reduce((sum, file) => sum + file[i], 0);
const count = (n, one, many) => `${n} ${n === 1 ? one : many}`;
const link = ({ repo, number }) => `https://github.com/aurora/${repo}/pull/${number}`;
const note = (item) => {
  const did = item.kind === 'merge' ? 'fez merge' : 'abriu';
  const size = `+${total(item, 1)} −${total(item, 2)} em ${count(item.files.length, 'arquivo', 'arquivos')}`;
  // What was written, not its translation.
  const [title, text] = item.english ?? [item.title, item.text];
  return [title, `${item.who} ${did} em ${item.repo}, ${size}`, text, link(item)].join('\n');
};

/** Copies a text, also where the page has no permission to the clipboard. */
export async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    const focused = document.activeElement;
    const area = Object.assign(document.createElement('textarea'), { value: text, readOnly: true, className: 'off-screen' });
    document.body.append(area);
    area.select();
    const isDone = document.execCommand('copy');
    area.remove();
    focused?.focus({ preventScroll: true });
    return isDone;
  }
}

// The panel's pages, as text.

export const clock = () => new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
let lastRead = clock();
const ago = (minutes) => (minutes < 1 ? 'agora' : `há ${minutes} min`);
const sides = (left, right) => `<div class="sides"><span>${left}</span><time>${right}</time></div>`;

const copyButton = (id, isDone) =>
  `<button class="tool copy ${isDone ? 'done' : ''}" type="button" data-do="copy" data-item="${id}" title="Copia o título, o resumo e o link. Com ⌥, só o link">` +
  `<span class="swap">${SYMBOLS.copy}${SYMBOLS.done}</span><span class="swap"><span>Copiar</span><span>Só o link</span><span>Copiado</span></span></button>`;

/** A row that opens in place, with its details and what can be done from there. */
function row(place, { id, symbol, body, details, extra = '', canCopy = false }) {
  const isOpen = place.open === id;
  return (
    `<div class="item ${extra}"><button class="line" type="button" data-row="${id}" aria-expanded="${isOpen}">${symbol}<div>${body}</div>${SYMBOLS.chevron}</button>` +
    `<div class="more"><div><div class="fact">${details}<div class="tools"><button class="tool" type="button" data-do="github" data-item="${id}">${SYMBOLS.github}Abrir no GitHub</button>` +
    `${canCopy ? copyButton(id, place.copied === id) : ''}</div></div></div></div></div>`
  );
}

/** Five squares split by how much was added and removed: the same as ChangeSquares, in Details.swift. */
function squares(added, removed) {
  const filled = Math.min(5, added + removed);
  let green = Math.round((filled * added) / (added + removed || 1));
  if (added) green = Math.max(1, green);
  if (removed) green = Math.min(filled - 1, green);
  return `<i class="squares" aria-hidden="true">${[0, 1, 2, 3, 4].map((i) => `<i class="${i < green ? 'plus' : i < filled ? 'minus' : ''}"></i>`).join('')}</i>`;
}
const change = (added, removed) => `<em class="change">+${added} <span>−${removed}</span>${squares(added, removed)}</em>`;

/** A text and its original. Only an open item is translated, and it says so. */
const both = (text, english) => (english ? `<span class="pt">${text}</span><span class="en" lang="en">${english}</span>` : text);
const originals = new Set();
const translation = ({ id, english }) =>
  english
    ? `<p class="translation">${SYMBOLS.translate}<span class="pt">Traduzido do inglês pelo Mac</span><span class="en">Texto original, em inglês</span>` +
      `<button type="button" data-do="original" data-item="${id}"><span class="pt">Ver original</span><span class="en">Ver tradução</span></button></p>`
    : '';

const newsRow = (place, item) => {
  const files = item.files.map(([name, added, removed]) => `<li><span>${name}</span>${change(added, removed)}</li>`);
  const [title, text] = item.english ?? [];
  const size = [item.commits && count(item.commits, 'commit', 'commits'), count(item.files.length, 'arquivo', 'arquivos')];
  return row(place, {
    id: item.id,
    symbol: SYMBOLS[item.kind],
    body: `${sides(`<b>${item.who}</b> ${ACTIONS[item.kind]}`, ago(item.age))}<p>${both(item.title, title)}</p><small>${item.repo}</small>`,
    details:
      `<p class="quiet">${item.facts}</p>${item.text ? `<p>${both(item.text, text)}</p>` : ''}${translation(item)}<ul>${files.join('')}</ul>` +
      `<p class="all quiet">${size.filter(Boolean).join(', ')}${change(total(item, 1), total(item, 2))}</p>`,
    extra: `${item.isNew ? 'new' : ''} ${originals.has(item.id) ? 'original' : ''}`,
    canCopy: Boolean(item.number),
  });
};

const jobs = (list) =>
  `<ul>${list
    .map(([state, name, time, why]) => `<li>${SYMBOLS[state]}<span>${name}${why ? `<br><em class="bad">${why}</em>` : ''}</span><em class="quiet">${time}</em></li>`)
    .join('')}</ul>`;

/** The steps of the run the page follows. The first one is the queue, which is no step for the app. */
function steps(run) {
  const { state, step } = run.now;
  return STEPS.slice(1).map(([name], before) => {
    const i = before + 1;
    const isOver = step > i || state === 'passed';
    const now = isOver ? 'passed' : step < i ? 'queued' : state === 'failed' ? 'failed' : 'running';
    return [now, name, step >= i ? `<span data-took="${i}">${run.took(i)}</span>` : ''];
  });
}

function liveRow(place) {
  const { now } = place.run;
  const isRunning = now.state === 'running';
  const progress = isRunning
    ? `<span class="count">${now.step - 1} de ${STEPS.length - 1} etapas</span></div><div class="track"><i data-track></i></div>`
    : '</div>';
  return row(place, {
    id: 'live',
    symbol: isRunning ? SYMBOLS.ring : SYMBOLS.queued,
    body:
      `${sides('<b>aurora-web</b>', `<span data-time>${now.time}</span>`)}<p>feat/carrinho</p><div class="sides step"><b>${now.title}</b>${progress}` +
      `<small>CI${isRunning ? ' · ubuntu-latest' : ''}</small>`,
    details: `<p>Carrinho lembra os itens ao voltar</p>${jobs(steps(place.run))}`,
    extra: 'job',
  });
}

const finishedRow = (place, { id, result, repo, branch, time, jobs: list }) =>
  row(place, {
    id,
    symbol: SYMBOLS[result],
    body: `${sides(`<b>${repo}</b>`, time)}<p>${branch}</p><small>${result === 'passed' ? 'Passou' : 'Falhou'} · CI · ubuntu-latest</small>`,
    details: jobs(list),
  });

function home(place) {
  if (place.parts === 'english') return `<small class="title">Equipe</small>${newsRow(place, TRANSLATED)}`;
  const { now } = place.run;
  const follows = ({ repo }) => followed.has(repo);
  const hasRun = place.parts.includes('run') && followed.has('aurora-web');
  const isActive = hasRun && (now.state === 'queued' || now.state === 'running');
  const isOver = hasRun && (now.state === 'passed' || now.state === 'failed');
  const last = { id: 'live', result: now.state, repo: 'aurora-web', branch: 'feat/carrinho', time: `${now.time}, agora`, jobs: steps(place.run) };
  const finished = [...(isOver ? [last] : []), ...FINISHED.slice(0, place.parts === 'run' ? 2 : 1).filter(follows)];
  const team = place.parts.includes('team') ? place.news.list.filter(follows).slice(0, SHOWN) : [];
  const title = !followed.size ? 'Vamos começar' : !isActive ? 'Nada rodando' : now.state === 'queued' ? '1 na fila' : '1 rodando';
  const section = (name, rows) => (rows ? `<small class="title">${name}</small>${rows}` : '');
  const list = (items, draw) => items.map((item) => draw(place, item)).join('');
  return (
    `<div class="top"><svg viewBox="0 0 100 100" aria-hidden="true">${face()}</svg><div><b>${title}</b>` +
    `<small>${place.isReading ? 'Lendo o GitHub…' : `Lido às ${lastRead}`}</small></div></div>` +
    section('Equipe', list(team, newsRow)) +
    section('Rodando e na fila', isActive ? liveRow(place) : '') +
    section('Últimas terminadas', list(finished, finishedRow)) +
    `<div class="foot"><button type="button" data-do="again" class="${place.isReading ? 'turning' : ''}" title="Atualizar" aria-label="Atualizar">${SYMBOLS.again}</button>` +
    `<button type="button" data-do="projects">${SYMBOLS.folder}Projetos</button>` +
    `<button type="button" data-do="insights">${SYMBOLS.bars}Análises</button>` +
    `<button type="button" data-do="settings" title="Ajustes" aria-label="Ajustes">${SYMBOLS.sliders}</button><button type="button" data-do="quit">Sair</button></div>`
  );
}

const projects = () =>
  `<div class="head"><button type="button" data-do="back" aria-label="Voltar">${SYMBOLS.chevron}</button>Projetos</div>` +
  PROJECTS.map(
    (name) =>
      `<label class="pick"><span>${name}</span><input type="checkbox" role="switch" data-project="${name}"${followed.has(name) ? ' checked' : ''}></label>`,
  ).join('') +
  '<p class="hint">O que você desliga some da lista na hora.</p>';

const closed = () =>
  `<div class="closed"><svg viewBox="0 0 100 100" aria-hidden="true">${face({ ...REST, blink: 1 })}</svg><p>O app foi fechado.</p>` +
  '<button class="tool" type="button" data-do="home">Abrir de novo</button></div>';

const PAGES = { home, projects, closed };

// Drawing: the whole page only when something in it changes, and just the moving parts in between.

const places = [];
const watcher = new IntersectionObserver((entries) => {
  for (const { target, isIntersecting } of entries) {
    const place = places.find(({ box }) => box === target);
    place.inSight = isIntersecting;
    if (isIntersecting) paint(place);
  }
});

/** The same control, once everything around it is drawn again. */
const sameAs = ({ dataset }) => Object.entries(dataset).map(([name, value]) => `[data-${name}="${value}"]`).join('');

function paint(place) {
  const { box, run, news } = place;
  const { state, step, time } = run.now;
  const isLive = place.parts.includes('run');
  const key = JSON.stringify([place.page, place.isReading, lastRead, news.list[0].id, [...followed], isLive && [state, step]]);
  if (place.key !== key) {
    place.key = key;
    const focused = box.contains(document.activeElement) && document.activeElement;
    box.innerHTML = PAGES[place.page](place);
    // The keyboard stays where it was, or goes to the start of the new page.
    if (focused) (box.querySelector(sameAs(focused)) ?? box.querySelector('button')).focus({ preventScroll: true });
  }
  if (!isLive || place.page !== 'home') return;
  const set = (name, act) => box.querySelector(`[data-${name}]`) && act(box.querySelector(`[data-${name}]`));
  set('time', (it) => (it.textContent = time));
  set('track', (it) => (it.style.width = `${run.at}%`));
  // A closed ring means it is over: it stops a little short.
  set('ring', (it) => it.setAttribute('stroke-dasharray', `${Math.min(94, run.at)} 100`));
  set(`took="${step}"`, (it) => (it.textContent = run.took(step)));
}

export function paintPanels() {
  for (const place of places) if (place.inSight && !place.box.hidden) paint(place);
}

/** Puts a panel in a box, which says in `data-panel` what it shows. `say` tells the visitor something in passing. */
export function mountPanel(box, { open = null, onSettings, say, run = pageRun, news = shared }) {
  const place = { box, run, news, parts: box.dataset.panel, page: 'home', open, inSight: true };
  places.push(place);
  watcher.observe(box);
  paint(place);

  const openRow = (id) => {
    place.open = place.open === id ? null : id;
    for (const line of box.querySelectorAll('[data-row]')) line.setAttribute('aria-expanded', line.dataset.row === place.open);
  };
  const goTo = (page) => {
    place.page = page;
    paint(place);
    // The projects are to the right of the panel: each page comes from its own side.
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    for (const part of box.children) {
      part.animate([{ opacity: 0, translate: page === 'projects' ? '40px 0' : '-40px 0' }, {}], { duration: 280, easing: 'ease-out' });
    }
  };
  let undo = 0;
  const mark = (id) => {
    place.copied = id;
    for (const button of box.querySelectorAll('[data-do="copy"]')) button.classList.toggle('done', button.dataset.item === id);
  };
  /** Back to the first page, with everything closed and nothing copied. */
  const reset = () => {
    Object.assign(place, { page: 'home', open, copied: null, key: '' });
    paint(place);
  };
  const actions = {
    home: () => goTo('home'),
    back: () => goTo('home'),
    projects: () => goTo('projects'),
    quit: () => goTo('closed'),
    insights: () => document.querySelector('#analises').scrollIntoView(),
    settings: onSettings,
    original({ dataset: { item } }) {
      originals[originals.has(item) ? 'delete' : 'add'](item);
      for (const row of document.querySelectorAll(`[data-row="${item}"]`)) row.parentElement.classList.toggle('original', originals.has(item));
    },
    github: () => say('No app, abre a página certa no GitHub'),
    async copy({ dataset }, onlyLink, isTrusted) {
      // The hand of the opening only shows it: the visitor's clipboard stays as it was.
      if (!isTrusted) return mark(dataset.item);
      const item = [TRANSLATED, ...place.news.list].find(({ id }) => id === dataset.item);
      if (!(await copyText(onlyLink ? link(item) : note(item)))) return say('O navegador não deixou copiar');
      mark(item.id);
      say(onlyLink ? 'Só o link foi copiado' : 'Resumo e link copiados');
      clearTimeout(undo);
      undo = setTimeout(() => mark(null), 1800);
    },
    again() {
      if (place.isReading) return;
      place.isReading = true;
      paint(place);
      setTimeout(() => {
        place.isReading = false;
        lastRead = clock();
        addNews(place.news);
      }, 750);
    },
  };
  box.addEventListener('click', ({ target, altKey, isTrusted }) => {
    const button = target.closest('button');
    if (button?.dataset.row) openRow(button.dataset.row);
    else if (button) actions[button.dataset.do](button, altKey, isTrusted);
  });
  box.addEventListener('change', ({ target }) => followed[target.checked ? 'add' : 'delete'](target.dataset.project));
  return { reset };
}

// Holding Option shows what the click will do, as the Mac's own menus do.
const holdOption = (isOn) => document.documentElement.classList.toggle('option', isOn);
addEventListener('keydown', ({ key }) => key === 'Alt' && holdOption(true));
addEventListener('keyup', ({ key }) => key === 'Alt' && holdOption(false));
addEventListener('blur', () => holdOption(false));
