// The bird's sounds: how each one is called, how the bird moves with it, and the way to play them.
// The same gestures as the app's, in Sources/BirdKit/Act.swift, and the same files at half the sample rate.
import { LENGTH, REST, SING, bell, clamp, pose, spring } from './bird.js';

/** `lead` is the silence at the start of the file, `seconds` how long it sounds and `wave` its loudness, to draw. */
export const CUES = {
  commit: {
    name: 'Commit', does: 'O canto do bem-te-vi', title: 'gabriel subiu commit', body: 'Troca de idioma sem reiniciar · aurora-ios',
    file: '/song.wav', length: LENGTH, lead: SING, seconds: 1.5, wave: [43, 83, 83, 62, 34, 18, 62, 67, 32, 37, 95, 98, 97, 100, 96, 87, 76, 60, 41, 24, 14, 9, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8],
    pose, still: { turn: 1, open: 1, nod: 0.6, crest: 1, roll: 0, blink: 0 },
  },
  pull: {
    name: 'PR aberto', does: 'Um pica-pau bate na porta', title: 'joao abriu um PR', body: 'Limite de tentativas no login · aurora-api',
    length: 2.4, lead: 0.14, peak: 0.42, seconds: 0.82, wave: [57, 91, 52, 25, 26, 17, 100, 65, 29, 28, 18, 100, 80, 41, 32, 20, 19, 18, 11, 10, 63, 65, 34, 23, 62, 45, 19, 21, 13, 14, 10, 8, 8, 8, 8, 8],
    pose(t) {
      const s = t - 0.14;
      const knocks = 17 * (bell(s, 0, 0.09) + bell(s, 0.11, 0.2) + bell(s, 0.23, 0.33));
      return { ...REST, turn: spring(t, 3, 0.7) - spring(s - 0.95, 2, 0.7), roll: knocks + 9 * (bell(s, 0.44, 0.52) + bell(s, 0.52, 0.61)) };
    },
  },
  merge: {
    name: 'Merge', does: 'Duas aves na mesma nota', title: 'lia fez merge', body: 'Carrinho lembra os itens ao voltar · aurora-web',
    length: 1.1, lead: 0, peak: 0.74, seconds: 1.0, wave: [14, 82, 97, 97, 95, 100, 96, 97, 97, 96, 97, 93, 91, 89, 52, 41, 42, 33, 23, 20, 15, 18, 67, 75, 81, 72, 70, 66, 54, 44, 27, 20, 8, 9, 8, 8],
    pose: (t) => ({
      ...REST,
      open: 0.5 * bell(t, 0, 0.3) + 0.9 * bell(t, 0.56, 0.92),
      nod: 1.3 * bell(t, 0.56, 1.05),
      roll: 13 * (bell(t, 0, 0.36) - bell(t, 0.24, 0.62)),
    }),
  },
  started: {
    name: 'Execução começou', does: 'Dois pezinhos pousam na telha', title: 'aurora-web: começou a rodar', body: 'CI · feat/carrinho',
    length: 1.2, lead: 0, peak: 0.26, seconds: 0.59, wave: [75, 73, 58, 50, 39, 38, 100, 92, 77, 68, 62, 51, 42, 35, 29, 25, 24, 23, 21, 20, 17, 15, 13, 11, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8],
    pose(t) {
      const [one, two] = [bell(t, 0, 0.2), bell(t, 0.095, 0.45)];
      return { ...REST, nod: 0.7 * one + 0.9 * two, roll: 4 * two - 5 * one, blink: bell(t, 0.55, 0.72) };
    },
  },
  passed: {
    name: 'Execução passou', does: 'O canto vai subindo', title: 'aurora-web: passou em 4 min', body: 'CI · feat/carrinho',
    length: 1.9, lead: 0, peak: 0.46, seconds: 0.84, wave: [8, 61, 72, 65, 37, 26, 36, 78, 78, 62, 38, 22, 76, 99, 100, 100, 98, 98, 94, 95, 88, 79, 62, 58, 33, 23, 20, 12, 8, 8, 8, 8, 8, 8, 8, 8],
    pose(t) {
      const [one, two] = [bell(t, 0, 0.14), bell(t, 0.14, 0.27)];
      return {
        ...REST,
        turn: 0.75 * (spring(t, 2.6, 0.7) - spring(t - 0.85, 2.2, 0.75)),
        open: 0.6 * one + 0.7 * two + bell(t, 0.27, 0.66),
        nod: 0.5 * one + 0.7 * two + bell(t, 0.27, 0.8),
        crest: clamp(spring(t - 0.26, 3, 0.5) - spring(t - 0.75, 2.4, 0.8)),
      };
    },
  },
  failed: {
    name: 'Execução falhou', does: 'Um galho quebra e a nota cai', title: 'aurora-web: falhou em 2 min 48 s', body: 'CI · feat/carrinho',
    length: 2.4, lead: 0, peak: 0.6, seconds: 0.9, wave: [60, 62, 50, 38, 22, 14, 63, 94, 95, 92, 92, 100, 95, 99, 98, 91, 89, 89, 80, 78, 72, 60, 60, 46, 44, 33, 25, 21, 12, 14, 8, 8, 8, 8, 8, 8],
    pose: (t) => ({
      ...REST,
      roll: -17 * (spring(t - 0.03, 2.2, 0.35) - spring(t - 1.1, 1.8, 0.7)),
      blink: Math.max(bell(t, 0, 0.16), 0.5 * bell(t, 0.3, 1.2)),
    }),
  },
};

