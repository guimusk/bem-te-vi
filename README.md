<div align="center">
  <img src="docs/bird.png" alt="The Bem-te-vi bird turns its face, sings and looks back at you" width="128" height="128">

  <h1>Bem-te-vi</h1>

  <p>A bird in your Mac's menu bar that sings when a teammate pushes something to GitHub,<br>
  and keeps an eye on GitHub Actions for you.</p>

  <p>
    <a href="https://github.com/guimusk/bem-te-vi/actions/workflows/ci.yml"><img src="https://github.com/guimusk/bem-te-vi/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-f7c325" alt="MIT license"></a>
    <img src="https://img.shields.io/badge/macOS-15%2B-0d0d0d" alt="macOS 15+">
    <img src="https://img.shields.io/badge/Swift-6-F05138" alt="Swift 6">
  </p>
</div>

The *bem-te-vi* (great kiskadee) is a bird found all over Brazil, and its song sounds like its
name: "bem te vi", *I saw you well*. Here it sits in the menu bar looking at you. When a teammate
pushes a commit, opens a pull request or merges one, it turns its face, sings softly and looks
back. One click shows who did what, and what is running on GitHub Actions or Woodpecker.

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
    <img src="docs/panel-light.png" alt="The panel: today's commits in a chart, what the team pushed last, and the last runs that finished" width="420">
  </picture>
  <p><sub>Made-up people and projects, from the app's own demo.</sub></p>
</div>

