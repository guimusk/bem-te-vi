// The CI together with the bird, in the styles of the menu bar icon. The same timing and the same drawing as the
// app (BarAnimator.swift and BarDrawing.swift in Sources/BirdKit), on the same grid, 26 units high.
import { REST, bell, clamp, glyph, mix, spring } from './bird.js';

const { PI, cos, sin } = Math;
const TURN = 2 * PI;
const GOOD = '#3ed46b';
const BAD = '#ff6259';
const RUN = '#4aa3ff';
const WAIT = '#ffb04a';
const INK = 'currentColor';
/** The height of the grid, and the width of an egg. */
const GRID = 26;
const SLOT = 12;
const MIDDLE = GRID / 2;

const LONG_AGO = -1e9;

/** Where the rail starts, and its length. */
const START = GRID + 2;
const LENGTH = 46;

/** `width` is the widest the style gets in the demo; `every` is how often it makes its gesture, in seconds. */
export const STYLES = {
  rail: {
    name: 'Trilho',
    summary: 'Uma barra colorida que avança a cada etapa. É o mais fácil de ver de longe.',
    width: 78,
    every: 8,
  },
  ring: {
    name: 'Anel no rosto',
    summary: 'Um arco para cada execução, em volta do pássaro. É o que menos ocupa a barra.',
    width: 26,
    every: 8,
  },
  glance: {
    name: 'De olho',
    summary: 'O pássaro olha de tempos em tempos para o número de execuções.',
    width: 41,
    every: 10,
  },
  side: {
    name: 'Anel ao lado',
    summary: 'O pássaro fica quieto e um anel fecha ao lado, com o número dentro.',
    width: 51,
    every: 8,
  },
  eggs: {
    name: 'Ovinhos',
    summary: 'Um ovo para cada execução, que enche conforme as etapas passam.',
    width: 50,
    every: 9,
  },
};

/** A value that glides to another and can change its mind on the way. */
class Glide {
  constructor(value, length = 0.35) {
    this.from = value;
    this.to = value;
    this.start = LONG_AGO;
    this.length = length;
  }
  at(now) {
    if (now >= this.start + this.length) return this.to;
    const k = clamp((now - this.start) / this.length);
    return mix(this.from, this.to, k * k * (3 - 2 * k));
  }
  go(target, now) {
    if (target === this.to) return;
    this.from = this.at(now);
    this.to = target;
    this.start = now;
  }
}

let icons = 0;

/**
 * One icon. It has no clock of its own: it is told the time, in seconds.
 *
 * A run is `{ id, done, step, steps, queued, end }`: `done` and `step` go from 0 to 1, `steps` is how many there are and
 * `end` is how it ended ('passed' or 'failed'), if it did. `mark` is what stays when nothing runs: 'failed', 'unknown' or null.
 */
export class BarIcon {
  constructor(style) {
    this.style = style;
    this.id = `bar${++icons}`;
    this.runs = [];
    this.tracks = [];
    this.shown = new Glide(0);
    this.roll = new Glide(0);
    this.light = new Glide(1);
    this.turnBack = new Glide(0);
    this.mark = null;
    this.markShown = new Glide(0, 0.2);
    this.markSince = LONG_AGO;
    this.busySince = 0;
    this.count = 0;
  }

  show(runs, mark, now) {
    const wasBusy = this.runs.some((run) => !run.end);
    const busy = runs.some((run) => !run.end);
    if (wasBusy && !busy) {
      // The last run ended in the middle of a glance: the face comes back to the front.
      this.turnBack = new Glide(this.gaze(now));
      this.turnBack.go(0, now);
    }
    if (busy && !wasBusy) this.busySince = now;
    this.runs = runs;

    this.tracks = this.tracks.filter((track) => track.presence.to || track.presence.at(now) > 0);
    if (!runs.length && mark) this.tracks = [];
    for (const run of runs) {
      // Never full while it runs: a closed ring means it is over.
      const done = run.end ? 1 : Math.min(0.88, run.done);
      let track = this.tracks.find(({ id }) => id === run.id);
      if (!track) {
        track = { id: run.id, presence: new Glide(0), done: new Glide(done), bumped: now };
        this.tracks.push(track);
      }
      if (done > track.done.to || (track.run && run.end !== track.run.end)) track.bumped = now;
      track.done.go(done, now);
      track.presence.go(1, now);
      track.run = run;
    }
    for (const track of this.tracks) if (!runs.some(({ id }) => id === track.id)) track.presence.go(0, now);

    // Coming back from rest: whatever it showed before is long gone.
    if (!this.shown.to && now >= this.shown.start + this.shown.length) {
      this.mark = null;
      this.markShown = new Glide(0, 0.2);
    }
    const ended = runs.filter((run) => run.end);
    // Among several that ended, a failure must not hide behind a success.
    const latest = ended.some((run) => run.end === 'failed') ? 'failed' : ended.at(-1)?.end;
    const next = latest ?? (runs.length ? null : mark);
    if (next && (next !== this.mark || !this.shown.to || !this.markShown.to)) this.markSince = now;
    const visible = runs.length > 0 || Boolean(next);
    if (visible) {
      this.mark = next || this.mark;
      this.markShown.go(next ? 1 : 0, now);
      this.count = runs.length - ended.length;
    }
    this.shown.go(visible ? 1 : 0, now);
    this.roll.go(next === 'failed' ? -11 : 0, now);
    this.light.go(busy && !runs.some((run) => !run.end && !run.queued) ? 0.5 : 1, now);
  }

