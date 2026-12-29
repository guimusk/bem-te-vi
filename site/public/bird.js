// The bird's face: a striped ball seen from any angle. The same math as the app (Sources/BirdKit), on the same
// 100 x 100 grid, so the bird on the site moves just like the one in the menu bar.
const R = 37;
const INK = '#16181a';
const YELLOW = '#f7c325';
const MOUTH = '#e4573d';
const CREST = '#ff8a1c';
/** When each note of the song starts, "bem", "te" and "vi", and how long it is heard, in seconds. */
export const NOTES = [[0.02, 0.17], [0.25, 0.1], [0.4, 0.42]];
/** When the song starts, and how long the whole movement takes. */
export const SING = 0.52;
export const LENGTH = 2.7;
export const REST = { turn: 0, open: 0, nod: 0, crest: 0, roll: 0, blink: 0 };

const { sin, cos, PI } = Math;
export const rad = (degrees) => (degrees * PI) / 180;
export const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
export const mix = (a, b, k) => a + (b - a) * k;

// How high each stripe is around the head: at the front and at 45, 90, 135 and 180 degrees.
const CROWN = [-17, -19.3, -13.5, -10, -9];
const TOP = [-5, -7.6, -1, 1, 1];
const BOTTOM = [9, 14.5, 12, 11, 11];
function band(v, degrees) {
  const p = clamp(Math.abs(degrees) / 45, 0, 3.9999);
  const i = Math.floor(p);
  const t = p - i;
  const slope = (j) => (j === 0 ? v[1] - v[0] : j === 4 ? 0 : (v[j + 1] - v[j - 1]) / 2);
  return (2 * t ** 3 - 3 * t * t + 1) * v[i] + (t ** 3 - 2 * t * t + t) * slope(i) + (3 * t * t - 2 * t ** 3) * v[i + 1] + (t ** 3 - t * t) * slope(i + 1);
}

/** A spring: goes from 0 to 1, a little past the end and back. */
export function spring(t, frequency, damping) {
  if (t <= 0) return 0;
  const w = 2 * PI * frequency;
  const d = w * Math.sqrt(1 - damping * damping);
  return 1 - Math.exp(-damping * w * t) * (cos(d * t) + ((damping * w) / d) * sin(d * t));
}
export const bell = (t, a, b) => (t <= a || t >= b ? 0 : sin((PI * (t - a)) / (b - a)) ** 2);

/** The face at each moment: it notices, turns, sings with the beak following the notes and looks back at you. */
export function pose(t) {
  const s = t - SING;
  const back = SING + 1.12;
  let open = 0;
  for (const [start, length] of NOTES) {
    const u = s - start;
    if (u <= -0.03 || u >= length + 0.09) continue;
    const o = clamp((u + 0.03) / 0.05) * clamp((length + 0.09 - u) / 0.12);
    open = Math.max(open, o * o * (3 - 2 * o));
  }
  return {
    turn: spring(t - 0.26, 2.3, 0.62) - spring(t - back, 2, 0.6),
    open: open * (s > 0.36 ? 1 : 0.72),
    nod: bell(s, 0, 0.22) * 0.5 + bell(s, 0.23, 0.4) * 0.35 + bell(s, 0.38, 0.95),
    crest: clamp(spring(s - 0.36, 3, 0.5) - spring(s - 0.86, 2.4, 0.8), 0, 1.25),
    roll: -13 * (spring(t, 2.4, 0.6) - spring(t - 0.3, 2.2, 0.7)) + 5 * bell(t, back, back + 0.55),
    blink: Math.max(bell(t, 0.06, 0.22), bell(t, back - 0.02, back + 0.2), bell(t, back + 0.42, back + 0.56)),
  };
}

function hull(points) {
  const sorted = [...points].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const half = (list) => {
    const out = [];
    for (const p of list) {
      while (out.length > 1 && cross(out[out.length - 2], out[out.length - 1], p) <= 0) out.pop();
      out.push(p);
    }
    out.pop();
    return out;
  };
  return [...half(sorted), ...half(sorted.reverse())];
}