> **Language note:** for now the app's interface is only in Portuguese (Brazil). Code, comments and
> docs are in English.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Privacy](#privacy)
- [Limits](#limits)
- [Development](#development)
- [Project layout](#project-layout)
- [Contributing](#contributing)
- [License](#license)

## Features

**Your team**
- The bird sings, and a notification says who did what: pushed a commit or a new branch, rewrote a
  branch, opened a pull request or merged one. Click it to open GitHub.
- The panel lists the latest four, with the title of the commit or pull request.
- Pushing a branch and opening its pull request count as one thing, and bots are left out.
- Your own pushes are silent, unless you ask for them.
- Written in English? Open the item and it is translated into Portuguese, with a note saying so and a way back
  to the original. macOS does it on the Mac itself; if it needs to download the language first, it asks. Turn it
  off in **Ajustes** (Settings).

**Your choice of projects**
- **Projetos** (Projects) lists every repository your account can read, the most recent first. Search,
  filter by owner and check the ones you want. Someone else's public project? Paste its link.
- For each project, pick what to do with commits, pull requests, merges and CI: leave it out, only
  show it in the panel, or notify you as well. One click copies the choice to all of them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/projects-dark.png">
  <img src="docs/projects-light.png" alt="The projects within reach, with a search field. One of them is open, with a choice for commits, pull requests, merges and CI" width="420">
</picture>

**In the Dock too**
- The Dock icon opens the panel in a window that stays in sight, on another display for example, and shows
  how many runs are going or waiting.
- Prefer only the menu bar? Turn off **Mostrar no Dock** (Show in the Dock) in **Ajustes** (Settings).

**A sound for each moment**

| What happened | What you hear |
| --- | --- |
| A commit | The song, "bem-te-vi" |
| A pull request | A woodpecker knocking |
| A merge | Two birds meeting on the same note |
| A run started | Two small feet landing on a roof tile, soft and half as loud |
| A run passed | The song climbing |
| A run failed | A twig snaps and the note falls |

- The bird moves in a different way for each one. In **Ajustes** (Settings) you can listen to them and turn
  off the ones you don't want.
- Quiet while an app is using the microphone, probably in a call. You can also pick quiet hours:
  notifications still show up, without any sound. Focus hides the notification, but not the sound: macOS
  doesn't tell the app when it is on.
- Never two at once: the most important goes first, and a failure is the most important of all. The same
  person and branch is heard once every 5 minutes, and sounds that matter the same stay at least 20 seconds
  apart. In between, the bird moves without a sound.
- Made from scratch by [`tools/song.py`](tools/song.py) and [`tools/sounds.py`](tools/sounds.py): no recording
  was used.
- With Reduce Motion on, the bird changes its pose without the animation.

**Today's commits**
- How many commits reached the main branch today, in a chart you pick: **Subida** (the climb through the day) or
  **Hora a hora** (hour by hour).
- Compared with yesterday or the same day of last week, always up to the same time of day.
- Everyone together, only yours, or yours beside up to four teammates you choose. In all the projects or only in
  some of them.
- Only yours can also count like your GitHub profile: with your merges and the pull requests and issues you opened,
  in every project.
- A page with how much each person and project did, and a number beside the bird if you want it.
- **Ver mais** (See more) opens up to the last 60 things the team did, not only the latest four, to filter by
  person.

**Análises (Analytics)**
- A window of its own, opened from the panel or the Dock, with your numbers or the whole team's together, in one
  project or in all of them.
- The year in a heat map, by month and, for the day you pick, by project. Yours come from your GitHub profile.
- The hours and weekdays when the work happens, and which projects and kinds of work it goes to.
- GitHub Actions: how many runs passed, how long they take and where they fail.
- Pull requests: how many were opened and merged, and how long the merge takes.

**Uso de IA (AI usage)**
- How many tokens Claude Code and Codex used today on this Mac, by hour and by project.
- Counts what was sent for the first time and what was written. What is read again from the cache is told apart,
  because it would hide everything else.
- How much of the plan's limit is left, when it renews and, if it won't last at this pace, when it ends. Codex writes it
  in its own sessions. Claude Code tells it through a small extension the app adds when you ask.
- With 20% or less left, the menu bar says so beside the bird, and the panel at the top.
- Off until you turn on each one in **Ajustes** (Settings), under **Uso de IA**. See [Privacy](#privacy) for what is
  read.

**Este Mac (this Mac)**
- How busy the processor is, whether there is memory to spare and whether the Mac is hot.
- Who weighs the most, in words you know: "Testes do aurora-web" instead of six processes called `node`. What Claude
  Code or Codex started is apart from them.
- **Desacelerar** (slow down) leaves a task only with what the others don't use. It goes on working, only slower, and is
  back to normal with a click or when the app closes. Nothing happens without a click.
- **Pausar** (pause) stops tests, servers, builds and what you started in a terminal right where they are, and
  **Continuar** lets them go on. It asks first, says so in the menu bar while something is paused, and everything goes on
  when the app closes. Off until you choose it in Ajustes.
- Never offered for macOS, the app in use, whoever is using the microphone, terminals, editors, Claude and Codex, databases
  and file copies.
- When the Mac gets hot, a thermometer shows up beside the bird, and the panel says who weighs the most.
- Off until you turn it on in **Ajustes** (Settings), under **Este Mac**.

**GitHub Actions**
- What is running and queued, with the current step, how many are done, the time and the machine.
- The last runs that finished, with the result and how long they took.
- Click any item to open its details in place: the message, commits and files of what a teammate did, or each
  job of a run and the step where it failed. From there, one button opens it on GitHub (⌘-click goes straight).
- For a pull request or a merge, another button copies its title, a short summary and the link, ready to paste to
  someone (⌥-click copies only the link).
- The menu bar icon shows how far each run is and, for a few seconds, how it ended.
- Notifications when a run finishes (always, only when it fails or never) and when it starts.
- When it can't read GitHub, it says so instead of claiming that nothing is running.
- Runs of [Woodpecker](https://woodpecker-ci.org) too, with no other login: it writes how each one goes on the
  commit, and the app reads it from GitHub. They show the result, the time and a link, but not the steps.
- What the clock starts, on either of them, only makes a sound when it fails.

The icon comes in five styles. Pick one in **Ajustes** (Settings):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/styles-dark.png">
  <img src="docs/styles-light.png" alt="The five styles in Settings: a colored bar beside the bird, a ring around the bird, the bird glancing at a number, a ring beside the bird and eggs beside the bird" width="492">
</picture>

| Style | How it shows the runs |
| --- | --- |
| **Trilho** (rail) | A colored bar for each run, up to three, that moves forward with every step. The easiest to see from afar, and the one it starts with |
| **Anel no rosto** (ring on the face) | One stretch of the ring for each run. Takes the least room |
| **De olho** (keeping an eye) | The bird glances at the number of runs from time to time |
| **Anel ao lado** (ring beside it) | The bird stays still, and a ring closes beside it |
| **Ovinhos** (little eggs) | One egg for each run, filling up as the steps go by |

Each result has its own sign, not only a color. The icon stays still while nothing is running, with
Reduce Motion on and in Low Power Mode.

## Requirements

- macOS 15 (Sequoia) or later.
- Xcode 16 or later, to build it. There is no ready-made download yet.
- The [GitHub CLI](https://cli.github.com) (`gh`), logged in to an account that can read the
  repositories you want to follow.

## Getting started

```bash
gh auth login                    # only if you haven't yet
git clone https://github.com/guimusk/bem-te-vi.git
cd bem-te-vi
./build.sh
open dist/Bem-te-vi.app
```

Click the bird, choose **Escolher projetos** (Choose projects) and check the ones you want to follow.
macOS asks once whether Bem-te-vi may show notifications.

To keep it, move `dist/Bem-te-vi.app` to Applications and turn on **Abrir junto com o Mac** (Open
with the Mac) in **Ajustes** (Settings).

On a MacBook with a notch, menu bar icons that don't fit are hidden behind it. If you can't find the
bird, hold <kbd>⌘</kbd> and drag a few other icons out of the menu bar, or use the icon in the Dock.

## Privacy

- **Over the network it only reads, and only from GitHub.** The app talks to `api.github.com` and to nothing else. It
  has no server, no account of its own and no analytics.
- **It never saves your login.** It asks `gh` for the token you already have on this Mac, keeps it in
  memory and sends it only to GitHub.
- **It lists your repositories only when you open Projetos**, to let you pick. That list is held in
  memory and never saved.
- **It reads the details of a commit or pull request only when you open one.** They are held in memory too.
- **It reads older work only while Análises is open**, and only as far back as you look. Of each commit, run and pull
  request it keeps the project, the time, the kind or result and whether it was yours, never whose it was. It is held
  in memory and gone when you quit.
- **It counts tokens only if you turn it on**, in Ajustes, Uso de IA. It then reads the session files Claude Code and
  Codex already keep on this Mac (`~/.claude/projects` and `~/.codex/sessions`) and keeps the number of tokens, the
  time and the project's name, found by the folder and its `.git`. The conversations are in the same files: their text
  is dropped as each line is read, and never saved, logged or sent. The count is held in memory and gone when you quit.
- **It learns Claude Code's limit only if you turn it on**, in the same place. The app then puts a small extension in
  `~/.claude/skills/bem-te-vi` ([its source](Resources/claude-extension/hooks/register.ts)). After each answer, Claude
  Code runs it and it writes how much of the limit is used and when it renews, nothing else, in
  `~/Library/Application Support/Bem-te-vi`. No login is read, nothing is asked over the network and your own settings
  aren't touched. Turning it off deletes both.
- **It looks at the programs that are open only if you turn it on**, in Ajustes, Este Mac. It asks macOS for the name, the
  processor time and the memory of each one. For developer tools it also takes the folder, to find the project's name, and
  looks for the names of known tools in the first four words of the command, keeping only which one it was. macOS hands
  over the program's environment variables in the same answer: they are never looked at. It is all held in memory.
- **It touches a program only when you click Desacelerar or Pausar**, and only yours. What it slowed or paused is written
  in its preferences, as process numbers, so that it can put everything back the next time it opens, even after a crash.
  When a paused task is running in a terminal, the shell of that tab is paused with it, so that it doesn't notice.
- **Translations are made by macOS on this Mac.** The text goes nowhere else.
- **It keeps almost nothing.** The projects you follow, the teammates you compare with and your settings
  stay in the app's preferences on this Mac. What the team did is held in memory and gone when you quit.
- **It isn't for watching people.** There are no rankings, goals or "last seen", and no history of anyone but
  you: in Análises, the team is always everyone together. One page
  counts each person's commits until this hour, in alphabetical order, beside yesterday or last week. The chart
  only puts teammates side by side when you pick them. All of it is what GitHub already shows you.

See [SECURITY.md](SECURITY.md) for what we care about most.

## Limits

- It asks GitHub about the team every minute, so the song can come up to a minute or so after the
  push. Runs are read every 30 seconds, or every 12 while something is running.
- GitHub allows 5,000 requests an hour for each person, shared with everything else that uses `gh`.
  Answers that didn't change don't count. When little is left, the app slows down; near the end, it
  stops until the limit renews and says so.
- Each repository is read with up to three requests per round, so it is meant for the handful of
  projects you work on, not for a whole organization. The most it follows is 50. Topics you leave out
  aren't read.
- Commits are counted when they reach the main branch, without the merge ones. They have a limit of their own at
  GitHub, apart from the one above, and each round is a single small request while nothing changed. Up to a
  thousand a day in each project.
- Counting like GitHub leaves out the reviews you sent and the repositories you created, and doesn't skip forks. So
  the number may be a little different from your profile's.
- A commit whose e-mail isn't linked to a GitHub account counts in the total, but under no one's name.
- In Análises, the first look at many projects takes a while, up to a few minutes for a whole year: GitHub gives a
  hundred commits at a time. After that, only what is new is read. It stops when a fifth of the limit is left.
- The runs in Análises are the ones of GitHub Actions, without Woodpecker's, and the time of a run includes its wait.
- News more than 10 minutes old, after the Mac sleeps for example, joins the list without a song.
- Woodpecker is read on the last commits of the branches pushed most recently, and only when it writes them
  under its usual name, `ci/woodpecker`.
- The tokens are the ones of sessions on this Mac, from the files each agent writes. Their format isn't documented and
  may change. The first count of a busy day takes a few seconds, and then only what is added is read.
- Codex is counted by what its source code writes, and hasn't been checked against a real session yet. The same goes
  for its limit.
- The limits are as fresh as the last answer on this Mac: what you use elsewhere shows up only with the next one. Claude
  Code tells its limit only in subscription plans, and only in sessions opened after you turned it on.
- The processor's share is of the whole Mac, with all its cores: 100% is everything busy. It may differ a little from
  Activity Monitor, where 100% is one core. macOS doesn't tell what its own services use one by one, so they are together.
- With the panel closed, nobody weighs anything: only macOS's own notices of heat and memory are heard. If something is
  slowed down, the app looks every 30 seconds, to know what to put back.
- Slowing down frees the processor, not the memory. The same goes for pausing.
- What waits for a paused task may give up: a test with a time limit, or an agent that is running it. If the app crashes,
  what was paused stays so until it opens again. In tmux, which wakes the shell up, the task goes on in the background:
  `fg` brings it back.
- Only github.com for now, not GitHub Enterprise Server. A pull request from a fork shows up when it
  is opened, but later pushes to the fork don't.

## Development

```bash
swift build                      # debug build
scripts/test.sh                  # tests (works with Xcode or with only the Command Line Tools)
./build.sh                       # release build and app bundle
./build.sh debug                 # a separate app that also has the demo screens
open -n "dist/Bem-te-vi (debug).app" --args -demo running
```

The demo uses made-up people and projects and never talks to GitHub: it is the way to work on the
interface. [CONTRIBUTING.md](CONTRIBUTING.md) lists its scenes and how to take pictures of them.

The bird is drawn in code, from the same outlines in the menu bar, the panel and the app icon:

```bash
swift run birdtool frames /tmp/frames.png    # frames of the animation, side by side
swift run birdtool song docs/bird.png        # the animated picture at the top of this page
```

## Project layout

```
Sources/BirdKit/         The bird
  Pose.swift             The face at each moment of the song
  Act.swift              The bird's gesture for each of the other sounds
  Shapes.swift           The outlines for a pose: a striped ball that can turn
  BirdDrawing.swift      Draws them, in color or in a single color for the menu bar
  BarStyle.swift         The five styles of the menu bar icon
  BarScene.swift         What the icon has to show: the runs and how they ended
  BarAnimator.swift      The movement from one situation to the next
  BarDrawing.swift       Draws the icon
  BarDemo.swift          The sample of each style in Settings
Sources/BirdCore/        What the app knows, without any interface
  GHToken.swift          Asks gh for the login
  GitHubClient.swift     Requests to GitHub and what its answers mean
  Models.swift           Runs, their progress, errors and the request limit
  Commits.swift          Today's commits: what to show of them, and the numbers of the chart
  CommitsMonitor.swift   Follows the commits that reach the main branches
  GraphQL.swift          The questions about commits, many projects in one request
  Analytics.swift        The numbers of each view of the analytics
  AnalyticsQueries.swift What the analytics ask GitHub, and what the answers mean
  AnalyticsReader.swift  Reads the older work, a piece at a time
  Usage.swift            Today's tokens of the coding agents: what is kept of their files, and the numbers shown
  UsageReader.swift      Reads those files, only today's part and then only what is added
  UsageMonitor.swift     Counts again when macOS says a file changed
  Limits.swift           How much is left of each plan, and the extension that lets Claude Code tell it
  Load.swift             Who weighs on the Mac: from processes to tasks, and which are never touched
  LoadReader.swift       Asks macOS about the processes, slows them down and brings them back
  LoadMonitor.swift      Looks again while the panel is open, and hears when the Mac gets hot
  Follow.swift           The projects on the list, and what the person wants from each
  Catalog.swift          The projects within reach, to pick from
  Monitor.swift          Follows GitHub Actions and Woodpecker
  Woodpecker.swift       Turns what Woodpecker writes on a commit into runs
  TeamMonitor.swift      Follows what the team pushes
  Team.swift             What counts as news
  Sounds.swift           Which sound each thing makes, and when to stay quiet
  Clip.swift             What the copy button takes
  Details.swift          What is behind a news item, read when it is opened
  Alerts.swift           Which runs are worth telling about, and the quiet hours
  Rules.swift            What changed between two reads, how often to read, and wording
Sources/BemTeVi/         The app
  App.swift              Entry point, settings and what to announce
  StatusItem.swift       The menu bar icon
  PanelView.swift        The panel
  CommitsView.swift      Today's commits in the panel, their page, filter and settings
  CommitsChart.swift     The two charts, drawn by hand
  UsageView.swift        The tokens and the limits in the panel, their page and settings
  LoadView.swift         This Mac in the panel, its page and settings
  AnalyticsWindow.swift  The window of the analytics
  AnalyticsView.swift    Its six views
  AnalyticsCharts.swift  Their heat maps, columns and bars, drawn by hand
  DetailsView.swift      What an open item shows
  Buttons.swift          The app's buttons, choices and switches, and how things move
  ScrollBar.swift        The app's thin scroll bar, the same with a mouse or a trackpad
  CopyButton.swift       The copy button, and GitHub's mark
  ProjectsView.swift     Where the projects are picked
  PanelWindow.swift      The panel in a window, opened from the Dock
  SettingsWindow.swift   The window of the settings
  SettingsView.swift     The settings, by sections in a sidebar
  SettingsRows.swift     The cards and rows the sections are made of
  Theme.swift            The colors, for light and dark
  BarStylePicker.swift   The choice of icon style
  BirdView.swift         The panel's bird
  Singer.swift           Moves the bird with each sound, and stays quiet in calls
  Notifier.swift         Notifications
  Demo.swift             The demo, only in debug builds
Sources/birdtool/        Draws the app icon and pictures of the bird
Tests/                   Swift Testing suites
scripts/                 Test runner and commit helper
tools/song.py            Makes the song
tools/sounds.py          Makes the other sounds
site/                    The project's page, in Portuguese
```

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) to get set up, and the
[Code of Conduct](CODE_OF_CONDUCT.md). Found a security issue? See [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE) © Guilherme Kollet

The Claude mark belongs to Anthropic and the Codex mark to OpenAI. They are here only to tell which tool each number is
about. Bem-te-vi isn't made or endorsed by either of them.