  /** Where it is in the cycle of its gesture. */
  beat(now) {
    return Math.max(0, now - this.busySince) % STYLES[this.style].every;
  }

  /** The "glance" style turns to the number and back. */
  gaze(now) {
    if (this.style !== 'glance') return 0;
    const beat = this.beat(now);
    return 0.28 * (spring(beat - 1.5, 1.8, 0.75) - spring(beat - 3.4, 1.7, 0.75));
  }

  /**
   * The SVG for this moment. `still` skips every movement, `width` reserves room, so the bird stays in place, and
   * `song` replaces the face's position while the bird performs.
   */
  svg(now, { still = false, width = 0, song = null } = {}) {
    const time = still ? now + 60 : now;
    const alive = !still && this.runs.some((run) => !run.end);
    const beat = this.beat(now);
    const shown = this.shown.at(time);
    const markShown = this.markShown.at(time);
    const mark = shown && (this.markShown.to || markShown > 0) ? this.mark : null;
    const pop = Math.max(0, spring(time - this.markSince, 2.6, 0.6)) * markShown;
    const colored = this.runs.length > 0;
    const look = {
      light: this.light.at(time),
      pulse: 0.45 + (alive ? 0.4 * bell(beat, 1.5, 2.7) : 0),
      sweep: alive && this.style === 'rail' && beat > 1.5 && beat < 2.8 ? (beat - 1.5) / 1.3 : 0,
      color: (end) => (colored && end === 'passed' ? GOOD : colored && end === 'failed' ? BAD : INK),
    };

    const runs = this.tracks
      .filter(({ presence }) => presence.to || presence.at(time) > 0)
      .map((track, i) => {
        const wobbles = this.style === 'eggs' && !still && !track.run.end;
        const tilt = wobble(now - track.bumped, 10) + (alive ? wobble(beat - 1.5 - 0.35 * i, 6) : 0);
        const done = track.done.at(time);
        return { ...track.run, presence: track.presence.at(time), done, tilt: wobbles ? tilt : 0 };
      });

    const parts = this[this.style]({ runs, mark, pop, shown, look });
    const side = this.style === 'ring' ? mix(22, 17.4, shown) : 22;
    const own = this.pose({ time, now, beat, alive, mark });
    // Picks up from where the face was, without a jump.
    const face = glyph(song ? { ...song, turn: Math.max(song.turn, own.turn), roll: song.roll + own.roll } : own);
    const bird = `<g transform="translate(13 13) scale(${(side / 82).toFixed(4)}) translate(-50 -47)">${face}</g>`;
    const ci = shown ? `<g opacity="${n(shown)}">${parts.svg}</g>` : '';
    let body = bird + ci;
    if (shown && parts.badge) {
      // A hole around the result button separates it from the ring, whatever is behind the icon.
      const hole = `<circle cx="19.9" cy="19.9" r="${n(6.7 * pop * shown)}"/>`;
      body =
        `<mask id="${this.id}" maskUnits="userSpaceOnUse" x="-4" y="-4" width="34" height="34">` +
        `<rect x="-4" y="-4" width="34" height="34" fill="#fff"/>${hole}</mask>` +
        `<g mask="url(#${this.id})">${body}</g><g opacity="${n(shown)}">${parts.badge}</g>`;
    }
    const wide = Math.max(shown ? parts.width : GRID, width);
    return `<svg viewBox="0 0 ${wide} ${GRID}" style="aspect-ratio:${wide}/${GRID}" aria-hidden="true">${body}</svg>`;
  }

