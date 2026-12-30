// The run everybody on the page follows, from the queue to the result.
import { clamp } from './bird.js';

/** Each step and its share of the whole, which adds up to 100. */
export const STEPS = [['Fila', 8], ['Preparar', 10], ['Dependências', 19], ['Tipos', 15], ['Testes', 30], ['Build', 18]];
/** Where each step starts, and the end. */
export const EDGES = STEPS.reduce((edges, [, share]) => [...edges, edges.at(-1) + share], [0]);
const CULPRIT = 4;
const FAILS_AT = EDGES[CULPRIT] + STEPS[CULPRIT][1] * 0.6;
/** How many seconds of the made-up run each hundredth is worth. */
const PACE = 2.4;
/** How long the result stays, and then how long nothing runs, in seconds. */
const SEEN = 4.2;
const IDLE = 2;

const duration = (seconds) => {
  const s = Math.max(0, Math.round(seconds));
  if (s < 60) return `${s} s`;
  return s % 60 ? `${Math.floor(s / 60)} min ${s % 60} s` : `${s / 60} min`;
};

/** A run. `at` is what is drawn: it chases `want` like a weight on a spring, so it never jumps. */
export const makeRun = () => ({
  want: 0,
  at: 0,
  speed: 0,
  playing: true,
  fails: false,
  held: false,
  /** Held without being dragged: everything stays exactly where it was. */
  frozen: false,
  /** How many runs in a row ended the same way. */
  streak: 0,
  isBack: false,
  rest: 0,

  get end() {
    return this.fails ? FAILS_AT : 100;
  },

  /** Where the run is, in the words of the panel. */
  get now() {
    const at = Math.min(this.at, this.end);
    const step = Math.max(0, EDGES.findLastIndex((edge, i) => i < STEPS.length && at >= edge));
    const time = duration(at * PACE);
    if (this.at < 0.3) return { state: 'idle', step: 0, title: 'Nada rodando', time: '' };
    if (this.at >= this.end - 0.05) {
      return this.fails ? { state: 'failed', step, title: `Falhou em ${STEPS[step][0]}`, time } : { state: 'passed', step, title: 'Passou', time };
    }
    if (!step) return { state: 'queued', step, title: 'Na fila', time };
    return { state: 'running', step, title: STEPS[step][0], time };
  },

  /** How long a step has taken so far. */
  took(step) {
    return duration(clamp(Math.min(this.at, this.end) - EDGES[step], 0, STEPS[step][1]) * PACE);
  },

  tick(dt) {
    if (this.frozen) return;
    if (this.playing && !this.held) this.advance(dt);
    const goal = Math.min(this.want, this.end);
    const pull = this.held ? 19 : this.isBack ? 5 : 9;
    // In short steps, or the spring would explode after a slow frame.
    for (let left = dt; left > 0; left -= 1 / 240) {
      const h = Math.min(left, 1 / 240);
      this.speed += (pull * pull * (goal - this.at) - 2 * pull * this.speed) * h;
      this.at += this.speed * h;
    }
    if (Math.abs(goal - this.at) < 0.02 && Math.abs(this.speed) < 0.05) this.jump();
  },

  advance(dt) {
    if (this.isBack) {
      this.rest += this.at < 0.3 ? dt : 0;
      if (this.rest > IDLE) {
        Object.assign(this, { isBack: false, rest: 0 });
        this.draw();
      }
    } else if (this.want >= this.end) {
      this.rest += dt;
      if (this.rest > SEEN) Object.assign(this, { isBack: true, want: 0, rest: 0 });
    } else {
      // Each step starts eager and slows down near its end, as real work does.
      const step = EDGES.findLastIndex((edge) => this.want >= edge);
      const into = (this.want - EDGES[step]) / STEPS[step][1];
      this.want = Math.min(this.end, this.want + dt * 9.5 * (1.7 - 1.25 * into));
    }
  },

  /** Draws how the next run ends. By chance, but never the same way three times in a row. */
  draw() {
    const fails = this.streak > 1 ? !this.fails : Math.random() < 0.5;
    this.streak = fails === this.fails ? this.streak + 1 : 1;
    this.fails = fails;
  },

  hold() {
    Object.assign(this, { held: true, frozen: true, speed: 0 });
  },
  drag(moment) {
    this.frozen = false;
    this.go(moment);
  },
  release() {
    Object.assign(this, { held: false, frozen: false });
  },

  /** Goes to a moment picked by hand. */
  go(want) {
    Object.assign(this, { want: clamp(want, 0, 100), isBack: false, rest: 0 });
  },
  jump() {
    this.at = Math.min(this.want, this.end);
    this.speed = 0;
  },
});

/** The one the page follows. The opening has its own. */
export const run = makeRun();
