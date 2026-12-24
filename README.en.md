# Brim

[简体中文](README.md) | English

Brim turns the MacBook notch into a small panel for the things you reach for all day: what's playing, today's schedule, files you're moving around, your usual apps, and a quick question to an AI. It looks like an ordinary notch until you move the pointer over it.

It is written in native Swift with no third-party dependencies, and uses almost no CPU when idle. The interface comes in English and Simplified Chinese. It follows your system language the first time you open it, and you can change it in Settings › General.

![Opening Brim, controlling playback, and moving the battery next to the notch](docs/open-en.gif)

## Install

You need a Mac with Apple silicon and macOS 14 or later. Macs without a notch and external displays work too: Brim draws the same shape at the top of the screen.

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

To update, run this in the same folder:

```bash
git pull && ./build.sh install
```

Your settings and data are kept.

## Using it

| To | Do this |
|---|---|
| Open | Move the pointer to the notch, then click or swipe down with two fingers |
| Close | Move the pointer away, swipe up, or press Esc |
| Change page | Click the icons at the top left, or swipe sideways with two fingers |
| Skip a track | With Brim closed, swipe left on the notch for next, right for previous |
| AirDrop a file or keep it handy | Drag it to the notch: left for AirDrop, right for the tray |
| Add an app to the launcher | Drag the app to the notch |
| Show the battery by the notch | Click the battery icon, and click again to undo |
| Open Settings | Click the gear at the top right, or right-click the notch |

Changing pages:

![Switching between the tray, AI and the briefing](docs/pages-en.gif)

Dragging a file:

![Dragging a file to the notch and choosing AirDrop or the tray](docs/tray-en.gif)

On Home, drag the lines between columns to resize them. Point at a column and two small buttons appear at its top right: one shows only that column, and the other tucks it away as an icon at the top.

![Resizing, focusing and tucking away columns](docs/columns-en.gif)

## Features

You can turn each one on or off in Settings › Features. A feature that is off isn't shown and doesn't run in the background, and anything you saved in it is kept.

![Feature switches in Settings](docs/settings-en.png)

On by default:

- **Player**: artwork, progress and playback controls. If two players are open, you can switch between them.
- **Calendar**: events from TickTick and Apple Calendar in day, list, week and month views. You can add events, and a countdown appears by the notch before they start.
- **Launcher**: the apps you use most.
- **Tray**: a place to keep files for a moment, or to create Word, Excel, PowerPoint and text files.
- **Snippets**: text you use often. Click to copy.
- **Notes**, **Teleprompter** (your script scrolls just below the camera) and **Mirror** (a quick look through the camera).

Off by default:

- **AI**: ask Claude or ChatGPT from the notch. Install [Claude Code](https://claude.com/claude-code) or ChatGPT and sign in first. It uses your own account and usage limits. Brim can also alert you when Claude Code is waiting for your approval.
- **Claude briefing**: reads your inbox in Apple Mail and lists what needs doing or answering. It runs only when you ask for it.
- **Waypost papers**: Waypost (文渡) is another app of mine, for reading research papers. This shows new articles from the journals you follow in it. Leave it off if you don't have Waypost.

You can also show the time, battery or current track by the notch, keep the screen awake for a while, and choose from four backgrounds: black, dark glass, dark glass that fades to black at the notch, and clear glass.

## Customise it with an AI

You get the full source code, so you can change anything. Open the Brim folder in Claude Code, Codex or Cursor and say what you want, for example:

> Move the calendar to the far left, show the month view by default, then reinstall.

> Add a Pomodoro timer as a column on Home.

[AGENTS.md](AGENTS.md) tells the AI how the code is organised and how to build and test it. Your changes affect only your own copy. To share them, fork this repository or open a pull request.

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
