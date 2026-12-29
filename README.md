<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="Idlemark icon">
</p>

<h1 align="center">Idlemark</h1>

<p align="center">
  A complete cleaner for your Mac: memory, storage and apps in one place.<br>
  Frees memory, clears caches, uninstalls apps with their leftovers, and finds duplicates and old build folders.<br>
  Free, small and private: no account, no tracking, no internet connection needed.
</p>

<p align="center">
  Website: <a href="https://satheez.dev/apps/idlemark/">https://satheez.dev/apps/idlemark/</a>
</p>

<p align="center">
  <a href="https://github.com/satheez/idlemark/releases/latest"><img src="https://img.shields.io/github/v/release/satheez/idlemark?label=download" alt="Latest release"></a>
  <a href="https://github.com/satheez/idlemark/actions/workflows/ci.yml"><img src="https://github.com/satheez/idlemark/actions/workflows/ci.yml/badge.svg" alt="Build"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-universal-555" alt="Apple silicon and Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-green" alt="MIT licence"></a>
</p>

<p align="center">
  <img src="docs/images/memory-dark.png" width="860" alt="Idlemark's Memory screen: the round Free Up button, live graphs of memory, swap and CPU, and every app with its memory, CPU and disk use and a Quit button">
</p>

<p align="center"><sub>The screenshots show made-up sample data.</sub></p>

## Why Idlemark

Activity Monitor lists hundreds of processes and leaves you to work out what they are. When your Mac slows down, you want three answers: is memory actually short, what is using it, and what can go without losing anything? Idlemark answers those on one screen.

- **A plain answer first.** Memory is fine, getting tight, or running low, based on macOS's own memory pressure reading rather than a misleading "percent free".
- **One row per app.** Chrome's 40 helper processes show as one row called Google Chrome. Ten copies of the same background script show as one row marked `×10`.
- **Finds what you aren't using.** Apps you haven't touched for a while, and helpers that editors and AI tools left running after they closed.
- **Frees memory without guessing.** One list, one button. You see how much each line gives back and what happened to it.
- **Clears space safely.** Caches, logs, duplicates and old build folders, with clear rules about what is never touched.
- **Uninstalls completely.** An app goes together with the files it keeps elsewhere, and you see each one first.
- **Light on your Mac.** Readings come straight from the kernel. Hidden, Idlemark checks twice a minute and does almost nothing else.

## Features

### Memory

- A round **Free Up** button that shows memory in use and what Free Up would give back. **⇧⌘F** opens it.
- One-minute graphs of memory, swap and CPU.
- Memory split the way macOS sees it: apps, system, compressed, cached and free.
- Every app and background process with memory, CPU and disk use. Click a column to sort, or a row to see its processes.
- Filters for all, apps, idle and background, plus search.
- **Free Up Memory:** left-behind helpers and idle apps start ticked, and the button shows the total. You can also tick quieter apps, restart a large app that has grown over time, or ask open apps to drop caches they can rebuild. Swap is measured before and after.
- A Quit or Stop button on every row, plus restart and force quit from a right-click. Apps with unsaved work can ask you to save first.
- **Never Suggest Quitting** keeps an app off the idle list for good.

### Storage

- How much space is free, and what the rest is used by.
- **Clean Up:** app and browser caches, developer caches (Xcode, npm, Homebrew and more), logs, and installers in Downloads. Select everything, one group, or only what's suggested. Browser history and cookies are there too, but only if you tick them yourself.
- **Duplicates:** identical files in Desktop, Documents, Downloads, Movies, Music and Pictures. One copy of each always stays.
- **Projects:** `node_modules`, `vendor`, `Pods`, Python environments and build folders, with when you last worked on each project and what brings them back.
- **Folders:** your home folder and Applications, largest first. Click a folder to go into it.
- **Large Files:** everything over 100 MB in your home folder, or over a larger size you choose in Settings.
- Files and folders you remove go to the Trash, so you can put them back.

### Apps

- **Installed:** every app with its size and when you last opened it. **Uninstall** also finds its settings, data and caches, and you choose what goes.
- **Leftovers:** files from apps you've already deleted.
- **Startup Items:** helpers that apps and tools start by themselves. Switch them off, or remove ones whose program is gone.

### Menu bar

