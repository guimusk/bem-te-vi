// How the Mac is and who weighs the most, in the panel: a port of LoadView.swift and Load.swift, on a made-up Mac.
import { SYMBOLS } from './symbols.js';

/** `slowed` is what is left to each one once it only gets what the others don't use. Only what a developer runs can be paused. */
const TASKS = [
  { id: 'tests', symbol: SYMBOLS.tests, name: 'Testes do aurora-web', detail: 'vitest, 6 processos', load: 34, hot: 57, slowed: 11, memory: 2.1, risk: 'O que tem tempo limite pode falhar na volta.' },
  { id: 'simulator', symbol: SYMBOLS.phone, name: 'Simulador', detail: '11 processos', load: 12, slowed: 5, memory: 3.4 },
  {
    id: 'claude', symbol: '<img src="/claude.svg" alt="" width="16" height="16" decoding="sync">', name: 'Claude Code', detail: '3 processos', load: 6, memory: 0.9,
    kept: 'Ele fica como está. O que ele abriu aparece à parte e pode ser desacelerado.',
  },
  { id: 'server', symbol: SYMBOLS.server, name: 'Servidor do aurora-web', detail: 'vite, 2 processos', load: 4, slowed: 2, memory: 0.6, risk: 'O servidor não responde enquanto isso.' },
  { id: 'terminal', symbol: SYMBOLS.terminal, name: 'Terminal', detail: '4 processos', load: 1.2, memory: 0.2, kept: 'É onde você trabalha, então fica como está.' },
];
/** The many small ones, and macOS. */
const OTHERS = 1.8;
const SYSTEM = 9;

const percent = (load) => `${Math.round(load)}%`;
const gigas = (memory) => (memory < 1 ? `${Math.round(memory * 1024)} MB` : `${memory.toFixed(1).replace('.', ',')} GB`);

/** `held` has what was asked of each one: 'slowed' or 'paused'. */
function board({ isHot, held }) {
  const tasks = TASKS.map((task) => {
    const hold = held.get(task.id);
    return { ...task, hold, load: hold === 'paused' ? 0 : hold ? task.slowed : isHot ? (task.hot ?? task.load) : task.load };
  }).sort((a, b) => b.load - a.load);
  const heaviest = tasks.find(({ hold }) => !hold);
  return { tasks, heaviest, load: tasks.reduce((all, { load }) => all + load, OTHERS + SYSTEM) };
}

const pausedIn = ({ held }) => TASKS.find(({ id }) => held.get(id) === 'paused');

/** Beside the bird, one at a time: a thermometer while the Mac is hot, or that something is paused. */
export const macSign = (mac) => (mac.isHot ? SYMBOLS.heat : pausedIn(mac) ? SYMBOLS.pause : '');

/** The same at the top of the panel. */
export const macNotices = (mac) => heatNotice(mac) + pausedNotice(mac);

function pausedNotice(mac) {
  const task = pausedIn(mac);
  if (!task) return '';
  return (
    `<div class="alert plain">${SYMBOLS.pause}<div><b>${task.name}</b><small>Pausado</small></div>` +
    `<button class="tool" type="button" data-do="slow" data-item="${task.id}" aria-label="Continuar ${task.name}">Continuar</button></div>`
  );
}

function heatNotice(mac) {
  if (!mac.isHot) return '';
  const { heaviest: top } = board(mac);
  const button = top.kept ? '' : `<button class="tool" type="button" data-do="slow" data-item="${top.id}" aria-label="Desacelerar ${top.name}">Desacelerar</button>`;
  return `<div class="alert bad">${SYMBOLS.heat}<div><b>O Mac está quente</b><small>${top.name}: ${percent(top.load)}</small></div>${button}</div>`;
}

/** In the first page of the panel. */
export function loadSection(mac) {
  const { tasks, heaviest, load } = board(mac);
  const held = pausedIn(mac) ?? tasks.find(({ hold }) => hold);
  const words = held ? `${held.name}: ${HELD[mac.held.get(held.id)].toLowerCase()}` : `${heaviest.name}: ${percent(heaviest.load)}`;
  return (
    `<small class="title">Este Mac</small><div class="this-mac"><div class="sides"><span>Processador</span><time>${percent(load)}</time></div>` +
    `<i class="tank"><i style="width:${load}%"></i></i><small>${words} · calor ${mac.isHot ? 'quente' : 'normal'}</small></div>` +
    `<button class="go" type="button" data-do="load">Quem pesa${SYMBOLS.chevron}</button>`
  );
}

