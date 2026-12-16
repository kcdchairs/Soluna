# Soluna

[English](README.md) | [简体中文](README.zh-CN.md)

Automatically switch macOS system wallpapers by time of day.

Sol (sun) + Luna (moon) = Soluna.

## Features

- **Three system wallpaper sets**: Golden Gate (Day / Sunset / Evening / Night), Lake Tahoe (Morning / Day / Evening / Night), Sequoia National Park (Sunrise / Morning / Night)
- Uses the original wallpapers from System Settings → Wallpaper → Landscape, not generated images
- Freely set the start and end time for each wallpaper
- Follow local sunrise and sunset
- Wakes up to the current time slot after sleep or shutdown (with launch at login)
- Liquid Glass interface (official macOS 26+ Liquid Glass)
- Automatic and manual update checks (GitHub Releases)

## Usage

1. Download `Soluna.dmg` from Releases and drag Soluna into Applications
2. Open Soluna and pick a wallpaper set
3. For wallpapers not yet downloaded, click "去系统设置下载" and download them in System Settings → Wallpaper → Landscape
4. Back in Soluna, downloaded cards become clickable automatically
5. Turn on auto-switch and launch at login

First launch: if macOS blocks the app, right-click Soluna → Open, or allow it in System Settings → Privacy & Security.

## Build from source

Requires Xcode Command Line Tools:

```bash
chmod +x 双击构建DMG.command && ./双击构建DMG.command
```

`Soluna.dmg` will be created on your Desktop.

## Requirements

macOS 15 / 26 / 27 (Liquid Glass on macOS 26 and 27; macOS 15 falls back to standard material).

## Notes

- Wallpaper files come from macOS built-in aerial wallpapers, copyright Apple. This project does not redistribute wallpaper files.
- Free and open source. Issues welcome.
