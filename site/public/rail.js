// The run as a rail: one bar whose joints close as each step ends, with each step's own clock under it.
import { clamp } from './bird.js';
import { EDGES, STEPS, run } from './run.js';

/** Room at both ends, and how much of it the bubble may take. */
const EDGE = 24;
const REACH = 14;
const JOINT = 5;
const CLOSING = 0.35;
const GREEN = '#3ed46b';
const RED = '#ff6259';
const BLUE = '#2f8dff';
const WAITING = '#ffb04a';
/** Under this width only the current step fits its name. */
const NARROW = 640;

const px = (value) => `${value.toFixed(1)}px`;
const mark = (color, sign) =>
  `<svg viewBox="0 0 24 24" fill="none" stroke-width="3" stroke-linecap="round" stroke-linejoin="round">` +
  `<circle cx="12" cy="12" r="11" fill="${color}"/><path d="${sign}" stroke="#0c0d0e"/></svg>`;
const MARKS = { good: mark(GREEN, 'm7 12.5 3.5 3.5 6.5-7'), bad: mark(RED, 'm8.5 8.5 7 7m0-7-7 7') };

/** Fills the place and returns a function that draws a moment: the width, the clock in seconds and whether to keep still. */
export function makeRail(place) {
  place.innerHTML =
    `<div class="bar">${STEPS.map(() => '<div class="cut"><i></i><u></u></div>').join('')}</div><div class="tip"></div>` +
    '<div class="tail"></div><div class="bubble"><b></b><span></span></div>' +
    STEPS.map(([name]) => `<div class="label"><span>${name}</span><em></em></div>`).join('');
  const [cuts, labels] = ['.cut', '.label'].map((name) => [...place.querySelectorAll(name)]);
  const [tip, bubble, tail] = ['.tip', '.bubble', '.tail'].map((name) => place.querySelector(name));
  const [title, percent] = bubble.children;
  /** When each step ended, to close its joint, and what each label says now. */
  const ended = STEPS.map(() => null);
  const said = STEPS.map(() => ({}));
  let over = null;

  return (width, now, still) => {
    const { state, step, title: words } = run.now;
    const wide = width - 2 * EDGE;
    const x = (run.at / 100) * wide;
    const isOver = state === 'passed' || state === 'failed';
    over = isOver ? (over ?? now) : null;
    const since = !isOver ? 0 : still ? 9 : now - over;
    // Passing paints the bar green from the start on. Failing gives the culprit a jolt.
    const green = state === 'passed' ? clamp(since / 0.75) * (wide + 60) : 0;
    const jolt = state === 'failed' && since < 0.5 ? Math.sin(since * 60) * 5 * (1 - since / 0.5) : 0;
    const closed = (i) => (i < 0 || ended[i] === null ? 0 : still ? 1 : clamp((now - ended[i]) / CLOSING));

    cuts.forEach((cut, i) => {
      const [from, to] = [EDGES[i], EDGES[i + 1]].map((edge) => (edge / 100) * wide);
      const isDone = run.at >= EDGES[i + 1] - 0.05;
      ended[i] = isDone ? (ended[i] ?? now) : null;
      const isLast = i === STEPS.length - 1;
      const isCulprit = state === 'failed' && i === step;
      const joint = isLast ? 0 : JOINT * (1 - closed(i));
      // Closed, it goes a little under the next one, or a hair of the background would show.
      const overlap = isLast ? 0 : closed(i);
      cut.style.left = px(from + (isCulprit ? jolt : 0));
      cut.style.width = px(to - from - joint + overlap);
      const [left, right] = [i ? JOINT * (1 - closed(i - 1)) : 11, isLast ? 11 : joint];
      cut.style.borderRadius = `${px(left)} ${px(right)} ${px(right)} ${px(left)}`;

      const [fill, sheen] = cut.children;
      const paint = isCulprit ? RED : i === 0 && state === 'queued' ? WAITING : BLUE;
      fill.style.width = px(clamp(x - from, 0, to - from + overlap));
      fill.style.background = green > from ? `linear-gradient(90deg, ${GREEN} ${px(green - from)}, ${BLUE} ${px(green - from + 60)})` : paint;
      // One light crosses the whole bar, never past what is done.
      const light = ((now * 0.42) % 1) * (x + 300) - 150 - from;
      sheen.style.transform = `translateX(${px(light)})`;
      sheen.style.clipPath = `inset(0 ${px(Math.max(0, light + 130 - Math.max(0, x - from)))} 0 0)`;
      sheen.style.opacity = state === 'running' && !still ? 1 : 0;

      say(i, isCulprit ? 'bad' : isDone && i ? 'good' : '', i ? i <= step && state !== 'idle' : !isDone && state === 'queued', still);
      const label = labels[i];
      const isNow = i === step && state !== 'idle';
      const isNarrow = wide < NARROW;
      label.classList.toggle('now', isNow);
      label.style.width = isNarrow ? '120px' : px(to - from);
      label.style.left = px(isNarrow ? clamp((from + to) / 2 - 60, 0, wide - 120) : from);
      label.style.visibility = isNarrow && i !== step ? 'hidden' : '';
    });

    title.textContent = words;
    percent.textContent = state === 'running' ? `${Math.floor(run.at)}%` : '';
    // The bubble stays inside, while its tail keeps pointing at the moment.
    const half = bubble.offsetWidth / 2;
    const lean = still ? 0 : clamp(run.speed * -0.1, -7, 7);
    bubble.style.transform = `translateX(${px(clamp(x, half - REACH, wide - half + REACH) - half)}) rotate(${lean.toFixed(1)}deg)`;
    tail.style.transform = `translateX(${px(x)}) rotate(45deg)`;
    tip.style.transform = `translateX(${px(x)}) scale(${run.held ? 1.18 : 1})`;
    tip.style.background = { passed: GREEN, failed: RED }[state] ?? '#fff';
  };

  /** The label's sign and time, touched only when they change. */
  function say(i, sign, hasTime, still) {
    const label = labels[i];
    const time = hasTime ? run.took(i) : '';
    if (said[i].time !== time) label.querySelector('em').textContent = said[i].time = time;
    if (said[i].sign === sign) return;
    said[i].sign = sign;
    label.querySelector('svg')?.remove();
    if (!sign) return;
    label.insertAdjacentHTML('beforeend', MARKS[sign]);
    if (!still) label.lastChild.animate([{ scale: 0 }, { scale: 1.25, offset: 0.6 }, { scale: 1 }], { duration: 380, easing: 'ease-out' });
  }
}
