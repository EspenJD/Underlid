# Changelog

## 1.0.0 - 2026-11-28

First public release.

- One switch in the menu bar keeps the Mac running with the lid closed, also on battery
  (`pmset disablesleep`). Filled cup: stays awake. Empty cup: sleeps as usual.
- Low-battery sleep: on battery, normal sleep comes back at 5, 10 (default) or 20 % charge.
- Allow switching without password: one administrator prompt installs a sudo rule for the two
  `pmset` commands only. Without it, each switch asks for the password.
- Open at login.
- Universal app for Apple silicon and Intel, macOS 14 or later.
