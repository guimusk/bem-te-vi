// The year in views: every number comes from the same made-up days, so the views always agree with each other.
import { mountDay, sumOf } from './day.js';

const PROJECTS = ['aurora-web', 'aurora-api', 'aurora-ios', 'aurora-docs'];
const STEPS = { Testes: 0.56, Tipos: 0.22, Build: 0.14, Dependências: 0.08 };
const WAITS = { 'Até 1 h': 0.24, '1 a 4 h': 0.31, '4 a 24 h': 0.27, '1 a 3 dias': 0.13, 'Mais de 3 dias': 0.05 };
const WEEKDAYS = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];
/** How the work spreads over the hours of a day. */
const HOURS = [1, 0, 0, 0, 0, 0, 1, 3, 7, 12, 14, 12, 5, 8, 13, 15, 13, 11, 7, 4, 4, 5, 4, 2];

const sum = (list, of = (it) => it) => list.reduce((total, it) => total + of(it), 0);
const plain = (number) => Math.round(number).toLocaleString('pt-BR');
const words = (count, one, many) => `${plain(count)} ${count === 1 ? one : many}`;
const work = (count) => words(count, 'contribuição', 'contribuições');
const date = (at, options) => at.toLocaleDateString('pt-BR', options).replace(/\./g, '');
const short = (at) => date(at, { day: 'numeric', month: 'short' });
const span = (seconds) => (seconds < 60 ? `${Math.round(seconds)} s` : `${Math.floor(seconds / 60)} min ${Math.round(seconds % 60)} s`);

/** Always the same number between 0 and 1 for the same day and purpose. */
function chance(day, purpose) {
  const it = Math.sin(day * 127.1 + purpose * 311.7) * 43758.5453;
  return it - Math.floor(it);
}

/** Shares a whole number by weights, with nothing left over. */
function share(total, weights) {
  const all = sum(weights);
  let given = 0;
  let reached = 0;
  return weights.map((weight) => {
    reached += weight;
    const part = Math.round((total * reached) / all) - given;
    given += part;
    return part;
  });
}

/** Two years of days, the last one being today: what I did and what everybody did, in each project. */
function makeDays() {
  const now = new Date();
  return Array.from({ length: 730 }, (_, i) => {
    const at = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 729 + i);
    const left = 729 - i;
    const isHoliday = (at.getMonth() === 11 && at.getDate() > 23 && at.getDate() < 27) || (at.getMonth() === 0 && at.getDate() < 3);
    const pace =
      [0.14, 0.95, 1.1, 1.2, 1.1, 0.85, 0.22][at.getDay()] * (0.62 + (0.62 * i) / 730) *
      (1 + 0.24 * Math.sin(i / 23) + 0.14 * Math.sin(i / 8)) * (isHoliday ? 0.12 : 1);
    const isAway = left > 148 && left < 164;
    const isIdle = chance(i, 1) < (at.getDay() % 6 ? 0.035 : 0.6);
    // Now and then, a day when everything lands at once.
    const rush = chance(i, 4) > 0.94 ? 1.9 : 1;
    let mine = isAway || isIdle ? 0 : 10.5 * pace * rush * (0.3 + 1.4 * chance(i, 2));
    const isQuiet = at.getDay() % 6 === 0 && chance(i, 6) < 0.35;
    let others = isQuiet ? 0 : 23 * pace * rush * (0.6 + 0.8 * chance(i, 3));
    if (left < 2) {
      const which = left ? 'past' : 'today';
      mine = sumOf('me', which);
      others = sumOf('all', which) - mine;
    }
    const split = (count, weights, purpose) => share(Math.round(count), weights.map((it, p) => it * (0.4 + 1.2 * chance(i, purpose + p))));
    const me = split(mine, [5, 2.6, 1.5, 0.9], 10);
    const all = split(others, [3.4, 3, 2.4, 1.2], 20).map((it, p) => it + me[p]);
    return { i, at, me, all };
  });
}