- Stats in the menu bar, like [Stats](https://github.com/exelban/stats): memory, CPU, GPU, network, disk activity, storage, swap and battery.
- Switch each on or off, drag them into order, and show each as text, a ring, a bar or a graph, with its own value, label and color.
- Separate items or one item, update interval, text size, and what a click does.
- Only figures that are shown are read.
- A panel with memory status, the round Free Up button and the five largest apps.

### Everywhere

- Settings with a sidebar: General, Menu Bar, Memory, Storage, Notifications and About.
- Optional notification when memory runs low, and an optional Free Up shortcut (**⌃⌥⌘F**) that works from any app.
- Light and dark mode. Reduce Motion turns animation off.
- Opens at login if you want, straight into the menu bar.

## Screenshots

### Memory

<table>
  <tr>
    <td width="50%"><img src="docs/images/free-up-dark.png" alt="The Free Up Memory panel, with left-behind helpers and idle apps ticked"><br><sub>Free Up Memory: what each line gives back</sub></td>
    <td width="50%"><img src="docs/images/idle-light.png" alt="The idle list in light mode, with checkboxes and Quit buttons"><br><sub>Apps you haven't used for a while</sub></td>
  </tr>
</table>

### Storage

<table>
  <tr>
    <td width="50%"><img src="docs/images/storage-cleanup-light.png" alt="The Storage Clean Up list: app and browser caches, with sizes and ticks"><br><sub>Clean Up, grouped and sized</sub></td>
    <td width="50%"><img src="docs/images/storage-duplicates-light.png" alt="The Duplicates list: each group of identical files, with the copy that stays marked"><br><sub>Duplicates, and the copy that stays</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/storage-projects-dark.png" alt="The Projects list: build folders, when each project was last worked on and what brings them back"><br><sub>Build folders of projects you've stopped working on</sub></td>
    <td><img src="docs/images/storage-folders-dark.png" alt="The Folders view, showing the largest folders in the home folder"><br><sub>What takes up space, folder by folder</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/images/storage-files-dark.png" width="50%" alt="The Large Files list"><br><sub>Every large file in your home folder</sub></td>
  </tr>
</table>

### Apps

<table>
  <tr>
    <td width="50%"><img src="docs/images/apps-light.png" alt="The Installed list: every app with its version, when it was last opened, its size and an Uninstall button"><br><sub>Every app, and when you last opened it</sub></td>
    <td width="50%"><img src="docs/images/uninstall-light.png" alt="The Uninstall sheet: the app and each of its files, with sizes and ticks"><br><sub>Uninstall: you choose which files go with the app</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/leftovers-dark.png" alt="The Leftovers list: files from apps that are gone, with only the old ones ticked"><br><sub>Files from apps you've already deleted</sub></td>
    <td><img src="docs/images/startup-dark.png" alt="The Startup Items list, with a switch for each of your own items"><br><sub>What starts by itself</sub></td>
  </tr>
</table>

### Menu bar

<p align="center">
  <img src="docs/images/menu-bar-items-dark.png" width="349" alt="Menu bar items: storage, memory and CPU as percentages with small labels above, and network upload and download speeds"><br>
  <sub>Stats in the menu bar, each drawn the way you choose</sub>
</p>

<table>
  <tr>
    <td width="62%"><img src="docs/images/settings-menu-bar-dark.png" alt="Settings, Menu Bar page: a preview, the list of stats with switches, and style, value, label and color for the selected one"><br><sub>Choose what shows, in what order and how it looks</sub></td>
    <td width="38%" align="center"><img src="docs/images/menu-bar-dark.png" width="300" alt="The menu bar panel: memory status, the round Free Up button and the five largest apps"><br><sub>The menu bar panel</sub></td>
  </tr>
</table>

### Settings

<p align="center">
  <img src="docs/images/settings-light.png" width="620" alt="Idlemark settings, General page: startup, appearance, shortcuts and updates, with a sidebar of pages"><br>
  <sub>One page per topic: General, Menu Bar, Memory, Storage, Notifications and About</sub>
</p>

## Install

Download the latest version from the [Releases page](https://github.com/satheez/idlemark/releases/latest), or install it with [Homebrew](https://brew.sh):

```bash
brew install --cask satheez/tap/idlemark
```

With Homebrew, carry on from step 3 below.

Needs **macOS 14 Sonoma or later**. Works on Apple silicon and Intel Macs.

1. Download `Idlemark-<version>-mac.zip` and double-click it to unzip.
2. Drag **Idlemark** into your **Applications** folder.
3. Open Idlemark. macOS says it can't check the app for malicious software. Click **Done**.
4. Open **System Settings → Privacy & Security**, scroll down to the message about Idlemark, and click **Open Anyway**. Confirm with your password or Touch ID. (On macOS 14 you can instead Control-click the app and choose **Open**.)

Idlemark isn't signed with a paid Apple certificate, which is why step 4 is needed. The full source code is here, so you can also build it yourself.

If step 4 doesn't show **Open Anyway**, remove the download warning in Terminal instead:

```bash
xattr -dr com.apple.quarantine /Applications/Idlemark.app
```

### Checking the download

Each release includes `SHA256SUMS.txt`. To compare, run `shasum -a 256 Idlemark-*.zip` in Terminal.

## Getting started

- **Memory** opens first. The header tells you whether memory is short. The list below shows what is using it, largest first.
- Leave Idlemark open, or turn on **Settings → Open at login**. It needs to watch for a while before it can tell which apps are idle: 30 minutes by default.
- Click **Free Up Memory** when your Mac feels slow. Untick anything you want to keep, then click the button.
- Open **Apps** to uninstall something. The first time, macOS may ask you to allow Idlemark under **Privacy & Security → App Management**.
- Open **Storage** to see free space. **Clean Up** lists caches straight away. **Duplicates**, **Projects**, **Folders** and **Large Files** search your disk when you ask. macOS asks before Idlemark can look in Desktop, Documents and Downloads. For a complete picture, allow **Full Disk Access** in System Settings.
- **⌘1**, **⌘2** and **⌘3** switch between Memory, Storage and Apps. **⇧⌘F** opens Free Up Memory. **⌘,** opens Settings.
- To choose what shows in the menu bar, open **Settings → Menu Bar**.

## Privacy

Idlemark reads process and disk information on your Mac and keeps it there. It has no account, no analytics and no update checks, and it makes no network connections. It never needs an administrator password, except for the optional "ask open apps to release memory" step, where macOS asks in its own window.

## How it works

### Idle apps

An app is idle when, for the whole idle time (30 minutes unless changed in Settings):

- it hasn't been in front,
- it averaged under 3% of one CPU core and 500 KB/s of disk writes (per copy, for repeated helpers), and
- it hasn't asked macOS to stay awake, which players, calls and many downloads do.

Disk reads don't count, because when memory is short even an idle app's memory is read back from swap. Time asleep doesn't count either. The timer starts when Idlemark opens, so leave it running.

### Left-behind helpers

Editors and AI tools start helper processes and sometimes close without stopping them. macOS then takes the helper over, so its parent becomes process 1. Idlemark treats a helper as left behind if two or more copies of the same script are in that state, or if it's an `npm exec` helper. Copies that something open still owns are left alone. Stopping a helper also stops what it started. If one ignores the request for three seconds, it's force-stopped.

### What starts ticked

Idle apps and quiet left-behind helpers start ticked. Other background processes don't, and neither do apps with other programs running inside them, such as a terminal with a dev server. Finder and macOS's own processes are never suggested.

### Asking apps to release memory

This is optional and the gain is usually small. It runs Apple's `memory_pressure` tool in simulate mode for six seconds. It announces the "warning" level, and well-behaved apps drop caches they can make again. macOS asks for an administrator password in its own window, which Idlemark can't see. Idlemark then measures what was released, which may be little if memory was already tight. The "critical" level is never used, because browsers can answer it by unloading tabs.

### What cleaning deletes

`Sources/IdlemarkCore/Cleanup.swift` lists every place Idlemark may clean. The path is checked again just before deleting, and links are never followed.

- Caches, logs, browser history and cookies are deleted for good. Everything else goes to the Trash: apps, leftovers, duplicates, build folders, installers, files and folders.
- Caches of open apps are skipped, and so are caches a program is running from.
- uv's cache is never edited, because uv's documentation says only uv should. Idlemark shows its size and the command to clean it.
- macOS's own caches are left alone, and so are JetBrains and Android Studio caches, because they hold Local History.
- Caches that are costly to replace, such as Playwright browsers, Gradle and everything in `~/.cache`, start unticked.
- Docker's disk file is never edited. Idlemark shows its size and Docker's own command to clear it.
- History and cookies are cleared only while the browser is closed. Firefox keeps history and bookmarks in one file, so only its cookies are offered. Safari's data is protected by macOS, so use Safari's own **Clear History**.
- In Folders and Large Files, app data in `~/Library`, hidden folders, and the insides of packages such as a Photos library can't be moved to the Trash from Idlemark.

### Uninstalling and leftovers

`Sources/IdlemarkCore/Leftovers.swift` decides which files belong to which app.

- Files are matched by the app's identifier, such as `com.acme.app`. A folder with exactly the app's name counts too, unless the name is vague or another app could own it. Those are marked "found by name".
- Files that another installed app uses are left out. If a second copy of the app is installed, all its files stay.
- The app is moved first. If macOS refuses, none of its files are touched.
- Apple's own apps can be moved, but their files are left alone. Files in the Mac's shared `/Library` need an administrator, so Idlemark only shows them.
- A leftover has no installed app with its identifier, and no startup item that still works. It starts ticked only if it hasn't changed for 90 days, can't hold documents, and no other app from the same maker is installed.

### Duplicates

Files count as duplicates only if every byte is the same. Hidden folders, apps, photo libraries, code repositories and files that exist only in iCloud are skipped. Two names for one file on disk aren't duplicates. Before a copy is moved, it's compared once more with the one that stays.

### Projects

A folder is listed only if the file that describes it is there, such as `package.json` next to `node_modules`. Folders kept in git are skipped, and so are projects a program is running from. A project starts ticked if it hasn't changed for three months (adjustable) and a lock file or its build tool brings the same folders back.

### Startup items

Idlemark reads the `LaunchAgents` and `LaunchDaemons` folders and leaves out macOS's own. Switching an item off uses `launchctl disable`, so its file stays and you can switch it on again. Items macOS runs for the whole Mac need an administrator, so they're only shown. Apps can also register with macOS directly. Only System Settings can list those, so there's a button to open it.

### Staying light

While its window or panel is visible, Idlemark reads the whole-Mac figures every second, which takes microseconds, and the full list every 3 seconds. Only rows that changed are drawn again, and nothing animates unless a value changes. Reduce Motion in System Settings turns animation off. When hidden, covered or minimized, it checks every 30 seconds (adjustable) and skips macOS's own processes. Storage is measured only when you open that section. The menu bar reads only the figures you've switched on, at the interval you choose.

## Limits

- Memory for macOS's own processes comes from `ps` and can differ from Activity Monitor. Disk traffic isn't available for them.
- Network and GPU use per app aren't shown.
- Without Full Disk Access, some folders can't be measured.
- Files that share storage on disk (APFS clones) are counted once each, so folder sizes can add up to more than is really used, and removing a duplicate made with Finder's Duplicate may free less than it says.
- Leftovers under 500 KB aren't listed, and neither are ones whose name doesn't say which app they came from.
- There's no malware scanner. macOS has its own, and a weak one gives false confidence.
- It can't go on the Mac App Store, because sandboxed apps can't see other apps' memory or files.

## Build from source

Needs macOS 14 or later and Xcode 15.3 or later.

```bash
git clone https://github.com/satheez/idlemark.git
cd idlemark
./scripts/build-app.sh --install    # builds Idlemark.app and copies it to /Applications
```

Other commands:

```bash
swift test                           # unit tests for the core logic
./scripts/build-app.sh --universal   # Apple silicon + Intel
./scripts/build-app.sh --zip         # also zip it into dist/
open Package.swift                   # develop in Xcode
```

To change the icon, edit `Resources/Logo.svg` and run `./scripts/make-icon.py` (needs `brew install librsvg`).

Every push is built and tested on GitHub. The build also starts Idlemark with sample data and renders the README screenshots; run **Update screenshots** in the Actions tab to put them on the `update-screenshots` branch, then merge it with a pull request. `main` is protected: every change goes through a pull request that has passed the build. Pushing a tag such as `v1.0.0` builds the release and creates a draft with the zip file and checksums.

### Project layout

```
Sources/IdlemarkCore       grouping, idle rules, scanning, and every rule about what may be removed (unit-tested)
Sources/Idlemark/Engine    kernel readings, sampling loop, quitting, storage and app state
Sources/Idlemark/Views     window, lists, uninstalling, Free Up Memory, menu bar panel, settings
Sources/Idlemark/Support   screenshot tour with sample data
Resources                  Info.plist, logo, icon
scripts                    build-app.sh, make-icon.py
.github/workflows          build, release and screenshot workflows
```

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/satheez/idlemark/issues). For a security problem, see [SECURITY.md](SECURITY.md).

## Licence

MIT. See [LICENSE](LICENSE).
