# My Omarchy desktop

Everything I added to [Omarchy](https://omarchy.org): bar widgets, a dock, window behavior and settings, kept the same on my PC and laptop. Take the whole desktop or just the part you like.

[Українською](README.uk.md)

| Weather and Fishing | System Load |
| --- | --- |
| ![Ten and thirty days of weather with a bite calendar](common/.config/omarchy/plugins/zik-pc.weather/preview.png) | ![CPU, RAM, video memory and disk of every machine](common/.config/omarchy/plugins/z1k01ff.sysmon/preview.png) |

## What is inside

**Plugins**, in `common/.config/omarchy/plugins/`:

- **[Weather and Fishing](common/.config/omarchy/plugins/zik-pc.weather)** (`zik-pc.weather`): ten days of weather from the models that were most accurate for Lviv, an outlook for 30, and a bite calendar for four fish.
- **[System Load](https://github.com/z1k01ff/omarchy-sysmon)** (`z1k01ff.sysmon`): CPU, RAM, video memory and disk of this computer and of your other machines over ssh.
- **Dock** (`zik-pc.dock`): Omarchy's dock that also shows how many windows each program has, and lists them when you point at it.
- **Edge snap** (`zik-pc.edge-snap`): the frame that shows where a dragged window will land. It works together with `edge-snap.lua`.
- **Workspaces** (`zik-pc.workspaces`): a click on the current workspace no longer changes its layout.

**Window behavior**, in `common/.config/hypr/`:

- `edge-snap.lua`: drag a window to an edge for half the screen, to a corner for a quarter, to the top for all of it.
- `raise-on-click.lua`: clicking a notification brings its window in front of the others.
- `maximized-stacking.lua`: a window you can see above a maximized one always takes your clicks.
- `lua-errors.lua`: writes errors of these scripts to a log instead of flashing them on the screen.

**Tools**, in `common/.local/bin/`: `desktop-log` records window events and errors for finding bugs, and `layout-sync` keeps one keyboard layout everywhere.

## Install everything

It needs Omarchy 4.6 or newer. Fork the repository first, because your copy will hold a record of your computers:

```bash
sudo pacman -S --needed github-cli
```

```bash
gh auth login
```

```bash
mkdir -p ~/Projects && cd ~/Projects && gh repo fork z1k01ff/omarchy-config --clone && ./omarchy-config/install
```

![The installer window, dressed as a keygen](installer/preview.png)

The window is a tribute to the keygens of the 2000s, tune included (press ♪). There is nothing to crack. Name your computer and press **INSTALL**. The log in the window is in Ukrainian.

- **INSTALL** adds the missing programs, puts the settings in place and starts the services. A terminal opens if a password is needed.
- **UPDATE** takes what is new here. It also happens by itself every 15 minutes.
- **ROLL BACK** undoes the last change.
- **UNINSTALL** returns every file as it was before the first install, and removes the ones that were added. Programs stay.

Before replacing a file it keeps a copy in `~/.local/state/omarchy-config/backup`, so your own Omarchy setup is safe, however customized. Uninstalling can be undone too, with ROLL BACK.

- It brings my choices: Ukrainian language, a Ukrainian and English keyboard, the Tokyo Night theme, and the programs in `packages/common.txt`. If you want others, first edit `common/.config/omarchy/language`, `common/.config/hypr/input.lua`, `common.theme` and that list.
- Your git name and email, passwords and keys are never touched.
- Plain Arch is not enough: these are settings for Omarchy's own shell. Install [Omarchy](https://omarchy.org) first.

Without a window: `./sync setup`, `./sync restore`, `./sync uninstall`.

## Take one plugin

```bash
git clone https://github.com/z1k01ff/omarchy-config.git /tmp/omarchy-config
cp -r /tmp/omarchy-config/common/.config/omarchy/plugins/zik-pc.weather ~/.config/omarchy/plugins/
omarchy bar put zik-pc.weather --section centerEnd
```

System Load has a repository of its own:

```bash
omarchy plugin add https://github.com/z1k01ff/omarchy-sysmon.git --enable
```

## Keep several computers the same

The PC is the source and the others follow it. Every 15 minutes a computer looks for something new here and puts in place only what changed. If Hyprland then reports an error, the previous files come back. It waits while the screen is locked.

```bash
./sync save       # on the PC: collect what I changed
./sync diff       # what differs between this computer and the repository
./sync apply      # put the repository's settings in place
./sync restore    # undo the last apply
./sync uninstall  # return everything as it was before the first install
./sync auto on    # follow the PC by itself; setup turns this on
```

## Layout

- `common/`: the same on every computer. `common.theme`, `common.icons` and `common.toggles` name the theme, the icons and the look switches.
- `hosts/<computer>/`: what depends on the hardware of one computer, including services only I need.
- `install` and `installer/`: the window. It runs the same `./sync` as the commands above.
- `packages/`: programs added to stock Omarchy.
- `archive/`: how the laptop looked before, in the style of Windows 11.

Files that match stock Omarchy are not kept here; they come with its updates.

## License

[MIT](LICENSE). Several plugins grew from Omarchy's own, which are MIT too. The window overview in `hosts/laptop/home/.config/quickshell/qs-hyprview` is a changed copy of [dom0/qs-hyprview](https://github.com/dom0/qs-hyprview) under GPL-3.0.