/** What came with the work of a day: runs and pull requests. */
function around(day, count, purpose) {
  const chanceOf = (it) => chance(day.i, purpose + it);
  const runs = Math.round(count * (0.5 + 0.2 * chanceOf(1)));
  const failed = Math.min(runs, Math.round(runs * (0.15 - (0.1 * day.i) / 730) * 2 * chanceOf(2)));
  const opened = Math.round(count * 0.15 + chanceOf(3) - 0.5);
  return { runs, failed, opened: Math.max(0, opened), merged: Math.max(0, Math.round(count * 0.14 + chanceOf(4) - 0.5)) };
}

/** The columns of a period: days, weeks or groups of four weeks, so that none of them is cut. */
function groups(days) {
  const size = days.length > 100 ? 28 : days.length > 40 ? 7 : 1;
  return Array.from({ length: days.length / size }, (_, n) => {
    const own = days.slice(n * size, (n + 1) * size);
    return { days: own, name: size === 1 ? short(own[0].at) : `${short(own[0].at)} a ${short(own.at(-1).at)}`, label: short(own[0].at) };
  });
}

const stat = (value, name) => `<li><b>${value}</b>${name}</li>`;
const card = (title, body, kind = '') => `<section class="card ${kind}"><h3>${title}</h3>${body}</section>`;

/** `parts` stacks from the bottom up: a class and a height for each. */
function columns(list, parts, tell) {
  const most = Math.max(1, ...list.map((it) => sum(parts(it), ([, count]) => count)));
  const every = Math.ceil(list.length / 6);
  return (
    `<div class="columns" role="img" aria-label="${list.map(tell).join('; ')}">` +
    list
      .map((it, i) => {
        const stack = parts(it).map(([kind, count]) => `<i class="${kind}" style="height:${(count / most) * 100}%"></i>`);
        return `<div data-tell="${tell(it)}"><div>${stack.reverse().join('')}</div><small>${i % every || (i && i === list.length - 1) ? '' : it.label}</small></div>`;
      })
      .join('') +
    '</div>'
  );
}

/** Bars side by side with their names: the longest one takes the whole width. */
function bars(entries, tell = plain) {
  const most = Math.max(1, ...entries.map(([, count]) => count));
  return `<ul class="lanes">${entries
    .map(([name, count]) => `<li><span>${name}</span><i><u style="width:${(count / most) * 100}%"></u></i><b>${tell(count)}</b></li>`)
    .join('')}</ul>`;
}

