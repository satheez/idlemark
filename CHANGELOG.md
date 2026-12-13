# Changelog

All notable changes to Idlemark. Versions follow [semantic versioning](https://semver.org).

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
