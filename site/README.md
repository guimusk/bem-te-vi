# Bem-te-vi site

The page for `bem-te-vi.serkover.com`, in Portuguese. Plain HTML, CSS and JavaScript, with no build step.

| File | What it holds |
| --- | --- |
| `public/index.html` | The page |
| `public/style.css` | Its styles, for light and dark |
| `public/page.js` | The demos: the team's news, the run you can drag and the app's panel |
| `public/bird.js` | The bird, a port of `Pose.swift` and `Shapes.swift` |
| `public/bar.js` | The menu bar icon in its four styles, a port of `BarAnimator.swift` and `BarDrawing.swift` |
| `public/song.wav` | The song, the same as in the app at half the sample rate |
| `public/icon.svg` | The tab icon |
| `wrangler.jsonc` | The Cloudflare Worker that serves `public/` |

People, projects and runs are made up. The page shows only what the app does today: when a screen, a
rule or a drawing changes in the app, change it here too.

Preview: `python3 -m http.server 4353 --directory site/public`.

Publish (Cloudflare): `npx wrangler deploy --config site/wrangler.jsonc`.
