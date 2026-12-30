// The opening: a Mac with Claude Code at work, the bird on the menu bar and a hand on the mouse.
// It is a script played against its own clock, so it can stop, go on and start from any chapter. The panel, the icon and
// the notices are the page's own, working: the hand really clicks on them, and so can the visitor.
import { clamp } from './bird.js';
import { ARRIVING, EARLIER, addNews, makeNews, mountPanel } from './panel.js';
import { makeRun } from './run.js';

const CHAPTERS = 5;
/** About how long each chapter takes, in seconds, for the line under its name. */
const LASTS = [15, 7, 8, 18, 13];
/** How far the run is when each chapter starts, for who jumps straight to it. */
const RUN_AT = [0, 0, 44, 60, 100];
/** Hundredths of the run for each second: faster while the bar is all there is to look at. */
const PACE = [0, 7, 2.2, 2.2, 0];
const SPARKS = ['·', '✢', '✳', '✶', '✻', '✽', '✻', '✶', '✳', '✢'];
const PASTED = '<span class="pasted">[Pasted text #1 +3 lines]</span>';

const escape = (text) => text.replace(/[&<>]/g, (it) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[it]);

/** `sing` makes the bird perform; `calm` says whether to keep still. */
export function makeMac(root, { say, sing, onSettings, onChange, calm }) {
  const part = (name) => root.querySelector(`[data-mac="${name}"]`);
  const [desk, tray, pop, box, term, log, busy, prompt, pull, notice, hand] = [
    'desk', 'tray', 'pop', 'panel', 'term', 'log', 'busy', 'prompt', 'pull', 'notice', 'hand',
  ].map(part);

  const ci = makeRun();
  ci.playing = false;
  const news = makeNews(EARLIER);
  const panel = mountPanel(box, { run: ci, news, say, onSettings });

  // The clock of the script. Whoever waits is woken up by `tick`; a jump wakes everybody at once.

  let time = 0;
  let turn = 0;
  let waiting = [];
  let goal = 0;
  let isSkipping = false;
  let isMoving = false;
  let noticeEnds = 0;
  let thinking = null;
  const mac = { ci, chapter: 0, playing: true, touched: false, progress: 0, song: null };

  const until = (isReady) => {
    const mine = turn;
    if (isSkipping) return Promise.resolve();
    return new Promise((done) => waiting.push({ isReady, done: () => mine === turn && done() }));
  };
  const wait = (seconds) => {
    const end = time + seconds;
    return until(() => time >= end);
  };
  const glide = (seconds, draw) => {
    const start = time;
    if (isSkipping) draw(1);
    return until(() => {
      const k = clamp((time - start) / seconds);
      draw(k);
      return k === 1;
    });
  };

  let began = 0;
  function chapter(n) {
    // Without movement each chapter is a picture: the one at its end.
    if (isSkipping && n >= goal + (calm() ? 1 : 0)) isSkipping = false;
    if (calm() && n > goal) return new Promise(() => {});
    if (isSkipping || n === goal) ci.go(RUN_AT[n]);
    if (isSkipping || calm() || n === goal) ci.jump();
    began = time;
    mac.chapter = n;
    onChange();
    return Promise.resolve();
  }

  // Claude Code, as it writes.

  const down = () => (log.parentElement.scrollTop = log.parentElement.scrollHeight);
  new ResizeObserver(down).observe(log.parentElement);
  function write(html, name = '') {
    const line = document.createElement('div');
    line.className = name;
    line.innerHTML = html;
    log.append(line);
    down();
    return line;
  }
  const speak = (text) => write(`<i class="dot"></i><p>${text}</p>`, 'said');
  const result = (html) => `<div class="out"><span>⎿</span><div>${html}</div></div>`;
  /** A tool at work: its dot blinks until there is a result. */
  async function use(name, input, seconds, html) {
    const line = write(`<i class="dot"></i><p><b>${name}</b>(${escape(input)})</p>`, 'said call');
    await wait(seconds);
    line.classList.add('done');
    line.insertAdjacentHTML('beforeend', result(html));
    down();
  }
  const think = (verb) => {
    thinking = verb && { verb, start: time };
    busy.hidden = !verb;
    down();
  };
  async function type(text) {
    for (let i = 0; i < text.length; i++) {
      prompt.insertAdjacentText('beforeend', text[i]);
      // A person's rhythm: uneven, and slower between words.
      await wait(0.028 + 0.034 * Math.abs(Math.sin(i * 12.9)) + (text[i] === ' ' ? 0.045 : 0));
    }
  }
  function send() {
    write(`<span>❯</span><p>${prompt.innerHTML}</p>`, 'you');
    prompt.innerHTML = '';
  }

  // The desktop: the notices, the panel under the bird and the camera.

  function tell(title, body) {
    if (isSkipping) return;
    notice.querySelector('b').textContent = title;
    notice.querySelector('span').textContent = body;
    notice.classList.add('in-sight');
    noticeEnds = time + 3.6;
  }
  function openPop(isOpen) {
    const there = tray.offsetLeft + tray.offsetWidth / 2;
    const left = clamp(there - pop.offsetWidth / 2, 8, Math.max(8, desk.offsetWidth - pop.offsetWidth - 8));
    pop.style.left = `${left}px`;
    pop.style.setProperty('--tip', `${there - left}px`);
    pop.classList.toggle('open', isOpen);
    pop.inert = !isOpen;
    tray.setAttribute('aria-expanded', isOpen);
    if (isOpen) notice.classList.remove('in-sight');
  }
  /** Gets closer to the menu bar, and back. On a small screen everything is already close. */
  const zoom = (isClose) => desk.classList.toggle('close', isClose);

  // The hand.

  const spot = { x: 0, y: 0 };
  const place = () => (hand.style.transform = `translate(${spot.x.toFixed(1)}px, ${spot.y.toFixed(1)}px)`);
  /** The middle of something, in the desktop's own measure, however close the camera is. */
  function middle(target, [across, along]) {
    const [it, all] = [target.getBoundingClientRect(), desk.getBoundingClientRect()];
    const scale = all.width / desk.offsetWidth;
    return { x: (it.left + it.width * across - all.left) / scale, y: (it.top + it.height * along - all.top) / scale };
  }
  async function reach(find, where = [0.5, 0.55]) {
    const from = { ...spot };
    const first = middle(find(), where);
    const far = Math.hypot(first.x - from.x, first.y - from.y);
    isMoving = true;
    await glide(clamp(0.4 + far / 850, 0.5, 1.15), (k) => {
      const to = middle(find(), where);
      const eased = k * k * k * (10 - 15 * k + 6 * k * k);
      // A wrist moves in an arc, not along a ruler.
      const bow = Math.sin(Math.PI * eased) * 0.07;
      spot.x = from.x + (to.x - from.x) * eased - (to.y - from.y) * bow;
      spot.y = from.y + (to.y - from.y) * eased + (to.x - from.x) * bow;
      place();
      hand.classList.toggle('beam', eased > 0.5 && find() === term);
    });
    isMoving = false;
    await wait(0.16);
  }
  async function press(act) {
    hand.classList.add('down');
    await wait(0.1);
    act();
    await wait(0.12);
    hand.classList.remove('down');
  }
  const inPanel = (selector) => () => box.querySelector(selector);
  async function click(selector) {
    await reach(inPanel(selector));
    await press(() => inPanel(selector)().click());
  }

  // The story.

  function reset() {
    log.innerHTML = '';
    prompt.innerHTML = '';
    pull.hidden = true;
    think(null);
    news.list = EARLIER;
    news.arrived = 0;
    ci.go(0);
    ci.jump();
    panel.reset();
    openPop(false);
    zoom(false);
    notice.classList.remove('in-sight');
    hand.classList.remove('down', 'beam');
    spot.x = desk.offsetWidth * 0.56;
    spot.y = desk.offsetHeight * 0.6;
    place();
  }

  async function story() {
    await chapter(0);
    await wait(0.9);
    await type('faça o carrinho lembrar os itens ao voltar');
    await wait(0.35);
    send();
    think('Whistling');
    await wait(1.1);
    speak('Vou ver como o carrinho guarda os itens hoje.');
    await wait(0.5);
    await use('Read', 'src/carrinho/lista.tsx', 0.7, 'Read <b>84</b> lines');
    await wait(0.6);
    await use(
      'Update', 'src/carrinho/guardar.ts', 0.9,
      'Added <b>2</b> lines, removed <b>1</b> line' +
        '<ol class="diff"><li><i>11</i>  export function usarCarrinho() {</li>' +
        '<li class="minus"><i>12</i>-   const [itens, mudar] = useState([])</li>' +
        '<li class="plus"><i>12</i>+   const [itens, mudar] = useState(lerSalvos)</li>' +
        '<li class="plus"><i>13</i>+   useEffect(() =&gt; salvar(itens), [itens])</li>' +
        '<li><i>14</i>    return { itens, mudar }</li></ol>',
    );
    await wait(1);
    await use('Bash', 'npm test', 1.3, 'Tests  57 passed (57)');
    await wait(0.4);
    await use('Bash', 'git push -u origin feat/carrinho && gh pr create --fill', 1.2, 'https://github.com/aurora/aurora-web/pull/214');
    await wait(0.4);
    think(null);
    speak('PR #214 aberto. O carrinho agora volta como a pessoa deixou.');
    pull.hidden = false;
    await wait(1);

    await chapter(1);
    ci.isLive = true;
    zoom(true);
    await until(() => ci.now.state === 'running');
    tell('aurora-web: começou a rodar', 'CI · feat/carrinho');
    if (!isSkipping) sing('started');
    await wait(5.1);

    await chapter(2);
    addNews(news, ARRIVING);
    tell('joao abriu um PR', `${ARRIVING.title} · ${ARRIVING.repo}`);
    if (!isSkipping) sing('pull');
    await wait(1.5);
    await reach(() => tray);
    zoom(false);
    await press(() => openPop(true));
    await wait(1.5);
    await click('.item.new [data-row]');
    await wait(1.5);

    await chapter(3);
    await click('.item.new [data-do="copy"]');
    await wait(1);
    await reach(() => term, [0.42, 0.72]);
    await press(() => openPop(false));
    await wait(0.4);
    await type('revise este PR ');
    await wait(0.2);
    prompt.insertAdjacentHTML('beforeend', PASTED);
    await wait(0.8);
    send();
    think('Weaving');
    await wait(1);
    await use(
      'Bash', 'gh pr diff 128 --repo aurora/aurora-api', 1.1,
      'diff --git a/src/login/limite.ts b/src/login/limite.ts<br><em>… +151 lines (ctrl+o to expand)</em>',
    );
    await wait(1.2);
    think(null);
    speak('O limite funciona. Um ponto: a contagem volta a zero quando o servidor reinicia. Quer que eu comente isso no PR?');
    await until(() => ci.now.state === 'passed');

    await chapter(4);
    zoom(true);
    tell(`aurora-web: passou em ${ci.now.time}`, 'CI · feat/carrinho');
    if (!isSkipping) sing('passed');
    await wait(3.6);
    zoom(false);
    await wait(0.7);
    await type('comente, e faça o merge do 214, o CI passou');
    await wait(0.35);
    send();
    think('Whistling');
    await wait(0.8);
    await use('Bash', 'gh pr comment 128 --repo aurora/aurora-api --body-file nota.md', 0.8, 'https://github.com/aurora/aurora-api/pull/128');
    await use('Bash', 'gh pr merge 214 --squash', 1, '✓ Squashed and merged pull request #214');
    await wait(0.4);
    think(null);
    pull.hidden = true;
    // Seen enough: the bird goes back to being alone on the bar.
    ci.isLive = false;
    ci.go(0);
    ci.jump();
    speak('Pronto: comentário feito e carrinho na main.');
    await wait(4.5);
    await chapter(CHAPTERS);
    mac.go(0);
  }

  mac.go = (n) => {
    turn++;
    waiting = [];
    goal = n;
    ci.isLive = n > 0;
    isSkipping = false;
    reset();
    isSkipping = n > 0 || calm();
    mac.touched = false;
    mac.playing = !calm();
    root.classList.remove('yours');
    story();
    onChange();
  };
  mac.play = (isPlaying) => {
    // The visitor changed things: the chapter starts again, as the hand expects to find it.
    if (isPlaying && mac.touched) return mac.go(mac.chapter);
    mac.playing = isPlaying;
    onChange();
  };

  mac.tick = (dt) => {
    if (mac.playing) {
      time += dt;
      if (ci.isLive && ci.want < 100) ci.want = Math.min(100, ci.want + PACE[mac.chapter] * dt);
      if (time > noticeEnds) notice.classList.remove('in-sight');
      mac.progress = clamp((time - began) / LASTS[mac.chapter]);
      const ready = waiting.filter(({ isReady }) => isReady());
      waiting = waiting.filter((it) => !ready.includes(it));
      for (const { done } of ready) done();
    }
    ci.tick(dt);
    if (calm()) ci.jump();
    if (thinking) {
      const past = time - thinking.start;
      busy.innerHTML =
        `<b>${calm() ? '✻' : SPARKS[Math.floor(past * 8) % SPARKS.length]} ${thinking.verb}…</b> ` +
        `(esc to interrupt · ${Math.floor(past * 4) + 1}s · ↓ ${Math.floor(past * 173) + 20} tokens)`;
    }
  };

  tray.onclick = () => openPop(!pop.classList.contains('open'));
  root.addEventListener('pointerdown', ({ target, isTrusted }) => {
    if (!isTrusted || !desk.contains(target)) return;
    const isOnApp = target.closest('[data-mac="tray"], [data-mac="pop"]');
    if (!isOnApp && !mac.touched) return;
    if (!isOnApp) openPop(false);
    // From here on the mouse is the visitor's.
    mac.touched = true;
    root.classList.add('yours');
    mac.play(false);
  });
  addEventListener('resize', () => {
    if (pop.classList.contains('open')) openPop(true);
    if (!isMoving) place();
  });
  return mac;
}
