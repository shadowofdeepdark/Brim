# Brim

English | [简体中文](README.zh-CN.md)

Brim turns the MacBook notch into a small panel for music, your calendar, files and quick tools. Move the pointer to the notch and click to open it. Move away and it is just a notch again.

![Opening Brim, pausing a song, and showing the battery by the notch](docs/open-en.gif)

It is a native Swift app with no third-party dependencies, and it uses almost no CPU when idle. The interface is in English and Simplified Chinese.

[What it does](#what-it-does) · [Install](#install) · [A closer look](#a-closer-look) · [Change it with an AI](#change-it-with-an-ai) · [Privacy](#permissions-and-privacy)

## What it does

![Brim's home page, with each area labelled](docs/overview-en.png)

- **Play and pause music** or video, and skip tracks from the notch.
- **See today's schedule** from TickTick and Apple Calendar, and add events.
- **Drop files on the notch** to AirDrop them or keep them handy. You can create new Word, Excel, PowerPoint and text files too.
- **Open your usual apps** and copy text you use often.
- **Use small tools**: notes, a mirror, a teleprompter and a switch that keeps the screen awake.
- **Ask Claude or ChatGPT**, or get a briefing on your email. This is optional and off by default.

You don't need all of it. Every feature has its own switch in Settings.

Drag a file to the notch, then drop it on the left to AirDrop it or on the right to keep it in the tray:

![Dragging a file to the notch](docs/tray-en.gif)

Open notes, the mirror and the teleprompter from the icons at the top right. The mirror shows a drawing here in place of a real camera picture.

![Opening notes, the mirror and the teleprompter](docs/tools-en.gif)

## Install

You need a Mac with Apple silicon and macOS 14 or later. It also works without a notch and on external displays, where Brim draws the same shape at the top of the screen.

1. Open Terminal and install Apple's command line tools, unless you already have them:

   ```bash
   xcode-select --install
   ```

2. Download and install Brim:

   ```bash
   git clone https://github.com/shadowofdeepdark/Brim.git
   cd Brim
   ./build.sh install
   ```

This compiles Brim on your Mac, puts it in Applications and opens it. There is no ready-made download because Brim isn't signed with a paid Apple developer certificate, and macOS blocks unsigned apps that come from the web.

To update, run `git pull && ./build.sh install` in the same folder. Your settings and data are kept.

## The basics

| To | Do this |
|---|---|
| Open | Move the pointer to the notch, then click or swipe down with two fingers |
| Close | Move the pointer away, swipe up, or press Esc |
| Change page | Click the icons at the top left, or swipe sideways with two fingers |
| Skip a track | With Brim closed, swipe left on the notch for next, right for previous |
| Open Settings | Click the gear at the top right, or right-click the notch |

That is enough to start using it. The rest of this page explains each part in more detail.

## A closer look

These sections go through every button. Click a heading to open it.

<details>
<summary><b>The top bar: what each icon does</b></summary>

On the left are the pages:

![The icons on the left of the top bar](docs/bar-left-en.png)

On the right are the battery and small tools:

![The icons on the right of the top bar](docs/bar-right-en.png)

Changing pages:

![Switching between the tray, AI and the briefing](docs/pages-en.gif)

</details>

<details>
<summary><b>When Brim is closed</b></summary>

You can show the current track, battery, or date and time on either side of the notch. A countdown also appears there before an event starts.

![The closed notch with the current track and battery](docs/collapsed-en.png)

</details>

<details>
<summary><b>Player</b></summary>

![Player controls](docs/player-en.png)

If two players are open, a small icon lets you switch between them.

</details>

<details>
<summary><b>Resizing and rearranging columns</b></summary>

Point at a column on Home and two small buttons appear at its top right. This works for every column.

![Resizing a column, showing only one, and tucking one away](docs/columns-en.gif)

</details>

<details>
<summary><b>Calendar and apps</b></summary>

![Calendar and launcher controls](docs/calendar-en.png)

</details>

<details>
<summary><b>Files: AirDrop, the tray and new files</b></summary>

What you can do in the tray:

![The tray](docs/tray-en.png)

To create a file:

![The menu for creating a file](docs/new-file-en.png)

</details>

<details>
<summary><b>Notes, mirror and teleprompter</b></summary>

Notes and the mirror open as extra columns on Home:

![Notes and the mirror](docs/notes-mirror-en.png)

The teleprompter scrolls your script just below the camera, so you can read while looking at it. Brim stays open while you use it.

![Teleprompter controls](docs/teleprompter-en.png)

</details>

<details>
<summary><b>Snippets: text you use often</b></summary>

![Snippets](docs/snippets-en.png)

</details>

<details>
<summary><b>AI and the email briefing (off by default)</b></summary>

Turn these on in Settings › Features. Install [Claude Code](https://claude.com/claude-code) or ChatGPT and sign in first. Brim uses your own account and its usage limits.

![Asking a question](docs/ai-en.png)

The briefing reads your inbox in Apple Mail and lists what needs doing or answering:

![The email briefing](docs/briefing-en.png)

Brim can also alert you at the notch when Claude Code is waiting for your approval.

</details>

<details>
<summary><b>Settings: turning features on and off</b></summary>

![Feature switches in Settings](docs/settings-en.png)

Anything you saved in a feature is kept when you turn it off.

**Waypost papers** shows new articles from the journals you follow in Waypost (文渡), another app of mine for reading research papers. Leave it off if you don't have Waypost.

Settings is also where you change the language, choose which displays show Brim, and pick a background: black, dark glass, dark glass that fades to black at the notch, or clear glass.

</details>

## Change it with an AI

You get the full source code, so you can change anything. Open the Brim folder in Claude Code, Codex or Cursor and say what you want, for example:

> Move the calendar to the far left, show the month view by default, then reinstall.

> Add a Pomodoro timer as a column on Home.

[AGENTS.md](AGENTS.md) tells the AI how the code is organised and how to build and test it. Your changes affect only your own copy.

## About this project

I'm not a professional developer. I made Brim for my own use, and I'm sharing the code in case it's useful to someone else.

I mostly fix problems I run into myself, so I may not maintain it regularly, answer every issue or add requested features. If you'd like to take it further, please do: fork it, change it, or open a pull request.

## Permissions and privacy

Brim has no server and collects no data. macOS asks for permission the first time you use something that needs it. If you say no, everything else still works.

| Permission | Used for |
|---|---|
| Automation: TickTick, Finder, Mail | Reading your schedule and adding tasks; creating files in the current folder; writing the briefing |
| Calendars | Showing and adding Apple Calendar events |
| Camera | Mirror, only while it is open |
| Accessibility | Pasting your question into another AI app (off by default) |

When you use the AI features, content goes to the company that runs the model:

- A question sends what you typed. If it is about your schedule, your recent events go with it.
- A briefing sends the sender, subject and opening of the last few days' emails to Claude. Brim only reads your mail: it never replies, deletes or marks anything as read. While writing the briefing, Claude can't go online or touch your files.

Chats, notes and briefings stay on your Mac, unencrypted, in `~/Library/Application Support/Xiaodao/`.

## Known limits

- Brim has been tested on one MacBook with a notch, running macOS 27.
- The player relies on an interface Apple doesn't document, so a major macOS update may break it until the code is changed.
- Brim is signed locally. A malicious program on your Mac that copies its identifier could use the permissions you gave Brim.
- The calendar was tested with the Chinese edition of TickTick (滴答清单). The international edition hasn't been tried.

## Uninstall

Turn off "Open at login" in Settings › General. If you turned on alerts for Claude Code, turn those off in Settings › AI too. Then quit Brim and move it from Applications to the Trash.

To remove your data as well, move `~/Library/Application Support/Xiaodao/` to the Trash. Files you created in the tray are in there, so check it first.

## License

[MIT](LICENSE). Use it, change it and share it freely.
