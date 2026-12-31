# Security Policy

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's **Report a vulnerability** button in the
repository's Security tab to send a private report, and include steps to reproduce.

## What matters most here

Bem-te-vi uses the GitHub login that `gh` keeps on your Mac, which can often do much more than read.
So we especially care about:

- **The token leaking**: to a file, a log, a crash report or any address other than
  `https://api.github.com`. It is asked from `gh auth token`, kept in memory only and never follows a
  redirect to another host.
- **The app changing something on GitHub.** It only makes `GET` requests; any other kind is a bug.
- **Private names leaking**: repositories, branches, people and titles never leave the Mac and never
  reach the system log.
- **Conversations leaking.** With Uso de IA on, the app reads the files where Claude Code and Codex keep their
  sessions, which may hold anything you typed or they opened. Only the number of tokens, the time and the
  project's name may be kept, and only in memory. It never reads their logins.
- **The Claude Code extension doing more than it says.** Added only when the person asks, it may write the
  percentages and times of the plan's limit in one file on this Mac. It never looks at prompts, answers, tools or files.
- **The app touching a program nobody asked it to.** With Este Mac on, it may slow down or pause one of the person's own
  programs, only after a click, and has to bring it back. Pausing is off until chosen and is only for tests, servers,
  builds and what was started in a terminal, with the shell that waits for it. It never ends one.
- **Commands or environment variables leaking.** To name a task, it looks for known tools in the first words of a
  command, which may hold a password. Only which tool it was may be kept, and the environment is never looked at.
- **Text from GitHub being trusted.** Titles, branches and names are written by other people. They are
  only ever shown as text, and only `https://github.com` links are opened.

## What it doesn't protect against

- Malware running as your user. It could ask `gh` for the token by itself.
- Someone using your unlocked Mac: the panel shows what your account can read.
