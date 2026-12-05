<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="OpenHabits icon">
</p>

<h1 align="center">OpenHabits</h1>

<p align="center">
  <strong>Build better habits, one small step at a time.</strong><br>
  A habit tracker built around <em>Atomic Habits</em>, that keeps your data on a server you own.
</p>

<p align="center">
  iPhone · iPad · Mac · Windows · Linux
</p>

<p align="center">
  <img src="docs/images/mac-habits.png" width="820" alt="OpenHabits on a Mac, showing today's habits">
</p>

> **This is a beta.** OpenHabits is still in its 0.x releases, so expect a few rough edges. Ideas and bug reports are very welcome in [Issues](https://github.com/Veggies/openhabits/issues).

## What it does

- **Check in each day.** Tick off what you did, or for habits you're breaking, the days you stayed clear.
- **Start small, then grow.** Begin with a tiny version; every couple of weeks the app asks whether it's time for a little more.
- **Never miss twice.** One missed day won't break your streak, and the app nudges you before a second.
- **See how it's going.** A square for every week, and a plain summary of each habit.
- **Look back each week.** A short weekly review, and a scorecard of the habits you already have.
- **Built around Atomic Habits.** Who you want to become, and the four laws, for every habit.
- **Tasks for one-off to-dos.** List what's due today, coming up or someday, or sort it into an Eisenhower matrix by what's important and what's urgent. Today's tasks show alongside your habits.
- **Focus timer, reminders and your calendar.** A focus timer with breaks, a nudge at each habit's time, and your habits in your calendar app.
- **Ask an AI agent how it's going.** The app works as a command too, so an agent can look over your habits, suggest changes, and check in, plan habits or add tasks when you ask it to.
- **Your data, on your own server.** Each person in your household gets a private account, and it works away from home too.

<table>
<tr>
<td align="center"><img src="docs/images/mac-tasks.png" alt="Tasks sorted into the Eisenhower matrix"><br><sub>Tasks, in the Eisenhower matrix</sub></td>
<td align="center"><img src="docs/images/mac-progress.png" alt="Progress"><br><sub>Progress, week by week</sub></td>
</tr>
<tr>
<td align="center"><img src="docs/images/mac-checkin.png" alt="A size check-in"><br><sub>Start small, then grow</sub></td>
<td align="center"><img src="docs/images/mac-plan.png" alt="A habit's Atomic Habits plan"><br><sub>Your Atomic Habits plan</sub></td>
</tr>
<tr>
<td align="center"><img src="docs/images/mac-reflect.png" alt="The weekly review"><br><sub>The weekly review</sub></td>
<td align="center"><img src="docs/images/mac-focus.png" alt="The focus timer"><br><sub>Focus timer</sub></td>
</tr>
<tr>
<td align="center" colspan="2"><img src="docs/images/server-settings.png" width="540" alt="The server's settings page"><br><sub>Your server's settings page</sub></td>
</tr>
</table>

## Get started

### 1. Set up the server

Pick whatever you already run:

| | How |
|---|---|
| **TrueNAS** | *Apps → Discover Apps → ⋮ → Install via YAML*, and paste [this file](deploy/truenas/openhabits.yaml). It's on its way to the official catalog. |
| **Unraid** | Add [this template](deploy/unraid/openhabits.xml) under *Docker → Add Container*. |
| **Synology, QNAP, Portainer, or anything with Docker** | Use [this Compose file](deploy/docker-compose.yml): paste it into your NAS's "Project" or "Stack" page, or run `docker compose up -d`. |

Then open `http://<your-server>:8080` in a browser and create your account. The [server guide](docs/SERVER.md) has more detail.

### 2. Get the app

| | |
|---|---|
| **Windows** | Download `OpenHabits-…-windows-x64-setup.exe` from [Releases](https://github.com/Veggies/openhabits/releases) and open it. It installs just for you, so you won't need admin rights, and it adds OpenHabits to the Start Menu. It tells you when there's a new version, and can install it for you. If Windows warns about an unknown publisher, choose *More info → Run anyway*. If you'd rather not install anything, the Windows zip has the same app: unzip it and open `openhabits.exe`. |
| **Linux** | Download the Linux archive from [Releases](https://github.com/Veggies/openhabits/releases), unpack it, and open `openhabits`. It tells you when there's a new version and, if you unpacked it in a folder you own, can install it for you. |
| **Mac** | Install with [Homebrew](https://brew.sh): `brew install --cask veggies/openhabits/openhabits`. Or download the Mac zip from [Releases](https://github.com/Veggies/openhabits/releases), unzip it, and move OpenHabits to Applications. Either way, it tells you when there's a new version and can install it for you. |
| **iPhone and iPad** | Coming soon to the App Store. |
| **A web browser** | Add the web app next to your server: with the Compose file, run `docker compose --profile web up -d`, then open `http://<your-server>:8081`. The [server guide](docs/SERVER.md) has more. |

### 3. Connect

Open the app and enter your server's address, or scan the QR code from *Add a device* on the server's settings page.

## Look over your habits with a script or an AI agent

The app also works as a command, called `openhabits` if you installed with Homebrew. For example, with `summary`:

| | |
|---|---|
| **Mac** | `openhabits summary` with Homebrew, or `/Applications/OpenHabits.app/Contents/MacOS/OpenHabits summary` |
| **Windows** | `& "$env:LOCALAPPDATA\Programs\OpenHabits\openhabits.exe" summary` in PowerShell if you used the installer, or `.\openhabits.exe summary` in the folder you unzipped |
| **Linux** | `./openhabits summary`, in the folder you unpacked. It needs a desktop session, so it won't run over a plain SSH connection. |

`summary` prints everything worth looking over as JSON: each habit with its plan, streak, recent days and how it's going, plus your scorecard, weekly reviews, focus sessions, rewards and tasks. Other commands make changes, such as `check Read`, `day-off Gym --day tomorrow`, `edit-habit Read --start-small "Read ten pages"` or `add-task "Pay the rent" --due 2026-12-04 --important`. Changes sync like anything you tap in the app, and if the app is open it shows them within a couple of seconds. Run it with `help` to see every command.

You can point an AI agent at it and ask how your habits are going, or ask it to make changes for you.

### Connect an AI tool over MCP

AI tools that support the Model Context Protocol (MCP), like Gemini CLI, Claude Code, LM Studio or Open WebUI, can connect to your server directly, with nothing to install on your devices. In the app, open **Settings › MCP Server**. Your server's owner turns it on there, and then anyone on the server can create an API key for their own habits. The screen shows the address, the tools an AI can use, and setup to copy and paste for each AI tool.

A key is either **read only** or **read and write**. Read and write lets an AI check habits in, add and change tasks, and fill in your weekly review. No key can delete anything, or create or change the habits themselves. ChatGPT and claude.ai on the web need a different kind of sign-in, so they can't connect yet.

## For developers

How it's built, how sync works and how to run the tests: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Licence

OpenHabits is open source.

- **The apps** (`apps/apple`, `apps/client`) and the shared sync code
  (`packages/core`) are under the [MIT licence](LICENSE): do anything you like
  with them.
- **The server** (`apps/server`) is under the
  [GNU AGPL v3.0 or later](apps/server/LICENSE): you can use, change and share
  it freely, and if you run a changed version as a service for other people,
  you publish your changes too.
