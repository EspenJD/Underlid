<p align="center">
  <img src="docs/images/icon.png" width="160" alt="Underlid app icon: a steaming coffee cup on a closed laptop under a night sky">
</p>

<h1 align="center">Underlid</h1>

<p align="center">
  <b>Close the lid. Keep the Mac running.</b><br>
  A tiny menu bar switch that keeps your MacBook awake with the lid closed, also on battery.
</p>

<p align="center">
  <a href="https://github.com/EspenJD/Underlid/releases/latest"><img src="https://img.shields.io/github/v/release/EspenJD/Underlid?style=flat-square&color=5546B8" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-26246A?style=flat-square&logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-26246A?style=flat-square" alt="Universal app">
  <a href="https://github.com/EspenJD/Underlid/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/EspenJD/Underlid/ci.yml?branch=main&style=flat-square&label=CI" alt="CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/EspenJD/Underlid?style=flat-square&color=0E1230" alt="MIT license"></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/hero-light.png">
    <img src="docs/images/hero-dark.png" width="760" alt="The Underlid menu, open below its coffee cup icon in the menu bar">
  </picture>
</p>

## Why

`caffeinate`, keep-awake apps and the Energy settings stop *idle* sleep. They do not stop *lid*
sleep: close the lid and the Mac sleeps anyway, unless it has power **and** an external display
(clamshell mode).

Underlid flips the one setting that does stop it, `pmset disablesleep`. Close the lid and your
build, download, AI agent, SSH session, render or music keeps going.

## Features

|  |  |
|---|---|
| ☕ **One switch** | Filled cup: stays awake with the lid closed. Empty cup: sleeps as usual. |
| 🔋 **Low-battery sleep** | On battery, normal sleep comes back at 5, 10 or 20 % charge, so a Mac in a bag does not run flat. Default: 10 %. Needs the sudo rule. |
| 🔑 **Optional: no password** | One administrator prompt installs a sudo rule for exactly two commands, for your user only. Without it, every switch asks for your password. |
| 🚀 **Open at login** | One click, through the standard macOS Login Items. |
| 👀 **Always in sync** | Picks up changes made with `pmset` in Terminal. |
| 🪶 **Tiny and private** | No dependencies, no network, no data collection. Universal binary, about 1 MB. |

<p align="center">
  <img src="docs/images/states.png" width="520" alt="Menu bar icon: filled cup means the Mac stays awake with the lid closed, empty cup means it sleeps">
</p>

## Install

1. Download **`Underlid-1.0.0.zip`** from the [latest release](https://github.com/EspenJD/Underlid/releases/latest).
2. Unzip it and drag **Underlid.app** to **Applications**.
3. Open Underlid. A coffee cup appears in the menu bar.

### First launch

Underlid is free and open source, and it is not notarized by Apple (that needs a paid developer
account). macOS therefore blocks the first launch:

1. Open Underlid once. macOS says it cannot verify the app. Click **Done**.
2. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to
   Underlid. Confirm with your password or Touch ID.

Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/Underlid.app`

Open Underlid from **Applications**, not from Downloads. Started from a quarantined download,
macOS runs a temporary copy, and the menu then says to move the app before **Open at login** works.

Check the download against the release checksum:

```bash
shasum -a 256 -c Underlid-1.0.0.zip.sha256
```

### Build from source

Needs Xcode 16 or later (Swift 6).

```bash
git clone https://github.com/EspenJD/Underlid.git
cd Underlid
scripts/build-app.sh            # universal, ad-hoc signed: dist/Underlid.app
cp -R dist/Underlid.app /Applications/
```

## Use

| Menu item | What a click does |
|---|---|
| **Stay awake, also with lid closed** | Runs `pmset -a disablesleep 1` (check mark on) or `0` (off). Disabled while on battery at or below the low-battery limit. |
| **Low-battery sleep: 10 %** | Choose Off, 5, 10 or 20 %. On battery at that charge, Underlid runs `pmset -a disablesleep 0`, and `pmset sleepnow` if the lid is closed. Reads **needs sudo rule** and is disabled without the rule. |
| **Install sudo rule for switching without password…** | Shows the macOS administrator prompt once and installs the sudo rule below. Hidden when switching already works without a password. |
| **Remove sudo rule (ask for password again)…** | Shows the administrator prompt and deletes your rule file. Shown while the file exists. |
| **Open at login** | Adds or removes Underlid in System Settings → General → Login Items. |
| **Quit Underlid** | Quits. The setting stays as it is; while it is on, the item says so, and that low-battery sleep stops. |

<p align="center">
  <img src="docs/images/low-battery.png" width="560" alt="The Low-battery sleep submenu with Off, 5 %, 10 % and 20 %">
</p>

## How it works

macOS keeps the setting in `pmset`. Underlid reads it with `pmset -g` (the `SleepDisabled` line)
and switches it with `pmset -a disablesleep 1|0`. That needs root, so Underlid does one of two
things:

- **Without the sudo rule:** it asks macOS to run the one `pmset` command as administrator. You see
  the standard password prompt each time.
- **With the sudo rule:** it runs `sudo -n /usr/bin/pmset -a disablesleep 1|0`. No prompt.

**Install sudo rule for switching without password…** writes `/etc/sudoers.d/underlid-<uid>`
(your user ID, `id -u`), checked with `visudo`, mode `0440`, owner `root`:

```sudoers
# Underlid: lets user 501 switch lid-closed sleep without a password.
# Delete this file to take the right away.
#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

`#501` is a user ID, not a comment. The rule allows these two exact commands for your user and
nothing else; each user gets an own file. Any program that runs as you can use the two commands
too: the most it can do is keep the Mac awake or let it sleep. Underlid never stores or sees your
password.

The low-battery sleep only works with the sudo rule, because nobody can type a password into a
closed Mac, and only while Underlid runs. Underlid checks the rule each time you open the menu.

## Good to know

- **Heat.** A closed Mac that keeps working still makes heat, and a bag traps it. Underlid watches
  the battery, not the temperature.
- **No sleep at all.** While the switch is on, the Mac does not idle-sleep either, also with the
  lid open on battery.
- **System-wide and sticky.** The setting is for all users and survives a restart, and it stays
  when you quit or delete Underlid. Switch it off first if you want normal sleep back.
- **Display.** Closing the lid turns the built-in display off as usual; only sleep is blocked.
  Whether the Mac locks then depends on your Lock Screen settings.
- **Desktop Macs.** The switch works, there is just no lid. The low-battery item is hidden.
- **Admin rights.** Changing `pmset` needs an administrator name and password: at each switch, or
  once for the sudo rule. A standard user can switch with an administrator's password.

## Uninstall

1. Switch **Stay awake, also with lid closed** off (empty cup), or run
   `sudo pmset -a disablesleep 0`.
2. If you installed the sudo rule: **Remove sudo rule (ask for password again)…**, or run
   `sudo rm /etc/sudoers.d/underlid-$(id -u)`
3. Turn off **Open at login**, then **Quit Underlid**.
4. Move **Underlid.app** to the Trash.

## Credits

- [SF Symbols](https://developer.apple.com/sf-symbols/) by Apple: the `cup.and.saucer` menu bar
  icons, drawn by macOS at run time.
- `pmset`, the macOS power management tool by Apple, does the real work.
- The name came out of a brainstorm with Google Gemini.
- Written with [Claude Code](https://claude.com/claude-code); reviewed by Claude Fable.

## License

[MIT](LICENSE)
