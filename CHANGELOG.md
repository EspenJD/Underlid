# Changelog

## 1.0.0 - 2026-11-28

First public release.

- One switch in the menu bar keeps the Mac awake, also with the lid closed and on battery
  (`pmset disablesleep`). Filled cup: stays awake. Empty cup: sleeps as usual.
- Low-battery sleep: on battery, normal sleep comes back at 5, 10 (default) or 20 % charge, and a
  Mac with a closed lid goes to sleep. Needs the sudo rule.
- Sudo rule: one administrator prompt installs a rule for the two `pmset` commands only, for your
  user only. Without it, each switch asks for the password. The menu removes it again.
- Open at login.
- Universal app for Apple silicon and Intel, macOS 14 or later.

### Credits

- [SF Symbols](https://developer.apple.com/sf-symbols/) by Apple: the `cup.and.saucer` menu bar
  icons, drawn by macOS at run time.
- `pmset`, the macOS power management tool by Apple, does the real work.
- The name came out of a brainstorm with Google Gemini.
- Written with [Claude Code](https://claude.com/claude-code); reviewed by Claude Fable.
