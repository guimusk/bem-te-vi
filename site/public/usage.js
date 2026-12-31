// Today's tokens of the coding agents and what is left of each plan, in the panel: a port of UsageView.swift, Usage.swift
// and Limits.swift, on a made-up day that ends now.
import { SYMBOLS } from './symbols.js';

const NAMES = { claude: 'Claude Code', codex: 'Codex' };
/** New tokens in the last seven hours, in thousands. */
const SPENT = { claude: [60, 210, 330, 280, 90, 260, 290], codex: [0, 40, 90, 110, 20, 70, 80] };
const PLACES = { 'aurora-web': 0.62, 'aurora-api': 0.3, 'aurora-docs': 0.08 };
/** Every answer rereads the whole conversation from the cache. */
const REREAD = 11;

const HOUR = 3_600_000;
const WEEK = 7 * 1440;
/** Each window of a plan: its length in minutes, what is left of it in hundredths, and the hours until it renews. */
const LIMITS = {
  plenty: { claude: [[300, 62, 2.1], [WEEK, 44, 80]], codex: [[WEEK, 71, 50]] },
  low: { claude: [[300, 16, 1.4], [WEEK, 38, 80]], codex: [[WEEK, 71, 50]] },
};
const LOW = 20;
const SPENT_LIMIT = 10;
/** The limit was read a few minutes ago. */
const READ = -4 / 60;

const sum = (list) => list.reduce((a, b) => a + b, 0);

/** "840", "12 mil", "1,31 mi": three digits at most. */
function short(tokens) {
  if (tokens < 1000) return `${Math.round(tokens)}`;
  if (tokens < 999_500) return `${Math.round(tokens / 1000)} mil`;
  const millions = tokens / 1e6;
  const digits = millions < 9.995 ? 2 : millions < 99.95 ? 1 : 0;
  return `${millions.toLocaleString('pt-BR', { maximumFractionDigits: digits })} mi`;
}

/** "às 15:40", "amanhã, 08:00", "terça, 08:00", so many hours from now. */
function moment(hours) {
  const now = new Date();
  const at = new Date(Math.round((now.getTime() + hours * HOUR) / 60_000) * 60_000);
  const time = at.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
  const midnight = (day) => new Date(day.getFullYear(), day.getMonth(), day.getDate()).getTime();
  const days = Math.round((midnight(at) - midnight(now)) / (24 * HOUR));
  if (days < 0) return `ontem, ${time}`;
  if (!days) return `às ${time}`;
  return days === 1 ? `amanhã, ${time}` : `${['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'][at.getDay()]}, ${time}`;
}

/** The day by hour, in the hours the app would show. */
function today() {
  const now = new Date().getHours();
  const at = (tool, hour) => (SPENT[tool][hour - now + 6] ?? 0) * 1000;
  const hours = Array.from({ length: now + 1 }, (_, hour) => ({ hour, claude: at('claude', hour), codex: at('codex', hour) }));
  const first = hours.findIndex(({ claude, codex }) => claude + codex);
  // Never so few that the chart is one wide block.
  const start = Math.max(0, Math.min(first, now - 5));
  for (let hour = now + 1; hour <= Math.min(23, start + 5); hour++) hours.push({ hour, claude: 0, codex: 0 });
  const byTool = Object.fromEntries(Object.keys(NAMES).map((tool) => [tool, sum(hours.map((it) => it[tool]))]));
  return { hours: hours.slice(start), byTool, total: sum(Object.values(byTool)) };
}

/** When it ends if the rest of the window goes like what has passed. Null when it lasts. */
function ends([minutes, left, renews]) {
  const passed = minutes / 60 - (renews - READ);
  const end = READ + (passed * left) / (100 - left);
  return passed >= minutes / 600 && end > 0 && end < renews ? end : null;
}

const mark = (tool) => `<img src="/${tool}.svg" alt="" width="16" height="16" decoding="sync">`;
const tone = (left) => (left <= SPENT_LIMIT ? 'bad' : left <= LOW ? 'wait' : '');
const ofWindow = (minutes) => (minutes === WEEK ? 'da semana' : 'das 5 horas');
const tank = (left) => `<i class="tank"><i class="${tone(left)}" style="width:${left}%"></i></i>`;

/** The lowest of all, when it is low. */
function lowest(scene) {
  const all = Object.entries(LIMITS[scene]).flatMap(([tool, windows]) => windows.map((window) => ({ tool, window })));
  const worst = all.reduce((a, b) => (b.window[1] < a.window[1] ? b : a));
  return worst.window[1] <= LOW ? worst : null;
}