  pose({ time, now, beat, alive, mark }) {
    const pose = { ...REST, roll: this.roll.at(time) };
    const since = time - this.markSince;
    if (mark === 'passed') pose.nod = bell(since, 0.1, 0.5) + 0.7 * bell(since, 0.5, 0.85);
    if (this.style === 'glance') {
      pose.turn = alive ? this.gaze(now) : this.turnBack.at(time);
      if (alive) pose.blink = bell(beat, 2.4, 2.65);
    }
    if (this.style === 'rail' && alive) pose.blink = bell(beat, 2.8, 3.05);
    if (this.style === 'ring' && alive) pose.blink = bell(beat, 2.75, 3);
    return pose;
  }

  // Each style says what it draws beside the bird, and how much room it takes.

  rail({ runs, mark, pop, shown, look }) {
    let svg = '';
    if (!runs.length && mark === 'unknown') {
      // Dashed: there is no progress to show here.
      svg = [0, 1, 2, 3, 4].map((i) => pill(START + i * 9, MIDDLE - 2, 5, 4, INK)).join('');
    } else if (!runs.length && mark) {
      svg = pill(START, MIDDLE - 4, LENGTH, 8, INK, 0.45);
    }
    const crowd = runs.reduce((sum, { presence }) => sum + presence, 0);
    // Alone it is thick. Each one that arrives makes the others thinner, without a jump.
    const height = crowd <= 2 ? mix(8, 5.6, clamp(crowd - 1)) : mix(5.6, 4, clamp(crowd - 2));
    const gap = 3;
    let y = MIDDLE - (crowd * (height + gap) - gap) / 2;
    runs.forEach((run, i) => {
      svg += `<g opacity="${n(run.presence)}">${bar(run, y, height, `${this.id}r${i}`, look)}</g>`;
      y += run.presence * (height + gap);
    });
    const x = START + LENGTH - 4;
    if (mark) {
      const by = pop * shown;
      const cut = `${this.id}h`;
      svg =
        `<mask id="${cut}" maskUnits="userSpaceOnUse" x="24" y="0" width="56" height="26"><rect x="24" width="56" height="26" fill="#fff"/>` +
        `<circle cx="${x}" cy="${MIDDLE}" r="${n(6.7 * by)}"/></mask><g mask="url(#${cut})">${svg}</g>` +
        scaled(x, MIDDLE, by, badge(mark, look.color(mark), this.id, x, MIDDLE));
    }
    return { width: GRID + 52, svg };
  }

  ring({ runs, mark, pop, shown, look }) {
    return {
      width: GRID,
      svg: ring(MIDDLE, 11.2, 2.1, runs, mark, look),
      badge: mark && scaled(19.9, 19.9, pop * shown, badge(mark, look.color(mark), this.id)),
    };
  }

  glance({ mark, pop, look }) {
    if (!mark) return { width: 41, svg: `<g opacity="${n(look.light)}">${text(this.count, 29, 15.4)}</g>` };
    const sign = symbol(mark, 32, MIDDLE, 4.6, 2.3, look.color(mark));
    return { width: 40, svg: scaled(32, MIDDLE, pop, sign) };
  }

  side({ runs, mark, pop, look }) {
    const x = 38.5;
    const inside = mark
      ? scaled(x, MIDDLE, pop, symbol(mark, x, MIDDLE, 3.9, 2.1, look.color(mark)))
      : text(this.count, x, 12, 'middle');
    return { width: 51, svg: ring(x, 10, 2.2, runs, mark, look) + inside };
  }

  eggs({ runs, mark, look }) {
    const eggs = runs.length ? runs : mark ? [{ presence: 1, done: 1, end: mark, tilt: 0 }] : [];
    const svg = eggs.map((run, i) => egg(run, GRID + SLOT * (i + 0.5), `${this.id}e${i}`, look.color(run.end)));
    return { width: GRID + SLOT * Math.max(1, eggs.length), svg: svg.join('') };
  }
}

// Parts of the drawing.

const n = (value) => value.toFixed(2);

const wobble = (t, degrees) => (t > 0 && t < 0.75 ? degrees * sin((t / 0.75) * 4 * PI) * (1 - t / 0.75) : 0);

const scaled = (x, y, by, inner) =>
  `<g transform="translate(${x} ${y}) scale(${n(Math.max(by, 0.001))}) translate(${-x} ${-y})">${inner}</g>`;