const HELD = { slowed: 'Desacelerado', paused: 'Pausado' };
const line = ({ symbol, name, detail, hold, number }) =>
  `${symbol}<div><p>${name}</p><small>${hold ? `${hold === 'paused' ? SYMBOLS.pause : SYMBOLS.tortoise}${HELD[hold]} · ` : ''}${detail}</small></div><b>${number}</b>`;

const tool = (action, { id }, words) => `<button class="tool${action === 'pause' ? ' strong' : ''}" type="button" data-do="${action}" data-item="${id}">${words}</button>`;

/** What can be done about a task. Pausing asks first, in the same place. */
function tools(task, isAsking) {
  if (task.kept) return '';
  if (task.hold === 'paused') return tool('slow', task, `${SYMBOLS.play}Continuar`);
  if (isAsking) return tool('pause', task, `${SYMBOLS.pause}Pausar agora`) + tool('ask', task, 'Cancelar');
  const slow = tool('slow', task, task.hold ? `${SYMBOLS.hare}Voltar ao normal` : `${SYMBOLS.tortoise}Desacelerar`);
  return slow + (task.risk ? tool('ask', task, `${SYMBOLS.pause}Pausar…`) : '');
}

function about(task, isAsking) {
  if (task.kept) return task.kept;
  if (task.hold === 'paused') return 'Parado, mas ainda na memória. Continua de onde estava quando você quiser ou ao fechar o Bem-te-vi.';
  if (isAsking) return `Para na hora, até você continuar. ${task.risk} A aba do terminal dele espera junto.`;
  return task.hold
    ? 'Continua trabalhando, só com o que os outros não usam. Volta ao normal quando você quiser ou ao fechar o Bem-te-vi.'
    : 'Desacelerar deixa a vez para os outros. Nada se perde: ele só demora mais.';
}

function row(task, { byMemory, isOpen, isAsking }) {
  const [number, other] = byMemory ? [gigas(task.memory), percent(task.load)] : [percent(task.load), gigas(task.memory)];
  const buttons = tools(task, isAsking);
  return (
    `<div class="item weight"><button class="line" type="button" data-row="${task.id}" aria-expanded="${isOpen}">` +
    `${line({ ...task, detail: `${task.detail} · ${other}`, number })}${SYMBOLS.chevron}</button>` +
    `<div class="more"><div><div class="fact"><p class="quiet">${about(task, isAsking)}</p>${buttons && `<div class="tools">${buttons}</div>`}</div></div></div></div>`
  );
}

/** The page behind it: the three numbers, and each task with what can be done about it. */
export function loadPage(mac, open) {
  const { tasks, load } = board(mac);
  const { byMemory } = mac;
  const rest = tasks.filter(({ hold }) => !hold);
  const held = (kind) => tasks.filter(({ hold }) => hold === kind);
  if (byMemory) rest.sort((a, b) => b.memory - a.memory);
  const number = (name, value, tone = '') => `<li><small>${name}</small><b class="${tone}">${value}</b></li>`;
  const choice = (id, name) => `<button type="button" data-do="order" data-item="${id}" aria-pressed="${(id === 'memory') === byMemory}">${name}</button>`;
  const plain = (it) => `<div class="line weight">${line(it)}</div>`;
  return (
    `<div class="parts"><ul class="gauges">${number('Processador', percent(load))}${number('Memória', 'Folgada')}${number('Calor', mac.isHot ? 'Quente' : 'Normal', mac.isHot ? 'bad' : '')}</ul>` +
    `<div><div class="who"><small class="title">Quem pesa</small><div role="group" aria-label="Ordem">${choice('load', 'Processador')}${choice('memory', 'Memória')}</div></div>` +
    // What was paused or slowed down stays at the top, so nobody forgets it.
    [...held('paused'), ...held('slowed'), ...rest]
      .map((task) => row(task, { byMemory, isOpen: open === task.id, isAsking: mac.asking === task.id }))
      .join('') +
    plain({ symbol: SYMBOLS.more, name: 'Outros 14 programas', detail: 'Pesam pouco', number: percent(OTHERS) }) +
    plain({ symbol: SYMBOLS.apple, name: 'macOS', detail: 'Sistema e serviços. O app nunca mexe neles.', number: percent(SYSTEM) }) +
    '<small class="foot-note">Atualiza só com o painel aberto.</small></div></div>'
  );
}