const calm = matchMedia('(prefers-reduced-motion: reduce)');
const seconds = () => performance.now() / 1000;
const within = (promise, ms) => Promise.race([promise, new Promise((_, no) => setTimeout(no, ms))]);
const recordings = {};
let audio;
let source;
let volume;
let turn = 0;
/** Puts whoever is performing back at rest. */
let rest = () => {};

export function hush() {
  if (!source) return;
  // A short fade: stopping at once would click.
  volume.gain.setValueAtTime(1, audio.currentTime);
  volume.gain.linearRampToValueAtTime(0, audio.currentTime + 0.03);
  source.stop(audio.currentTime + 0.04);
  source = undefined;
}

/** Starts a sound and returns its clock. Each file is only downloaded the first time. */
async function play(file, isCurrent) {
  audio ??= new AudioContext();
  if (audio.state !== 'running') await within(audio.resume(), 400);
  recordings[file] ??= await within(
    fetch(file)
      .then((answer) => answer.arrayBuffer())
      .then((data) => audio.decodeAudioData(data)),
    1500,
  );
  if (!isCurrent()) return null;
  source = audio.createBufferSource();
  source.buffer = recordings[file];
  volume = audio.createGain();
  source.connect(volume).connect(audio.destination);
  const start = audio.currentTime + 0.03;
  source.start(start);
  return () => audio.currentTime - start - (audio.outputLatency || 0);
}

/**
 * Plays a sound while the bird moves with it: the drawing follows the clock of the sound. `draw` gets the pose and how
 * far the sound is, or null at rest. Only one performs at a time: a new one takes its place.
 */
export async function perform(id, { silent = false, draw, onStart, onEnd }) {
  const mine = ++turn;
  const isCurrent = () => mine === turn;
  const { file = `/sounds/${id}.wav`, length, lead, peak, pose: move, still = move(peak) } = CUES[id];
  hush();
  rest();
  rest = () => {
    draw(REST, null);
    onEnd?.();
  };
  // Without the sound the bird moves all the same, only silently.
  let clock = silent ? null : await play(file, isCurrent).catch(() => null);
  if (!isCurrent()) return;
  onStart?.();
  const finish = () => {
    if (!isCurrent()) return;
    rest();
    rest = () => {};
  };
  if (calm.matches) {
    draw(still, null);
    setTimeout(finish, length * 1000);
    return;
  }
  let start = seconds();
  const frame = () => {
    if (!isCurrent()) return;
    const wall = seconds() - start;
    const t = clock ? Math.max(0, clock()) : wall;
    if (clock && t === 0 && wall > 0.6) {
      // The sound didn't move, as may happen when a call takes over: go on without it.
      clock = null;
      start = seconds();
    }
    if (t >= length || wall > length + 1) {
      finish();
      return;
    }
    draw(t > 0 ? move(t) : REST, t - lead);
    requestAnimationFrame(frame);
  };
  frame();
}