const text = (value, x, size, anchor = 'start') =>
  `<text x="${x}" y="${n(MIDDLE + size * 0.355)}" text-anchor="${anchor}" font-size="${size}" font-weight="600"` +
  ` fill="${INK}">${value}</text>`;

const stroke = (path, width, color, opacity = 1, extra = '') =>
  `<path d="${path}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round"` +
  ` stroke-linejoin="round" opacity="${n(opacity)}" ${extra}/>`;

const SYMBOLS = {
  passed: 'M-1 .08L-.3 .78L1-.76',
  failed: 'M-.8-.8L.8 .8M.8-.8L-.8 .8',
  unknown: 'M-.68-.62C-.6-1.5 .68-1.45 .68-.55C.68-.05 0-.1 0 .35M0 1.15v.01',
};
const symbol = (mark, x, y, size, width, color) =>
  `<path transform="translate(${x} ${y}) scale(${size})" d="${SYMBOLS[mark]}" fill="none" stroke="${color}"` +
  ` stroke-width="${n(width / size)}" stroke-linecap="round" stroke-linejoin="round"/>`;

/** The result in the corner of the ring: a solid button with the sign cut out. */
const badge = (mark, color, id, x = 19.9, y = 19.9) =>
  `<mask id="${id}k" maskUnits="userSpaceOnUse" x="${x - 7}" y="${y - 7}" width="14" height="14">` +
  `<rect x="${x - 7}" y="${y - 7}" width="14" height="14" fill="#fff"/>${symbol(mark, x, y, 2.5, 1.7, '#000')}</mask>` +
  `<circle cx="${x}" cy="${y}" r="5.2" fill="${color}" mask="url(#${id}k)"/>`;

const pill = (x, y, width, height, color, opacity = 1) =>
  `<rect x="${n(x)}" y="${n(y)}" width="${n(width)}" height="${n(height)}" rx="${n(Math.min(width, height) / 2)}" fill="${color}" opacity="${n(opacity)}"/>`;

/** A run as a bar split by its steps. The joints close as the bar goes by, and the handle says where it is. */
function bar(run, y, height, id, { pulse, sweep, color }) {
  if (run.end) return pill(START, y, LENGTH, height, color(run.end));
  const fill = (from, to, ink, opacity) =>
    to > from
      ? `<rect x="${n(START + from * LENGTH)}" y="${n(y)}" width="${n((to - from) * LENGTH)}" height="${n(height)}" fill="${ink}" opacity="${n(opacity)}"/>`
      : '';
  const now = Math.min(0.94, run.done + run.step);
  // In the queue only the tip of the bar has color, and it breathes.
  let inside = fill(0, 1, INK, 0.3);
  inside += run.queued ? fill(0, 0.16, WAIT, pulse + 0.15) : fill(run.done, now, RUN, pulse) + fill(0, run.done, RUN, 1);
  if (sweep) {
    const at = mix(-0.2, now + 0.05, sweep);
    inside += fill(Math.max(0, at), Math.min(now, at + 0.13), '#fff', 0.55);
  }
  let holes = '';
  // With too many steps the joints would only be noise.
  for (let i = 1; i < run.steps && run.steps <= 8; i++) {
    const width = 1.7 * clamp((i / run.steps - run.done) / 0.05);
    holes += `<rect x="${n(START + (i / run.steps) * LENGTH - width / 2)}" y="${n(y)}" width="${n(width)}" height="${n(height)}"/>`;
  }
  const x = START + Math.max(0.03, run.done) * LENGTH;
  const reach = height > 7 ? 3 : 1.2;
  if (!run.queued) holes += pill(x - 3, y - reach, 6, height + 2 * reach, '#000');
  return (
    `<mask id="${id}" maskUnits="userSpaceOnUse" x="24" y="0" width="56" height="26">${pill(START, y, LENGTH, height, '#fff')}${holes}</mask>` +
    `<g mask="url(#${id})">${inside}</g>${run.queued ? '' : pill(x - 1.5, y - reach, 3, height + 2 * reach, INK)}`
  );
}

function arcPath(x, radius, from, to) {
  if (to - from > TURN - 0.001) return `M${x} ${n(MIDDLE - radius)}a${radius} ${radius} 0 1 1-.01 0z`;
  const point = (angle) => `${n(x + radius * sin(angle))} ${n(MIDDLE - radius * cos(angle))}`;
  return `M${point(from)}A${radius} ${radius} 0 ${to - from > PI ? 1 : 0} 1 ${point(to)}`;
}

