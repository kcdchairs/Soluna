# Soluna

**English** · [简体中文](README.zh-CN.md)　|　[Download](https://github.com/kcdchairs/Soluna/releases/latest) · [Release notes](CHANGELOG.md) · [Report an issue](https://github.com/kcdchairs/Soluna/issues)

Soluna switches between built-in macOS aerial wallpapers at local sunrise and sunset or on a schedule you set. Preview the day on a 24-hour timeline and check the next change from the menu bar.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/Soluna-Dark.png">
  <img src="docs/images/Soluna-Light.png" alt="Soluna showing the Golden Gate at sunset, four wallpaper previews and the daily timeline" width="990">
</picture>

## Download and install

Requires **macOS 15 or later**. Choose **Apple menu → About This Mac** to identify your chip or processor. The app interface is in Simplified Chinese.

| Mac | Installer |
| --- | --- |
| Apple silicon (M series) | [Soluna-AppleSilicon.dmg](https://github.com/kcdchairs/Soluna/releases/latest/download/Soluna-AppleSilicon.dmg) |
| Intel | [Soluna-Intel.dmg](https://github.com/kcdchairs/Soluna/releases/latest/download/Soluna-Intel.dmg) |

Open the disk image and drag Soluna into Applications. If you are upgrading, quit the previous version from the menu bar first. These builds use ad hoc signatures and have not been notarized by Apple. macOS may display a developer verification warning on first launch.

## Set up a schedule

1. **Choose a collection.** Browse Golden Gate, Lake Tahoe or Sequoia. A checkmark identifies the scheduled collection. Selecting a thumbnail previews it. Choose **启用此组** to use the collection for scheduling.
2. **Download missing wallpapers.** Select **前往下载** to open System Settings → Wallpaper and download the corresponding landscapes. Availability depends on your macOS version and wallpaper catalog.
3. **Set the times.** Choose **日出日落** for local solar times or **自定义 → 编辑时段** to edit the schedule. Turn on **自动切换** to apply the current time slot.
4. **Keep Soluna running.** Enable **登录时启动 Soluna** in Settings to start at login. The menu bar remains available when the Dock icon is hidden.

| Action | Effect on the schedule |
| --- | --- |
| Set wallpaper · 设为壁纸 | A successful manual change pauses scheduling until you resume it. Waking, restarting or changing collections preserves the pause. |
| Run once · 立即执行计划 | Applies the current time slot and leaves the automatic switching preference unchanged. |
| Resume · 恢复自动切换 | Applies the current time slot immediately and schedules future changes. |

A time slot can span midnight, for example from 21:00 to 06:00. Gaps keep the previous wallpaper. Overlapping slots and identical start and end times must be corrected before saving.

## Backup and recovery

Soluna writes the local macOS wallpaper configuration and reloads `WallpaperAgent`. Apple controls this file format, so system updates may affect compatibility.

Soluna keeps the original configuration before its first change. To save a separate snapshot, open **设置 → 系统墙纸备份**. Backups contain system preferences only. They exclude images, videos and custom schedules.

> **Restore scope**　Restoring replaces wallpaper preferences for all Spaces and displays, including linked Lock Screen and screen saver settings. Soluna saves the current configuration first and pauses scheduling after a successful restore. Choose **上次恢复前** to undo the last restore.

## Privacy and network use

- Soluna calculates solar times on device. It does not upload or store coordinates. If location is unavailable, it uses the custom schedule.
- Update checks query GitHub for the latest release. You can turn off daily checks in Settings.
- macOS supplies the wallpaper assets. The installers do not bundle Apple’s wallpaper videos.

## Build from source

Use the Xcode 26 or later toolchain with the macOS 26 or later SDK. Run these commands from the repository root.

```bash
bash Tests/run.sh
bash 双击构建DMG.command
```

Tests use temporary preferences and leave the desktop unchanged. The build script produces both disk images on the Desktop by default. Set `SOLUNA_OUTPUT` to choose another output directory.
