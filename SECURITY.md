# Security policy

## Supported versions

Only the latest release receives fixes.

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private vulnerability reporting on the Security tab of this repository. Include the version, your macOS version and the steps to reproduce.

You can expect an answer within a week. Fixes are released as soon as they are ready and credited in the changelog unless you prefer otherwise.

## What the app does and does not do

- It makes no network connections and sends nothing anywhere.
- It reads the screen only while you record, only the rectangle you chose, and keeps frames in memory while encoding.
- It writes only the finished GIF to the folder you picked and uses no other file locations except its preferences.
- It registers two global shortcuts through the system hot key API. It does not listen to other keystrokes and needs neither Accessibility nor Input Monitoring.
- Release builds are signed with a self-made certificate and are not notarized, so verify the SHA-256 shown in the release notes before opening a download.