function shapes(p) {
  const yaw = rad(79 * p.turn);
  const side = clamp(p.turn);
  const N = 36;
  const line = (v) =>
    Array.from({ length: N + 1 }, (_, i) => {
      const a = -PI / 2 + (PI * i) / N;
      const y = band(v, ((((a - yaw) * 180) / PI + 540) % 360) - 180);
      return [Math.sqrt(R * R - y * y) * sin(a), y];
    });
  const arc = (from, to, over = false) => {
    const s = Math.atan2(from[1], from[0]);
    let e = Math.atan2(to[1], to[0]);
    if (over) e = e > 0 ? e - 2 * PI : e;
    else if (e - s > PI) e -= 2 * PI;
    else if (s - e > PI) e += 2 * PI;
    return Array.from({ length: 31 }, (_, i) => {
      const a = s + ((e - s) * (i + 1)) / 32;
      return [R * cos(a), R * sin(a)];
    });
  };
  const crownLine = line(CROWN);
  const top = line(TOP);
  const bottom = line(BOTTOM);
  const crown = [...crownLine, ...arc(crownLine[N], crownLine[0], true)];
  const mask = [...top, ...arc(top[N], bottom[N]), ...[...bottom].reverse(), ...arc(bottom[0], top[0])];

  // The beak: a cone on the front of the head. Facing you it points down; from the side, to where it sings.
  const down = mix(50, 4, side) - 9 * p.nod;
  const length = mix(34, 31, side);
  const at = (d, y, z = 0) => [d * sin(yaw) + z * cos(yaw), y];
  const tip = (angle, l) => at(29 + l * cos(rad(angle)), 5 + l * sin(rad(angle)));
  const left = at(30, 7, -14);
  const right = at(30, 7, 14);
  const high = tip(down - 13 * p.open, length);
  const low = tip(down + 29 * p.open, length - 3);
  const half = (q) => [mix((left[0] + right[0]) / 2, q[0], 0.62), mix(7, q[1], 0.62)];

  const eyes = [-32.7, 32.7]
    .map((l) => {
      const a = rad(l) + yaw;
      return { x: Math.sqrt(R * R - 4) * sin(a), y: 2, rx: 4.5 * clamp(1.55 * cos(a)), ry: 4.5 * Math.max(0.12, 1 - p.blink) };
    })
    .filter(({ rx }) => rx > 0.4);

  // The crest only rises on "vi", and shows the color that the real bird also hides.
  const feather = ([x0, x1, tx, ty]) => {
    const a = [x0, 5 - Math.sqrt(R * R - x0 * x0)];
    const b = [x1, 5 - Math.sqrt(R * R - x1 * x1)];
    const h = Math.min(1.15, p.crest);
    const middle = (x0 + x1) / 2;
    const z = [middle + (tx - middle) * h, 6 - R + (ty + R - 6) * h];
    const curve = (from, c, to) =>
      Array.from({ length: 9 }, (_, i) => {
        const t = i / 8;
        const q = (n) => (1 - t) ** 2 * from[n] + 2 * t * (1 - t) * c[n] + t * t * to[n];
        return [q(0), q(1)];
      });
    return [...curve(a, [mix(a[0], z[0], 0.25), mix(a[1], z[1], 0.75)], z), ...curve(z, [mix(b[0], z[0], 0.15), mix(b[1], z[1], 0.8)], b)];
  };
  const raised = p.crest > 0.04;
  // In the menu bar, in a single color, a line closes the chin when the face is turned.
  const width = 6.5 * clamp((p.turn - 0.45) / 0.4);
  return {
    crown,
    mask,
    eyes,
    upper: hull([at(33, mix(-1, -5.5, side)), left, right, high]),
    lower: hull([left, right, at(31, 15), low]),
    mouth: p.open > 0.05 ? hull([left, right, half(high), half(low)]) : null,
    crest: raised ? [[-22, -8, -33, -42], [-14, 3, -23, -51], [-5, 12, -9, -54]].map(feather) : [],
    flash: raised ? [[-12, -5, -19, -44], [-3, 5, -8, -46]].map(feather) : [],
    chin: width > 0.3 ? { width, points: Array.from({ length: 33 }, (_, i) => { const a = mix(rad(17), rad(163), i / 32); const r = R - width / 2; return [r * cos(a), r * sin(a)]; }) } : null,
    move: `translate(${n(mix(50, 40, p.turn))} ${n(mix(48, 55, p.turn) - 2.2 * p.nod)}) rotate(${n(p.roll)}) scale(${mix(1, 0.8, p.turn).toFixed(4)})`,
  };
}

const n = (v) => v.toFixed(2);
const open = (points) => `M${points.map(([x, y]) => `${n(x)} ${n(y)}`).join('L')}`;
const path = (points) => `${open(points)}z`;
const oval = ({ x, y, rx, ry }) =>
  `M${n(x - rx)} ${n(y)}a${n(rx)} ${n(ry)} 0 1 0 ${n(2 * rx)} 0a${n(rx)} ${n(ry)} 0 1 0 ${n(-2 * rx)} 0z`;
const solid = (points, color) => `<path d="${path(points)}" fill="${color}" stroke="${color}" stroke-width="1.6" stroke-linejoin="round"/>`;

/** The app icon, in color: the contents of an SVG with viewBox "0 0 100 100". */
export function face(p = REST) {
  const s = shapes(p);
  return `<rect width="100" height="100" fill="${YELLOW}"/><g transform="${s.move}"><circle r="${R}" fill="#fff"/><path d="${path(s.crown)}" fill="${INK}"/>${s.crest.map((f) => solid(f, INK)).join('')}<path d="${s.flash.map(path).join('')}" fill="${CREST}"/><path d="${path(s.mask)}" fill="${INK}"/>${s.mouth ? solid(s.mouth, MOUTH) : ''}${solid(s.lower, INK)}${solid(s.upper, INK)}<path d="${s.eyes.map(oval).join('')}" fill="#fff"/></g>`;
}

/** The menu bar version, in a single color, on the same 100 x 100 grid. */
export function glyph(p = REST) {
  const s = shapes(p);
  const ink = 'currentColor';
  return `<g transform="${s.move}" fill="${ink}">${s.chin ? `<path d="${open(s.chin.points)}" fill="none" stroke="${ink}" stroke-width="${n(s.chin.width)}"/>` : ''}${s.crest.map((f) => solid(f, ink)).join('')}<path d="${path(s.crown)}"/><path fill-rule="evenodd" d="${path(s.mask)}${s.eyes.map(oval).join('')}"/>${solid(s.lower, ink)}${solid(s.upper, ink)}</g>`;
}
