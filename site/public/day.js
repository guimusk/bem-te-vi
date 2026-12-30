// The team's day in a chart, a port of CommitsChart.swift on made-up numbers: two styles, and what counts.

const NOW = 18 * 60 + 40;
const WIDTH = 348;
const BOTTOM = 104;
const TOP = 8;
/** What happened in each hour, from seven in the morning on. */
const START = 7;
const DAYS = {
  all: { today: [2, 5, 8, 9, 4, 6, 9, 11, 7, 9, 8, 6], past: [1, 4, 6, 7, 3, 5, 6, 7, 6, 5, 4, 5, 3, 1] },
  me: { today: [1, 2, 3, 3, 1, 2, 4, 4, 3, 3, 2, 2], past: [0, 1, 2, 3, 1, 2, 2, 3, 2, 2, 1, 1, 1] },
  // With the merges, and the pull requests and issues that were opened.
  github: { today: [1, 3, 3, 4, 1, 3, 5, 5, 3, 5, 3, 2], past: [0, 1, 3, 3, 2, 2, 3, 3, 3, 2, 2, 1, 1] },
};

/** The minutes of a day, spread inside each hour. The last hour only goes as far as `end`. */
const spread = (hours, end = 1440) =>
  hours.flatMap((count, i) => {
    const from = (START + i) * 60;
    const room = Math.min(60, end - from);
    return Array.from({ length: count }, (_, n) => from + Math.round(((n + 0.5) * room) / count));
  });
const until = (minutes, end) => minutes.filter((minute) => minute <= end).length;
const byHour = (hours) => Array.from({ length: 24 }, (_, hour) => hours[hour - START] ?? 0);
const x = (minute) => (minute / 1440) * WIDTH;
const clock = (minute) => `${Math.floor(minute / 60)}h${minute % 60 ? String(minute % 60).padStart(2, '0') : ''}`;
const rule = (y) => `<path class="rule" d="M0 ${y}H${WIDTH}"/>`;
const scale = (y, number) => `<text x="0" y="${y}">${number}</text>`;

function climb({ today, past }) {
  const [now, before] = [spread(today, NOW), spread(past)];
  const tallest = Math.max(now.length, before.length) * 1.08;
  const y = (count) => BOTTOM - (count / tallest) * (BOTTOM - TOP);
  // A step up for each commit.
  const steps = (minutes, end) => `M0 ${BOTTOM}${minutes.map((at, i) => `H${x(at).toFixed(1)}V${y(i + 1).toFixed(1)}`).join('')}H${x(end).toFixed(1)}`;
  const mark = [5, 10, 20, 30, 40, 50].findLast((it) => it <= tallest * 0.6);
  return (
    rule(y(mark)) + rule(BOTTOM) + scale(y(mark) - 4, mark) +
    `<path class="area" d="${steps(now, NOW)}V${BOTTOM}Z"/><path class="past" d="${steps(before, 1440)}"/><path class="day" d="${steps(now, NOW)}"/>` +
    `<circle class="now" cx="${x(NOW)}" cy="${y(now.length)}" r="4.5"/>`
  );
}

function hourly({ today, past }) {
  const [now, before] = [byHour(today), byHour(past)];
  const most = Math.max(...now, ...before);
  const top = [3, 5, 10, 15, 20].find((it) => it >= most);
  const y = (count) => BOTTOM - (count / top) * (BOTTOM - TOP);
  const column = WIDTH / 24;
  const bar = (count, hour) =>
    count &&
    `<path class="${hour === Math.floor(NOW / 60) ? 'bar-now' : 'bar-day'}" d="M${hour * column + 1.5} ${BOTTOM}V${y(count) + 3}q0-3 3-3h${column - 9}q3 0 3 3V${BOTTOM}Z"/>`;
  const mark = (count, hour) => count && `<rect class="mark-past" x="${hour * column + 0.5}" y="${y(count) - 1}" width="${column - 1}" height="2"/>`;
  return rule(y(top)) + rule(BOTTOM) + scale(y(top) + 13, top) + [...now.map(bar), ...before.map(mark)].filter(Boolean).join('');
}

/** Draws the chart in `box`, and again whenever a choice in `form` changes. */
export function mountDay(box, form) {
  const part = (name) => box.querySelector(`[data-day="${name}"]`);
  const plot = part('plot');
  let choice;
  let phrase;

  function paint() {
    const { who, count, chart } = Object.fromEntries(new FormData(form));
    form.elements.count.forEach((it) => (it.disabled = who !== 'me'));
    const likeGitHub = who === 'me' && count === 'github';
    choice = { climbs: chart === 'climb', data: DAYS[likeGitHub ? 'github' : who] };
    const [today, past] = [spread(choice.data.today, NOW), spread(choice.data.past)];
    const more = today.length - until(past, NOW);
    phrase = more ? `${Math.abs(more)} a ${more > 0 ? 'mais' : 'menos'} que ontem a esta hora` : 'Igual a ontem a esta hora';
    const noun = likeGitHub ? 'contribuições suas' : who === 'me' ? 'commits seus' : 'commits';
    part('title').textContent = likeGitHub ? 'Contribuições de hoje' : 'Commits de hoje';
    part('total').textContent = today.length;
    part('noun').textContent = noun;
    part('phrase').textContent = phrase;
    part('past').textContent = choice.climbs ? `Ontem, ${past.length} no dia todo` : 'Ontem, na mesma hora';
    plot.setAttribute('aria-label', `${today.length} ${noun}. ${phrase}. Ontem, ${past.length} no dia todo.`);
    plot.innerHTML = (choice.climbs ? climb : hourly)(choice.data) + '<path class="spot" data-spot/>';
  }

  // Under the pointer, the words over the chart tell that moment, so nothing covers the lines.
  plot.onpointermove = ({ clientX }) => {
    const { left, width } = plot.getBoundingClientRect();
    const share = Math.min(0.999, Math.max(0, (clientX - left) / width));
    const { climbs, data } = choice;
    const at = climbs ? Math.round(share * 96) * 15 : Math.floor(share * 24) * 60;
    const isAhead = climbs ? at > NOW + 14 : at > NOW;
    const of = (hours, end) => (climbs ? until(spread(hours, end), at) : byHour(hours)[at / 60]);
    part('phrase').innerHTML = `<b>${isAhead ? '—' : of(data.today, NOW)}</b> às ${clock(at)}, ontem ${of(data.past, 1440)}`;
    plot.querySelector('[data-spot]').setAttribute('d', `M${x(climbs ? at : at + 30)} 0V${BOTTOM}`);
  };
  plot.onpointerleave = () => {
    part('phrase').textContent = phrase;
    plot.querySelector('[data-spot]').removeAttribute('d');
  };
  form.onchange = paint;
  paint();
}