/** Mounts the views in `form`: one at a time, for one person or for the whole team together. */
export function mountInsights(form, sight, day, whisper) {
  const days = makeDays();
  form.elements.project.innerHTML = ['Todos os projetos', ...PROJECTS].map((name, i) => `<option value="${i - 1}">${name}</option>`).join('');
  let chosen = days.at(-1);

  const VIEWS = {
    year({ count }) {
      const year = days.slice(-365);
      const total = sum(year, count);
      const past = sum(days.slice(0, 365), count);
      const active = year.filter((it) => count(it)).length;
      let run = 0;
      let longest = 0;
      for (const it of year) {
        // A weekend neither counts nor breaks the row.
        if (it.at.getDay() % 6) longest = Math.max(longest, (run = count(it) ? run + 1 : 0));
      }
      const best = year.reduce((a, b) => (count(b) > count(a) ? b : a));
      const months = [];
      for (const it of year) {
        const key = it.at.getFullYear() * 12 + it.at.getMonth();
        if (months.at(-1)?.key !== key) months.push({ key, days: [], name: date(it.at, { month: 'long' }), label: date(it.at, { month: 'short' }) });
        months.at(-1).days.push(it);
      }
      return (
        `<p class="total"><b>${plain(total)}</b>contribuições em um ano</p>` +
        `<ul class="stats">${stat(`${Math.abs(Math.round((total / past - 1) * 100))}%`, `a ${total < past ? 'menos' : 'mais'} que no ano anterior`)}${stat(active, 'dias ativos')}${stat(longest, 'dias úteis seguidos')}${stat(count(best), `em ${short(best.at)}, o melhor dia`)}</ul>` +
        heat(year, count) +
        `<div class="pair">${card('Por mês', columns(months.slice(-12), (it) => [['', sum(it.days, count)]], (it) => `${it.name}: ${work(sum(it.days, count))}`))}<section class="card" id="that-day"></section></div>`
      );
    },
    rhythm({ count, period }) {
      const grid = WEEKDAYS.map((_, weekday) => {
        const total = sum(period.filter((it) => it.at.getDay() === weekday), count);
        return share(total, HOURS.map((it, hour) => (weekday % 6 ? it : [0, 1, 2][Math.min(2, Math.floor(hour / 8))]) * (0.7 + 0.6 * chance(weekday * 24 + hour, 5))));
      });
      const total = sum(grid.flat());
      const most = Math.max(1, ...grid.flat());
      const byHour = HOURS.map((_, hour) => sum(grid, (row) => row[hour]));
      const byDay = grid.map((row) => sum(row));
      const top = (list) => list.indexOf(Math.max(...list));
      const LONG = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
      const cells = [1, 2, 3, 4, 5, 6, 0]
        .map((weekday) => `<span>${WEEKDAYS[weekday]}</span>` + grid[weekday].map((it, hour) => `<i class="h${level(it, most)}" data-tell="${LONG[weekday]}, ${hour}h: ${work(it)}"></i>`).join(''))
        .join('');
      return (
        `<ul class="stats">${stat(`${top(byHour)}h`, 'a hora mais cheia')}${stat(LONG[top(byDay)], 'o dia mais cheio')}${stat(`${Math.round(((byDay[0] + byDay[6]) / Math.max(1, total)) * 100)}%`, 'no fim de semana')}</ul>` +
        card('Dia e hora', `<div class="scroller"><div class="punch" role="img" aria-label="Mais movimento às ${top(byHour)}h e em ${LONG[top(byDay)]}">${cells}<span></span>${byHour.map((_, hour) => `<small>${hour % 6 ? '' : `${hour}h`}</small>`).join('')}</div></div>`) +
        card('Ao longo do período', columns(groups(period), (it) => [['', sum(it.days, count)]], (it) => `${it.name}: ${work(sum(it.days, count))}`))
      );
    },
    projects({ period, who }) {
      const totals = PROJECTS.map((_, p) => sum(period, (it) => it[who][p]));
      const total = sum(totals);
      const kinds = share(total, who === 'me' ? [46, 27, 17, 10] : [38, 31, 20, 11]);
      const byCount = (a, b) => b[1] - a[1];
      const tell = (count) => `${plain(count)}<small>${Math.round((count / Math.max(1, total)) * 100)}%</small>`;
      return (
        `<p class="total"><b>${plain(total)}</b>contribuições no período</p>` +
        `<div class="pair">${card('Por projeto', bars(PROJECTS.map((name, p) => [name, totals[p]]).sort(byCount), tell))}${card('Por tipo', bars(['Novidades', 'Correções', 'Manutenção', 'Textos'].map((name, k) => [name, kinds[k]]).sort(byCount), tell))}</div>` +
        card('Cada projeto no período', `<div class="sparks">${PROJECTS.map((name, p) => `<div><b>${name}</b>${columns(groups(period), (it) => [['', sum(it.days, (d) => d[who][p])]], (it) => `${it.name}: ${work(sum(it.days, (d) => d[who][p]))}`)}</div>`).join('')}</div>`)
      );
    },
    ci({ period, facts }) {
      const list = groups(period).map((it) => ({ ...it, runs: sum(it.days, (d) => facts(d).runs), failed: sum(it.days, (d) => facts(d).failed) }));
      const [runs, failed] = [sum(list, (it) => it.runs), sum(list, (it) => it.failed)];
      const time = (it) => 262 - (70 * it.days[0].i) / 730 + 34 * chance(it.days[0].i, 60);
      const middle = list.map(time).sort((a, b) => a - b)[Math.floor(list.length / 2)];
      const rate = (it) => Math.round((1 - it.failed / Math.max(1, it.runs)) * 100);
      return (
        `<ul class="stats">${stat(`${rate({ runs, failed })}%`, 'passaram')}${stat(plain(runs), 'execuções')}${stat(span(middle), 'por execução')}${stat(`${plain((runs * middle) / 3600)} h`, 'rodando, no total')}</ul>` +
        card('Execuções', columns(list, (it) => [['pass', it.runs - it.failed], ['fail', it.failed]], (it) => `${it.name}: ${it.runs - it.failed} passaram, ${it.failed} ${it.failed === 1 ? 'falhou' : 'falharam'}`) + '<p class="legend"><span class="pass">Passou</span><span class="fail">Falhou</span></p>') +
        `<div class="pair">${card('Tempo de cada execução', columns(list, (it) => [['', time(it)]], (it) => `${it.name}: ${span(time(it))}`))}${card('Onde mais falha', bars(Object.keys(STEPS).map((name, i) => [name, share(failed, Object.values(STEPS))[i]])))}</div>`
      );
    },
    prs({ period, facts }) {
      const list = groups(period).map((it) => ({ ...it, opened: sum(it.days, (d) => facts(d).opened), merged: sum(it.days, (d) => facts(d).merged) }));
      const [opened, merged] = [sum(list, (it) => it.opened), sum(list, (it) => it.merged)];
      return (
        `<ul class="stats">${stat(plain(opened), 'abertos')}${stat(plain(merged), 'com merge')}${stat('3 h 20', 'até o merge')}${stat(plain(Math.max(0, opened - merged)), 'ainda sem merge')}</ul>` +
        card('Merges', columns(list, (it) => [['', it.merged]], (it) => `${it.name}: ${words(it.merged, 'merge', 'merges')}, ${words(it.opened, 'PR aberto', 'PRs abertos')}`)) +
        card('Tempo até o merge', bars(Object.keys(WAITS).map((name, i) => [name, share(merged, Object.values(WAITS))[i]])))
      );
    },
  };

  const level = (count, most) => (count ? Math.min(4, 1 + Math.floor((count / most) * 5)) : 0);

  function heat(year, count) {
    const [CELL, GAP, LEFT, TOP] = [11, 3, 30, 18];
    const pad = year[0].at.getDay();
    const most = Math.max(...year.map(count)) * 0.85;
    let names = '';
    let seen;
    let lastX = -99;
    const cells = year.map((it, n) => {
      const week = Math.floor((n + pad) / 7);
      const left = LEFT + week * (CELL + GAP);
      const month = it.at.getMonth();
      if (month !== seen && it.at.getDate() < 8 && left - lastX > 34) {
        names += `<text x="${left}" y="10">${date(it.at, { month: 'short' })}</text>`;
        lastX = left;
        seen = month;
      }
      return `<rect class="h${level(count(it), most)}" data-day-index="${it.i}" x="${left}" y="${TOP + it.at.getDay() * (CELL + GAP)}" width="${CELL}" height="${CELL}" rx="2.5" data-tell="${date(it.at, { weekday: 'long', day: 'numeric', month: 'long' })}: ${work(count(it))}"/>`;
    });
    const rows = [1, 3, 5].map((weekday) => `<text x="0" y="${TOP + weekday * (CELL + GAP) + 9}">${WEEKDAYS[weekday]}</text>`).join('');
    const width = LEFT + Math.ceil((year.length + pad) / 7) * (CELL + GAP) - GAP;
    return (
      `<div class="scroller heat"><svg viewBox="-2 0 ${width + 4} ${TOP + 7 * (CELL + GAP)}" tabindex="0" role="slider" aria-label="Mapa de calor do ano: use as setas para escolher um dia" aria-valuemin="365" aria-valuemax="729">${names}${rows}${cells.join('')}</svg></div>` +
      `<p class="legend scale">Menos${[0, 1, 2, 3, 4].map((it) => `<i class="h${it}"></i>`).join('')}Mais</p>`
    );
  }

  const choices = () => {
    const { view, who, period, project } = Object.fromEntries(new FormData(form));
    const p = Number(project);
    const count = (it) => (p < 0 || view === 'projects' ? sum(it[who]) : it[who][p]);
    return { view, who, count, period: days.slice(-Number(period)), facts: (it) => around(it, count(it), who === 'me' ? 30 : 40) };
  };

  /** The day picked on the map: marks it and shows where the work went. */
  function paintDay() {
    const { count, who } = choices();
    const map = sight.querySelector('.heat svg');
    map.querySelector('.picked')?.classList.remove('picked');
    const cell = map.querySelector(`[data-day-index="${chosen.i}"]`);
    cell.classList.add('picked');
    map.setAttribute('aria-valuenow', chosen.i);
    map.setAttribute('aria-valuetext', cell.dataset.tell);
    const name = chosen === days.at(-1) ? 'Hoje' : date(chosen.at, { weekday: 'long', day: 'numeric', month: 'long' });
    const isOne = form.elements.project.value >= 0;
    const list = PROJECTS.map((it, p) => [it, chosen[who][p]]).filter((_, p) => !isOne || p === Number(form.elements.project.value));
    sight.querySelector('#that-day').innerHTML = `<h3>${name}: ${plain(count(chosen))}</h3>${bars(list)}`;
  }

  function paint() {
    const now = choices();
    const isToday = now.view === 'today';
    form.querySelectorAll('[data-only]').forEach((it) => (it.hidden = !it.dataset.only.split(' ').includes(now.view)));
    sight.hidden = isToday;
    day.hidden = !isToday;
    whisper.classList.remove('on');
    if (isToday) return;
    sight.innerHTML = VIEWS[now.view](now);
    if (now.view !== 'year') return;
    paintDay();
    // On a small screen the map is wider than the page: it starts from today.
    const map = sight.querySelector('.heat');
    map.scrollLeft = map.scrollWidth;
  }

  function tell({ target, clientX, clientY }) {
    const text = target.closest('[data-tell]')?.dataset.tell;
    whisper.classList.toggle('on', Boolean(text));
    if (!text) return;
    if (whisper.textContent !== text) whisper.textContent = text;
    const { left, top, width } = form.getBoundingClientRect();
    const half = whisper.offsetWidth / 2 + 8;
    whisper.style.left = `${Math.max(half, Math.min(width - half, clientX - left))}px`;
    whisper.style.top = `${clientY - top - 14}px`;
  }

  sight.onpointermove = tell;
  sight.onpointerdown = (event) => {
    // A click picks a day without the ring that is there for the keyboard.
    if (event.target.closest('.heat')) event.preventDefault();
    tell(event);
  };
  sight.onpointerleave = () => whisper.classList.remove('on');
  sight.onclick = ({ target }) => {
    const { dayIndex } = target.dataset;
    if (!dayIndex) return;
    chosen = days[dayIndex];
    paintDay();
  };
  sight.onkeydown = (event) => {
    const step = { ArrowLeft: -7, ArrowRight: 7, ArrowUp: -1, ArrowDown: 1 }[event.key];
    if (!step || !event.target.closest('.heat')) return;
    event.preventDefault();
    chosen = days[Math.max(365, Math.min(729, chosen.i + step))];
    paintDay();
  };
  form.onsubmit = (event) => event.preventDefault();
  form.addEventListener('change', paint);
  mountDay(day, form);
  paint();
}