/** What the menu bar says beside the bird: nothing, until a limit is near its end. */
export function limitSign(scene) {
  const low = lowest(scene);
  return low ? `<i class="ink" style="--mark:url(/${low.tool}.svg)"></i><b class="${tone(low.window[1])}">${low.window[1]}%</b>` : '';
}

/** The same at the top of the panel. */
export function limitNotice(scene) {
  const low = lowest(scene);
  if (!low) return '';
  const [minutes, left, renews] = low.window;
  return (
    `<div class="alert ${tone(left)}">${mark(low.tool)}<div><b>${NAMES[low.tool]}: resta ${left}%</b>` +
    `<small>O limite ${ofWindow(minutes)} renova ${moment(renews)}</small></div></div>`
  );
}

/** In the first page of the panel: a line for each agent, with only the window nearest to its end. */
export function usageSection(scene) {
  const { byTool } = today();
  const lines = Object.entries(NAMES).map(([tool, name]) => {
    const [minutes, left, renews] = LIMITS[scene][tool].reduce((a, b) => (b[1] < a[1] ? b : a));
    return (
      `<div class="agent">${mark(tool)}<div><div class="sides"><span>${name}</span><time>${short(byTool[tool])} tokens</time></div>${tank(left)}` +
      `<small class="sides"><span class="${tone(left)}">Resta ${left}% ${ofWindow(minutes)}</span><time>renova ${moment(renews)}</time></small></div></div>`
    );
  });
  return (
    `<small class="title">Uso de IA hoje</small>${lines.join('')}` +
    `<button class="go" type="button" data-do="usage">Por hora e por projeto${SYMBOLS.chevron}</button>`
  );
}

function group(tool, windows) {
  const lines = windows.map((window) => {
    const [minutes, left, renews] = window;
    const end = ends(window);
    return (
      `<li><div class="sides"><span>${minutes === WEEK ? 'Semana' : '5 horas'}</span><b class="${tone(left)}">resta ${left}%</b></div>${tank(left)}` +
      `<small>Renova ${moment(renews)}${end ? `. Nesse ritmo, acaba ${moment(end)}` : ''}</small></li>`
    );
  });
  return `<div class="limit"><p>${mark(tool)}<span>${NAMES[tool]}</span><small>lido ${moment(READ)}</small></p><ul>${lines.join('')}</ul></div>`;
}

/** The page behind it: every window of each agent, the day hour by hour and the projects. */
export function usagePage(scene) {
  const { hours, byTool, total } = today();
  const most = Math.max(...hours.map(({ claude, codex }) => claude + codex));
  const top = hours.find(({ claude, codex }) => claude + codex === most);
  const every = Math.ceil(hours.length / 6);
  const tell = ({ hour, claude, codex }) =>
    `Às ${hour}h: ${short(claude + codex)} (${NAMES.claude} ${short(claude)}, ${NAMES.codex} ${short(codex)})`;
  const columns = hours.map((it, i) => {
    const part = (tool) => (it[tool] ? `<i class="${tool}" style="height:${(it[tool] / most) * 100}%"></i>` : '');
    const label = i % every || (i && i === hours.length - 1) ? '' : `${it.hour}h`;
    return `<div data-tell="${tell(it)}"><div>${part('codex')}${part('claude')}</div><small>${label}</small></div>`;
  });
  const largest = Math.max(...Object.values(PLACES));
  return (
    `<div class="parts"><div>${Object.entries(LIMITS[scene]).map(([tool, windows]) => group(tool, windows)).join('')}</div>` +
    `<div><p class="sum"><b>${short(total)}</b> tokens novos hoje</p>` +
    `<p class="words" data-words>A hora mais cheia foi às ${top.hour}h, com ${short(most)}</p>` +
    `<div class="columns" role="img" aria-label="Tokens novos por hora. ${hours.map(tell).join('; ')}">${columns.join('')}</div>` +
    Object.entries(NAMES).map(([tool, name]) => `<p class="tool-key">${mark(tool)}${name}<i class="${tool}"></i><span>${short(byTool[tool])} tokens</span></p>`).join('') +
    `<small class="title">Por projeto</small><ul class="lanes">${Object.entries(PLACES)
      .map(([name, share]) => `<li><span>${name}</span><i><u style="width:${(share / largest) * 100}%"></u></i><b>${short(total * share)}</b></li>`)
      .join('')}</ul>` +
    `<small class="foot-note">Conta o que foi enviado pela primeira vez e o que foi escrito. À parte, ${short(total * REREAD)} relidos do cache.</small></div></div>`
  );
}
