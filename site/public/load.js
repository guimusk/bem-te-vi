// How the Mac is and who weighs the most, in the panel: a port of LoadView.swift and Load.swift, on a made-up Mac.
import { SYMBOLS } from './symbols.js';

/** `slowed` is what is left to each one once it only gets what the others don't use. */
const TASKS = [
  { id: 'tests', symbol: SYMBOLS.tests, name: 'Testes do aurora-web', detail: 'vitest, 6 processos', load: 34, hot: 57, slowed: 11, memory: 2.1 },
  { id: 'simulator', symbol: SYMBOLS.phone, name: 'Simulador', detail: '11 processos', load: 12, slowed: 5, memory: 3.4 },
  {
    id: 'claude', symbol: '<img src="/claude.svg" alt="" width="16" height="16" decoding="sync">', name: 'Claude Code', detail: '3 processos', load: 6, memory: 0.9,
    kept: 'Ele fica como está. O que ele abriu aparece à parte e pode ser desacelerado.',
  },
  { id: 'server', symbol: SYMBOLS.server, name: 'Servidor do aurora-web', detail: 'vite, 2 processos', load: 4, slowed: 2, memory: 0.6 },
  { id: 'terminal', symbol: SYMBOLS.terminal, name: 'Terminal', detail: '4 processos', load: 1.2, memory: 0.2, kept: 'É onde você trabalha, então fica como está.' },
];
/** The many small ones, and macOS. */
const OTHERS = 1.8;
const SYSTEM = 9;

const percent = (load) => `${Math.round(load)}%`;
const gigas = (memory) => (memory < 1 ? `${Math.round(memory * 1024)} MB` : `${memory.toFixed(1).replace('.', ',')} GB`);

function board({ isHot, slowed }) {
  const tasks = TASKS.map((task) => {
    const isSlowed = slowed.has(task.id);
    return { ...task, isSlowed, load: isSlowed ? task.slowed : isHot ? (task.hot ?? task.load) : task.load };
  }).sort((a, b) => b.load - a.load);
  const heaviest = tasks.find((task) => !task.isSlowed);
  return { tasks, heaviest, load: tasks.reduce((all, { load }) => all + load, OTHERS + SYSTEM) };
}

/** A thermometer beside the bird, only while the Mac is hot. */
export const heatSign = (isHot) => (isHot ? SYMBOLS.heat : '');

/** The same at the top of the panel. */
export function heatNotice(mac) {
  if (!mac.isHot) return '';
  const { heaviest: top } = board(mac);
  const button = top.kept ? '' : `<button class="tool" type="button" data-do="slow" data-item="${top.id}" aria-label="Desacelerar ${top.name}">Desacelerar</button>`;
  return `<div class="alert bad">${SYMBOLS.heat}<div><b>O Mac está quente</b><small>${top.name}: ${percent(top.load)}</small></div>${button}</div>`;
}

/** In the first page of the panel. */
export function loadSection(mac) {
  const { tasks, heaviest, load } = board(mac);
  const slowed = tasks.find(({ isSlowed }) => isSlowed);
  const words = slowed ? `${slowed.name}: desacelerado` : `${heaviest.name}: ${percent(heaviest.load)}`;
  return (
    `<small class="title">Este Mac</small><div class="this-mac"><div class="sides"><span>Processador</span><time>${percent(load)}</time></div>` +
    `<i class="tank"><i style="width:${load}%"></i></i><small>${words} · calor ${mac.isHot ? 'quente' : 'normal'}</small></div>` +
    `<button class="go" type="button" data-do="load">Quem pesa${SYMBOLS.chevron}</button>`
  );
}

const line = ({ symbol, name, detail, isSlowed, number }) =>
  `${symbol}<div><p>${name}</p><small>${isSlowed ? `${SYMBOLS.tortoise}Desacelerado · ` : ''}${detail}</small></div><b>${number}</b>`;

function row(task, { byMemory, isOpen }) {
  const [number, other] = byMemory ? [gigas(task.memory), percent(task.load)] : [percent(task.load), gigas(task.memory)];
  const about = task.isSlowed
    ? 'Continua trabalhando, só com o que os outros não usam. Volta ao normal quando você quiser ou ao fechar o Bem-te-vi.'
    : (task.kept ?? 'Desacelerar deixa a vez para os outros. Nada se perde: ele só demora mais.');
  const button = task.kept
    ? ''
    : `<div class="tools"><button class="tool" type="button" data-do="slow" data-item="${task.id}">${task.isSlowed ? `${SYMBOLS.hare}Voltar ao normal` : `${SYMBOLS.tortoise}Desacelerar`}</button></div>`;
  return (
    `<div class="item weight"><button class="line" type="button" data-row="${task.id}" aria-expanded="${isOpen}">` +
    `${line({ ...task, detail: `${task.detail} · ${other}`, number })}${SYMBOLS.chevron}</button>` +
    `<div class="more"><div><div class="fact"><p class="quiet">${about}</p>${button}</div></div></div></div>`
  );
}

/** The page behind it: the three numbers, and each task with what can be done about it. */
export function loadPage(mac, open) {
  const { tasks, load } = board(mac);
  const { byMemory } = mac;
  const rest = tasks.filter(({ isSlowed }) => !isSlowed);
  if (byMemory) rest.sort((a, b) => b.memory - a.memory);
  const number = (name, value, tone = '') => `<li><small>${name}</small><b class="${tone}">${value}</b></li>`;
  const choice = (id, name) => `<button type="button" data-do="order" data-item="${id}" aria-pressed="${(id === 'memory') === byMemory}">${name}</button>`;
  const plain = (it) => `<div class="line weight">${line(it)}</div>`;
  return (
    `<div class="parts"><ul class="gauges">${number('Processador', percent(load))}${number('Memória', 'Folgada')}${number('Calor', mac.isHot ? 'Quente' : 'Normal', mac.isHot ? 'bad' : '')}</ul>` +
    `<div><div class="who"><small class="title">Quem pesa</small><div role="group" aria-label="Ordem">${choice('load', 'Processador')}${choice('memory', 'Memória')}</div></div>` +
    // What was slowed down stays at the top, so nobody forgets it.
    [...tasks.filter(({ isSlowed }) => isSlowed), ...rest].map((task) => row(task, { byMemory, isOpen: open === task.id })).join('') +
    plain({ symbol: SYMBOLS.more, name: 'Outros 14 programas', detail: 'Pesam pouco', number: percent(OTHERS) }) +
    plain({ symbol: SYMBOLS.apple, name: 'macOS', detail: 'Sistema e serviços. O app nunca mexe neles.', number: percent(SYSTEM) }) +
    '<small class="foot-note">Atualiza só com o painel aberto.</small></div></div>'
  );
}
