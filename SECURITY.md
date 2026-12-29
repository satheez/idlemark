# Security

Idlemark can quit and uninstall apps and delete files, so security problems matter. Thank you for reporting them responsibly.

## Reporting a problem

Please **don't** open a public issue for a security problem. Instead, use GitHub's private reporting: go to the [Security tab](https://github.com/satheez/idlemark/security) and choose **Report a vulnerability**.

Include what you found, how to reproduce it, and which version of Idlemark and macOS you used. You'll get a reply as soon as possible, and credit in the release notes if you'd like.

## What Idlemark does and doesn't do

- It makes no network connections: no accounts, analytics or update checks.
- It only stops processes that belong to you, never macOS's own, and asks before anything other than a plain quit.
- It only deletes right away inside the cache and log folders listed in `Sources/IdlemarkCore/Cleanup.swift`, and the browser history and cookie files listed in `Sources/IdlemarkCore/Browsers.swift`. Everything else it removes goes to the Trash.
- Every path is checked again just before anything is deleted or moved, and symbolic links are never followed.
- It never reads what's in your history or cookies. To find duplicates it compares files on your Mac, and keeps no copy or record of them.
- It switches startup items on and off with macOS's own `launchctl`, only for you, and never as an administrator.
- It never asks for your password. The one optional step that needs administrator rights uses macOS's own password window.

## Supported versions

Security fixes go into the latest release.
