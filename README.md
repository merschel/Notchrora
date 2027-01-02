<h1 align="center">Notchrora</h1>

<p align="center">A light and an island at your Mac's notch. It shows what Claude Code is working on, when your next meeting is, what music is playing and what other apps have to say.</p>

<p align="center"><b>English</b> · <a href="README.de.md">Deutsch</a></p>

<p align="center"><img src="docs/bilder/ueberblick.en.webp" width="840" alt="The open island: music, weather and next event at the top, below them a Claude session at step 3 of 5 with usage levels, and two notifications at the bottom"></p>

> **Languages:** Notchrora speaks English, German, Russian and Turkish and follows the language of your Mac. Yours is missing? [Here is how to add it](docs/translating.md).

Notchrora sits at the top center of your screen, at the notch of your MacBook or as a pill on an external monitor. Rest the pointer on it and the island opens.

## What Notchrora can do

- **Keep an eye on Claude Code:** running sessions with status, progress and duration, plus your usage over the last five hours and the week. At the notch, Notchrora covers nothing in your menu bar: northern lights glow around it, their color shows what Claude is doing right now, and they move a little further to the right with every finished step of the plan. When several sessions are working at once, white dots on the left edge show how many. When Claude needs you, the notch grows sideways and tells you why.
- **Answer questions from the island:** when Claude Code asks a single-choice question, you click the answer right there, even if Claude is in front. The question only appears in the chat once you choose “Answer in Claude” or after 45 seconds. “Later” keeps it open in the small island for up to ten minutes.
- **Approve from the island:** allow or deny without switching windows. For risky commands, Notchrora tells you why they are risky and blocks the keyboard shortcut for allowing them.
- **Other coding AIs:** Codex, GitHub Copilot in VS Code, Grok Build (formerly Cursor) and Antigravity can show up the same way. What works with each is listed [below](#other-coding-ais).
- **Calendar:** next event, week view, reminders, and a join button for Zoom, Teams and Meet. If you like, Notchrora tells you when it is time to leave.
- **Notifications:** mirrors what other apps report (Mail, Slack, Chrome and others). A filter decides what may open the island.
- **Music:** controls Spotify from a slim lip at the right edge of the screen, on other devices in your home too if you like. Or whatever else is playing, such as YouTube Music in the browser (Settings → Dock → “Music comes from”).
- **At the bottom of the screen:** your next event in the left corner and your Claude usage in the right one, or next to the Dock if you prefer. There is also a shelf for files.
- **Payments:** when Claude has prepared a checked invoice, the island shows the GiroCode (a payment QR code) to scan with your banking app. Notchrora pays nothing and sends nothing.
- **Workspace:** focus timer, clipboard history, and call recording (audio only) with on-device transcription.
- **To-dos:** your week in columns, with today in full: notes, links (a Jira link shows its ticket number), files and folders, and a deadline. Drag a to-do to another day, take over what was left from yesterday, or hand it to Claude as a new session. On the day of a deadline the island tells you once. The list is kept only on your Mac.
- **Little things:** weather, meeting mode.

<p align="center"><img src="docs/bilder/freigabe.en.webp" width="840" alt="Claude asks for permission: the northern lights glow golden, below it are the command npm test and the buttons for deny and allow"></p>

## Requirements

- macOS 26 (Tahoe) or later
- the Claude app for Mac with the “Code” tab, or Claude Code in the terminal
- Apple's Command Line Tools; if they are missing, the install script opens the dialog for them

## Install

The easiest way is through Claude. Pick a folder in the “Code” tab of the Claude app and write:

> Install Notchrora from the repo `merschel/notchrora` and walk me through the setup. Follow the CLAUDE.md in the repo.

By hand:

```bash
git clone https://github.com/merschel/notchrora.git ~/Notchrora
~/Notchrora/install.sh
```

The script checks the requirements, creates its own signing certificate once, builds the app into `/Applications` and starts it. After that, the setup assistant opens.

## Set up

Everything is optional and can be done later: gear icon at the top right of the open island → Help → “Open setup again”.

| Step | What for | What you do |
|---|---|---|
| Connect Claude | sessions, status and approvals in the island | one click, then restart your Claude sessions |
| Other AIs | Codex, Copilot, Grok Build, Antigravity in the island | click “Connect”; for Codex, confirm the hooks afterwards |
| Calendar | events and reminders | allow full access in the macOS dialog |
| Notifications | notifications from other apps | turn on Full Disk Access for Notchrora, then restart Notchrora |
| Extras | weather location, colors | up to you |

macOS asks for other permissions (location, microphone, system audio, control of Spotify) only when you use the feature.

## Other coding AIs

Notchrora always listens to the hooks that the tool itself offers. That is why not everything works with each of them:

| | working / done | needs you | approve from the island | usage levels |
|---|---|---|---|---|
| Claude Code | yes | yes | yes | yes |
| Codex (ChatGPT app, terminal, VS Code) | yes | for approvals | yes | no |
| GitHub Copilot (VS Code, terminal) | yes | for questions; for approvals reliably only in the terminal | no | no |
| Grok Build, formerly Cursor | yes | only on errors | no | no |
| Antigravity | yes | for questions and errors | no | no |

After connecting, Codex asks once whether it should trust Notchrora's hooks: in the ChatGPT app under Settings → Hooks, in the terminal with `/hooks`. When an approval is waiting there, it appears in the island first; after 45 seconds without an answer, or with “View in Codex”, Codex asks by itself. Tasks in the cloud do not run on your Mac and therefore do not show up.

These four connections are new. Codex has been tested with the ChatGPT app; the other three only follow the vendors' documentation so far (as of December 2026).

## Privacy

Notchrora has no server of its own, no account and no usage statistics. These features talk to the outside world:

| Feature | Where to | What |
|---|---|---|
| Weather | Open-Meteo | the place you enter and its rounded coordinates |
| Time to leave | Apple Maps | the address of the event and your location |
| Open route | Google Maps in the browser | the address of the event, only after you click |
| Spotify devices | Spotify | sign-in with your own client ID, playback commands |
| Cover art | Spotify's image server | fetches the picture for the current track |
| Sonos | your Wi-Fi | search for speakers, playback commands |
| Transcript | Apple | downloads the speech model once; the recording stays on your Mac |
| Claude usage | Anthropic, through the installed Claude Code | queries your usage levels, runs by itself as soon as Claude Code is there |
| File, task or to-do for Claude | Claude app | whatever you hand over yourself |

This is stored on your Mac:

- `~/.claude/settings.json`: connecting to Claude adds hook entries. Before that, a one-time backup `settings.json.vor-notchrora` is created; entries from others stay in place.
- `~/Library/Application Support/Notchrora/todos.json`: your to-dos, readable only for your user.
- Likewise, only if you connect them: `~/.codex/hooks.json`, `~/.copilot/hooks/notchrora.json`, `~/.cursor/hooks.json` and `~/.gemini/config/hooks.json`.
- `~/Library/Application Support/Notchrora/`: hook scripts, short-lived events, filter rules and the Spotify sign-in (readable only by your user account). The hooks leave out prompts, file contents and tool output. For an approval, the folder briefly holds what you are asked to allow, that is, the command or the tool's details; for a question from Claude, its wording and the possible answers. Notchrora deletes these files as soon as it has read them.
- `~/Claude/Notchrora/Zahlungen/`: open payments as JSON files, only if you put them there or have them put there. “Done” moves them to the Trash.
- `~/Library/Logs/Notchrora.log`: a log without names of events, projects or files, at most two files of 1 MB.
- `~/Documents/Notchrora Mitschnitte/`: recordings and transcripts, only if you record something yourself.
- Login keychain: the self-made certificate “Notchrora Dev”.

**Recordings:** only record when everyone involved has agreed beforehand. In Germany, secretly recording non-public conversations is a criminal offense (Section 201 of the Criminal Code). Other countries have their own rules.

## Good to know

In three places, Notchrora uses interfaces that nobody guarantees: the Notification Center database, the session links of the Claude app and the usage query of Claude Code. An update of macOS or Claude can break these features for a while. The risk detection for approvals is an aid and does not replace looking at the command.

## Update and remove

```bash
cd ~/Notchrora && git pull && ./install.sh
```

```bash
~/Notchrora/uninstall.sh
```

The second script removes the hooks from Claude Code and the other coding AIs, deletes the app and tells you what is left behind.

## Contributing

Notchrora is a Swift package using AppKit and SwiftUI and is built without an Xcode project. How to build and test is described in [CONTRIBUTING.md](CONTRIBUTING.md), the architecture and all known pitfalls in [CLAUDE.md](CLAUDE.md) (in German). Please write bug reports and pull requests in English. Please report security issues confidentially, see [SECURITY.md](SECURITY.md).

## License

Notchrora grew out of a project by Dennie Trost and is developed independently here. It is available under the [MIT License](LICENSE). The Geist typeface is available under the [SIL Open Font License](Resources/Geist-OFL.txt).

Notchrora is an independent project and is not affiliated with Anthropic, Apple, Spotify, Sonos, Google, OpenAI, Microsoft, GitHub or xAI. All trademarks belong to their owners.
