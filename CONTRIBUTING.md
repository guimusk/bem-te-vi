# Contributing to Bem-te-vi

Thanks for helping! This guide covers how to set up the project, what we expect from a change and
how to get it merged.

## Setup

1. macOS 15 or later with Xcode 16 or later.
2. Clone the repository and build once: `./build.sh` (`JOBS=2 ./build.sh` on a busy Mac).
3. Run the tests: `scripts/test.sh`. They never touch the network, your login or the speakers.

You don't need a GitHub login to work on the interface. Build the demo with `./build.sh debug` and
open one of its scenes, all with made-up people and projects:

```bash
open -n "dist/Bem-te-vi (debug).app" --args -demo running
```

| Scene | What it shows |
| --- | --- |
| `quiet` | A day without commits so far |
| `reading` | The analytics while they are read |
| `idle` | Nothing running (any other name does the same) |
| `running` | A run under way and another in the queue |
| `woodpecker` | Runs of Woodpecker, which has no steps to show |
| `finishing` | A run that ends 10 seconds after opening |
| `failed` | The last run failed |
| `sing` | A teammate merges, and the bird sings, within a minute or so |
| `empty` | The first time the app opens |
| `partial` | One of the repositories can't be read |
| `low`, `limit` | GitHub's request limit near the end, and at the end |
| `offline`, `login` | No connection, and `gh` without a login |

More options, in any combination:

| Option | What it does |
| --- | --- |
| `-sound NO` | The bird moves without a sound |
| `-panel light`, `-panel dark` | Opens the panel in a loose window. `-panel bar` clicks the icon |
| `-open a1`, `-open 1-1` | Starts with that item open |
| `-inDock NO` | Only in the menu bar, without the Dock icon and its window |
| `-page projects`, `-page commits`, `-page usage`, `-page mac` | Starts on that page |
| `-settings general` | With `-panel light` or `dark`, shows that section of the settings: `general`, `alerts`, `projects`, `commits`, `usage`, `mac`, `icon` or `account` |
| `-analytics year` | With `-panel light` or `dark`, shows that view of the analytics: `year`, `rhythm`, `projects`, `runs`, `pulls` or `today` |
| `-team YES`, `-period 91`, `-in aurora/aurora-web` | With `-analytics`, whose work, how far back (`30`, `91` or `364`) and in which project |
| `-tab reach`, `-search text`, `-expanded aurora/aurora-web` | With `-page projects`, what is open in it |
| `-chart hours`, `-who me`, `-against week` | How the commits start: `climb` or `hours`; `all`, `me` or `team`; `yesterday`, `week` or `nothing` |
| `-mates lia,joao`, `-in aurora/aurora-web`, `-outside YES`, `-likeGitHub YES` | The teammates to compare, the project that counts, the ones outside the list, and counting like GitHub with `-who me` |
| `-usage both` | The tokens of the coding agents: `both`, `claude`, `codex`, `empty`, `counting`, `absent`, or `real` to count what is on this Mac |
| `-limit week` | With `-usage`, how much is left: `week`, `five`, `low`, `spent`, `old` or `waiting` |
| `-load normal` | Who weighs on the Mac: `normal`, `hot`, `slowed`, `paused`, `tight`, `calm`, `reading`, or `real` to look at this one. In `real`, slowing down and pausing are real too |
| `-filter YES`, `-all YES` | With the filter open, and with the whole list of the team |
| `-english YES` | With `-open a1`, that item is in English, to see it being translated |
| `-snapshot file.png -wait 3` | With `-panel`, saves a picture of it after 3 seconds and quits |
| `-icons file.png` | Draws the menu bar icon in its five styles and several situations |
| `-listeners file.txt` | Lists the apps using the microphone, to check the silence in calls |

## Making a change

- **Open an issue first** for anything bigger than a small fix, so we can agree on the approach.
- **Keep pull requests focused**: one change per PR, with a description of what and why.
- **Match the surrounding code**: SwiftUI views, `@MainActor` models, small helpers, and comments
  that explain *why*, not *what*. Code and comments are in English; the app's text is in Brazilian
  Portuguese. Run `swift format --in-place --recursive Package.swift Sources Tests` before
  committing: CI checks the format.
- **Keep decisions testable**: what counts as news, when the bird sings and how often to read GitHub
  live in `BirdCore`, away from the interface, the network and the sound.
- **Add or update tests** for logic you touch. The suite uses Swift Testing (`import Testing`).
- **Check it builds and the tests pass**: `swift build` and `scripts/test.sh`. For UI changes,
  include pictures of the demo in light and dark. For the Claude Code extension,
  `claude plugin test Resources/claude-extension`.
- **Keep it light**: the app is open all day. A new request to GitHub has to be worth its share of
  the limit, and nothing should animate while there is nothing to say.
- **Privacy is a feature**: over the network the app only reads, and only from GitHub, and it never saves or logs the
  token or repository names. From the Mac it reads only what the person turns on, and keeps numbers, never text. It touches a program only after a click, and always brings it back. It shows work, not people: no rankings, goals or "last seen", and no history
  of anyone but the person using it: in Análises, the team is always everyone together. Call out any change that reads
  something new.

### The bird and its song

The face, the beak and the sound share one timeline. If you change when a note starts in
`tools/song.py`, change `Performance.notes` in `Sources/BirdKit/Pose.swift` too; a test compares the
sound file with the beak. The other sounds come
from `tools/sounds.py`, and their gestures from `Sources/BirdKit/Act.swift`: change them together. Both tools
explain at the top how to turn what they write into the files of the app.
`Tests/BirdKitTests/Fixtures/frames.json` holds the approved frames of the
animation, so that nobody changes the face by accident.

## Commit messages

Use the [Conventional Commits](https://www.conventionalcommits.org) style, in English, for example
`feat(song): sing when a pull request is merged` or `fix(panel): scroll a long list`.
No co-author or "generated with" trailers.

`scripts/ship.sh` does the whole round and checks the convention at each step:

```bash
scripts/ship.sh setup                                   # once: check every commit message
scripts/ship.sh branch fix/quiet-in-calls
git add -p
scripts/ship.sh commit "fix(song): stay quiet in calls" body.txt
scripts/ship.sh push
scripts/ship.sh pr                                      # title and description from the commit
scripts/ship.sh merge 42                                # maintainers: squash once checks pass
```

## Reporting bugs

Use the bug report template. Never paste tokens, and hide the names of private repositories in text
and screenshots.