/** One stretch per run. The solid part is the steps that are done; the current step breathes. */
function ring(x, radius, width, runs, mark, { pulse, color }) {
  const arc = (from, to, opacity, ink = INK) =>
    to > from ? stroke(arcPath(x, radius, from, to), width, ink, opacity) : '';
  if (!runs.length) {
    if (!mark) return '';
    if (mark !== 'unknown') return arc(0, TURN, 1, color(mark));
    // Dashed: there is no progress to show here.
    return Array.from({ length: 8 }, (_, i) => arc((i * PI) / 4 + 0.12, ((i + 1) * PI) / 4 - 0.3, 1)).join('');
  }
  const total = Math.max(0.001, runs.reduce((sum, { presence }) => sum + presence, 0));
  const largest = Math.max(...runs.map(({ presence }) => presence / total));
  // The gap between stretches grows along with the second one, without a jump.
  const gap = (width / radius + 0.22) * Math.min(1, 2 * (1 - largest));
  let start = 0;
  return runs
    .map((run) => {
      const share = (run.presence / total) * TURN;
      const length = Math.max(0, share - gap);
      const from = start + gap / 2;
      start += share;
      if (run.end) return arc(from, from + length, 1, color(run.end));
      const track = run.queued ? mix(0.2, 0.42, (pulse - 0.45) / 0.4) : 0.26;
      // Even with the current step, a gap stays open.
      const current = from + length * Math.min(0.94, run.done + run.step);
      return (
        arc(from, from + length, track) +
        (run.step ? arc(from + length * run.done, current, pulse) : '') +
        (run.done > 0.004 ? arc(from, from + length * run.done, 1) : '')
      );
    })
    .join('');
}

/** An egg that fills up with the steps. It rocks on its base, and cracks if the run fails. */
function egg(run, x, id, color) {
  const y = 13.2;
  const top = y - 6.6;
  const bottom = y + 6.6;
  const shell =
    `M${x} ${top}C${x + 2.8} ${top} ${x + 4.7} ${y - 2} ${x + 4.7} ${y + 1.4}` +
    `C${x + 4.7} ${y + 4.6} ${x + 2.6} ${bottom} ${x} ${bottom}` +
    `C${x - 2.6} ${bottom} ${x - 4.7} ${y + 4.6} ${x - 4.7} ${y + 1.4}` +
    `C${x - 4.7} ${y - 2} ${x - 2.8} ${top} ${x} ${top}z`;
  const crack = [[-6, -0.6], [-2.6, 1.6], [-0.6, -1.8], [1.6, 1.6], [3.4, -1], [6, 0.6]];
  const cut = {
    passed: () => symbol('passed', x, y + 0.8, 2.5, 1.7, '#000'),
    failed: () =>
      `<path d="M${crack.map(([dx, dy]) => `${x + dx} ${y + dy}`).join('L')}" fill="none" stroke="#000"` +
      ' stroke-width="1.7"/>',
  }[run.end]?.();

  let inside = '';
  if (cut || (!run.end && (!run.queued || run.done > 0))) {
    // Always a little in sight: it has started, even with no step done.
    const level = cut ? top - 1 : mix(bottom - 3, top + 1.6, run.done);
    inside =
      `<clipPath id="${id}c"><path d="${shell}"/></clipPath>` +
      `<rect clip-path="url(#${id}c)" x="${x - 6}" y="${n(level)}" width="12" height="${n(bottom - level + 1)}"` +
      ` fill="${color}"/>`;
  }
  const dotted = !run.end && run.queued ? 'stroke-dasharray="1.8 2.7"' : '';
  let drawing = inside + stroke(shell, 1.5, color, 1, dotted);
  if (cut) {
    drawing =
      `<mask id="${id}" maskUnits="userSpaceOnUse" x="${x - 7}" y="4" width="14" height="18">` +
      `<rect x="${x - 7}" y="4" width="14" height="18" fill="#fff"/>${cut}</mask><g mask="url(#${id})">${drawing}</g>`;
  } else if (run.end) {
    drawing += symbol(run.end, x, y + 0.3, 2.1, 1.5, color);
  }
  const place = `translate(${x} ${n(bottom)}) rotate(${n(run.tilt)}) scale(${n(Math.max(run.presence, 0.001))})`;
  return `<g transform="${place} translate(${-x} ${n(-bottom)})">${drawing}</g>`;
}
