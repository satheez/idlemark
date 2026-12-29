# Changelog

All notable changes to Idlemark. Versions follow [semantic versioning](https://semver.org).

## 2.0.0 – Unreleased

Idlemark is now a complete cleaner: it uninstalls apps, finds what deleted ones left behind, and covers duplicates, old projects, browser data and startup items.

### Apps (new)

- **Installed:** every app with its size and when you last opened it. Uninstall shows the app and each of its files in your Library, with a tick for each. Apps you haven't opened for six months stand out.
- **Leftovers:** files from apps that aren't on this Mac any more. Only old ones that nothing else could be using start ticked.
- **Startup Items:** what starts by itself, and whether it's running. Switch your own items off and on, and remove ones whose program is gone.
- **⌘3** opens Apps.

### Storage

- **Duplicates:** finds identical files by comparing every byte. One copy of each always stays, and each copy is compared again before it's moved.
- **Projects:** finds `node_modules`, `vendor`, `Pods`, Python environments and build folders in projects you haven't worked on lately. Anything kept in git is skipped.
- **Clean Up** lists browser caches on their own, and history and cookies for Chrome, Edge, Brave, Vivaldi, Arc and Chromium, plus cookies for Firefox. These are never ticked for you, and Select All leaves them out.
- **Clean Up** shows how much space Docker uses, with the command that clears it.
- Brave's cache is now recognized as in use while Brave is open.

### Settings

- Storage: the smallest file to compare for duplicates, and when a project counts as old.

## 1.1.2 – 2026-12-23

### Settings

- Every page now shares one design: a header with the page's icon, cards of settings with small icons, and readable notes under each card. Notes were large, white and right-aligned before.
- Menu Bar: the options for all figures sit in one card under the preview, so all eight figures fit without scrolling.
- Memory: apps you never want suggested are listed with their icons.
- About: links to release notes, the website, the source code and issue reporting.
- The Menu Bar page no longer pushes the sidebar partly out of the window.

### Memory

- Free Up shows "Choose what to free" instead of "0 KB" when nothing is ticked yet, and the round button says "See options" when nothing is suggested.

### Storage

- The Storage header matches Memory: details on the left, a large ring on the right, and a round Clean Up button that shows how much the ticked items would free.

## 1.1.1 – 2026-12-22

### Menu bar

- Items no longer shift left and right as numbers change: each figure keeps the width of its widest possible value.
- Lighter, slightly smaller numbers. With a text label, the label sits above the number, and memory's label is now RAM.
- Network and disk activity show two lines marked with a red dot (up or write) and a blue dot (down or read).

### Settings

- The Menu Bar page is redesigned: a realistic menu bar preview, style cards with a live preview, choices that always fit, color swatches and a softer highlight for the selected figure.
- The Settings window is a little larger.

## 1.1.0 – 2026-12-22

### Memory

- A round Free Up button on the right of the window. Its ring shows memory in use, and the button shows what Free Up would give back. **⇧⌘F** opens it from the menu.
- Every row has a labelled Quit or Stop button that's easy to hit. Idle apps and left-behind helpers are highlighted.

### Menu bar

- Menu bar stats: memory, CPU, GPU, network, disk activity, storage, swap and battery.
- Each can be switched on, dragged into order, and shown as text, a ring, a bar or a graph, with its own value, label and color.
- Separate items or one item, update interval, text size, and what a click does: show the panel, open Free Up or open the window.
- Only figures that are shown are read, so hidden ones cost nothing.
- The menu bar panel has the same round Free Up button.

### Settings

- A new Settings window with a sidebar: General, Menu Bar, Memory, Storage, Notifications and About.
- New options: appearance, a Free Up shortcut that works from any app (**⌃⌥⌘F**, off unless switched on), how often to check while hidden, and the size limit for Large Files.

## 1.0.0 – 2026-12-13

The first public release.

### Memory

- Memory status in plain words, from macOS's own memory pressure reading, with a usage ring and one-minute graphs of memory, swap and CPU.
- Memory split into apps, system, compressed, cached and free.
- Every app and background process with memory, CPU and disk use. Helpers are grouped under their app, and repeated copies of the same script are shown as one row.
- Idle detection: apps not in front, not busy and not playing, calling or downloading for 30 minutes (adjustable). Time asleep doesn't count.
- Finds helpers left running after the editor or tool that started them has closed.
- Free Up Memory: one list with what each line gives back, live progress and swap measured before and after. Includes restarting a large app and asking open apps to release memory.
- Quit, restart and force quit, with a confirmation for anything but a plain quit.
- Never Suggest Quitting list in Settings.

### Storage

- Free space at a glance.
- Clean Up for app caches, developer caches, logs and installers in Downloads, with select all, per-group and suggested-only selection. Open apps' caches and uv's cache are never touched.
- Folders view and Large Files list. Removed items go to the Trash.

### Everywhere

- Menu bar panel, optional low-memory notification, open at login.
- Light and dark mode; Reduce Motion is respected.
- Universal app for Apple silicon and Intel, macOS 14 or later.
