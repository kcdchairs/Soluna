# Soluna

[English](README.md) | [简体中文](README.zh-CN.md)

Soluna switches the built-in Golden Gate, Lake Tahoe and Sequoia wallpapers by time of day, following sunrise and sunset where you are: morning shot in the morning, sunset in the evening, night view after dark. Don't want to follow the sun? Set the switch times yourself.

macOS 15 or later only.

## What's in it

- Three system wallpaper sets: Golden Gate (Day / Sunset / Evening / Night), Lake Tahoe (Morning / Day / Evening / Night), Sequoia National Park (Sunrise / Morning / Night)
- Uses the original wallpapers from System Settings, not generated images
- Set the start and end time of each wallpaper yourself
- Or skip fixed times and follow local sunrise and sunset
- After sleep or shutdown, it catches up to the current time slot on wake (needs launch at login)
- Liquid Glass interface on macOS 26+, standard material on macOS 15
- Update reminders, plus manual update check

## Usage

1. Download the DMG from Releases: `Soluna-AppleSilicon.dmg` for M-series Macs, `Soluna-Intel.dmg` for Intel Macs. Drag Soluna into Applications
2. Open it and pick a wallpaper set
3. For wallpapers you haven't downloaded yet, click the button to jump to System Settings → Wallpaper → Landscape and download them there
4. Back in Soluna, the cards become clickable once the download finishes
5. Turn on auto-switch and launch at login, then forget about it

First launch blocked by macOS? Right-click Soluna → Open, or allow it in System Settings → Privacy & Security.

## Build it yourself

With Xcode Command Line Tools installed:

```bash
chmod +x 双击构建DMG.command && ./双击构建DMG.command
```

Both Apple Silicon and Intel DMGs will appear on your Desktop.

## Requirements

macOS 15 / 26 / 27.

## Notes

- The wallpapers belong to Apple. This project doesn't bundle or redistribute them.
- Free. Issues welcome.
