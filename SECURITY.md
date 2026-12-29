# Security

Notchbeacon reads notifications and calendar events and answers permission requests for Claude Code. We take bugs in these places seriously.

**Please do not report security issues as a public issue.** Report them confidentially through [Report a vulnerability](https://github.com/merschel/notchbeacon/security/advisories/new), in English or German. It helps to include the version (commit), the macOS version and the steps to reproduce. Please do not send real events, notifications or tokens.

Only the current state of `main` is maintained. This is a spare-time project, so there are no guaranteed response times.

## Of particular interest

- commands that Notchbeacon shows incompletely or incorrectly in a permission request
- prompts, file contents or credentials in stored files or the log
- ways for another user account or a device on the network to control Notchbeacon

## Known limits

- Programs running under your user account can write to Notchbeacon's event folder. macOS does not separate them from each other there. Such a program could also answer a waiting permission request or question itself; for a question, only with one of the answers offered. By then, however, it already has access to your Mac and your Claude settings.
- The risk detection works with patterns and can miss commands.
- The app is signed with a self-made certificate and not notarized by Apple, so macOS cannot vouch for where it comes from. The safest way is to build it on your own Mac with the install script.
