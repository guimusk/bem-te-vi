# Bem-te-vi site

The page for `bemtevi.serkover.com`, in Portuguese. Plain HTML, CSS and JavaScript, with no build step.

| File | What it holds |
| --- | --- |
| `public/index.html` | The page |
| `public/style.css` | Its styles, for light and dark |
| `public/page.js` | Puts the page together: the bar, the sections, the notices and the menu bar icon |
| `public/mac.js` | The MacBook at the top: Claude Code at work, the pointer that clicks, and the story in five chapters |
| `public/panel.js` | The app's panel, working on made-up news: a port of `PanelView.swift`, `Buttons.swift`, `CopyButton.swift` and `Clip.swift` |
| `public/usage.js` | In that panel, today's tokens and what is left of each plan: a port of `UsageView.swift`, `Usage.swift` and `Limits.swift` |
| `public/load.js` | In that panel, how the Mac is and who weighs on it: a port of `LoadView.swift` and `Load.swift` |
| `public/symbols.js` | The icons of the panel |
| `public/insights.js` | The year in views: the map of contributions, the rhythm, projects, CI and pull requests. A port of `Analytics.swift`, `AnalyticsView.swift` and `AnalyticsCharts.swift` |
| `public/day.js` | Today's chart inside those views, a port of `CommitsChart.swift` |
| `public/run.js` | A run, from the queue to the result. The page follows one, and the MacBook has its own |
| `public/rail.js` | The bar of that run, which can be dragged |
| `public/sounds.js` | The bird's gesture for each sound, a port of `Act.swift`, and how to play them |
| `public/bird.js` | The bird, a port of `Pose.swift` and `Shapes.swift` |
| `public/bar.js` | The menu bar icon in its five styles, a port of `BarAnimator.swift` and `BarDrawing.swift` |
| `public/song.wav`, `public/sounds/` | The song and the other sounds, the same as in the app at half the sample rate |
| `public/icon.svg` | The tab icon |
| `public/claude.svg`, `public/codex.svg` | The marks of the coding agents, the same files as in the app |
| `wrangler.jsonc` | The Cloudflare Worker that serves `public/` |

People, projects and runs are made up. The page shows only what the app does today: when a screen, a
rule or a drawing changes in the app, change it here too.

Preview: `python3 -m http.server 4353 --directory site/public`.

Publish (Cloudflare): `npx wrangler deploy --config site/wrangler.jsonc`.
