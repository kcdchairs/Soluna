# Skyfade

**English** · [简体中文](README.zh-CN.md)　|　[Download](https://github.com/kcdchairs/Skyfade/releases/latest) · [Release notes](CHANGELOG.md) · [Report an issue](https://github.com/kcdchairs/Skyfade/issues)

Skyfade (formerly Soluna) switches between local photos or built-in macOS aerial wallpapers at local sunrise and sunset or on a schedule you set. Preview the day on a 24-hour timeline and check the next change from the menu bar.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/Skyfade-Dark.png">
  <img src="docs/images/Skyfade-Light.png" alt="Skyfade showing the Golden Gate at sunset, four wallpaper previews and the daily timeline" width="990">
</picture>

## Download and install

Requires **macOS 15 or later**. Choose **Apple menu → About This Mac** to identify your chip or processor. The app interface is in Simplified Chinese.

| Mac | Installer |
| --- | --- |
| Apple silicon (M series) | [Skyfade-AppleSilicon.dmg](https://github.com/kcdchairs/Skyfade/releases/latest/download/Skyfade-AppleSilicon.dmg) |
| Intel | [Skyfade-Intel.dmg](https://github.com/kcdchairs/Skyfade/releases/latest/download/Skyfade-Intel.dmg) |

**Upgrading from Soluna**　The new app has a different filename. Quit Soluna from the menu bar and move Soluna.app from Applications to the Trash. Keep your app data. Skyfade uses your existing settings, schedules and wallpaper backups.

Quit any running copy before installing. Open the disk image, drag Skyfade into Applications and open it. If the Dock icon is hidden, use the menu bar to open Settings and check the launch-at-login preference.

These builds use ad hoc signatures and have not been notarized by Apple. macOS may display a developer verification warning on first launch.

On supported macOS versions, choose **System Settings → Appearance → Icon & widget style → Dark → Auto** to switch between the light and dark Skyfade icons with system appearance.

## Personal photos

Choose **新建合集**, enter a name and drop in JPEG, PNG, HEIC or TIFF images. Use the arrows to reorder. Set fixed start times by dragging thumbnails, distribute images evenly from midnight, or align the first and second halves with sunrise and sunset. Save, scrub the timeline or choose **预览全天** for a 15-second preview. Choose **启用此组** and turn on **自动切换**. Reopen the guide under **设置 → 新功能与使用指南**.

Skyfade updates the macOS wallpaper store for all Spaces and displays, preserving the existing linking mode and separate screen saver choices. Originals stay in place. Local copies, including metadata, remain in `~/Library/Application Support/Soluna/Photos` after removal so desktop settings and backups remain usable. Check references before manually removing files.

Each multi-photo collection retains one HEIC path. Fixed and even schedules use h24. Solar schedules use native solar metadata and macOS chooses the frame. Skyfade reads recent wallpaper service events locally to match the current frame and next switch time. Other times are estimates. If no matching event is available, the entire timeline is estimated. No logs are uploaded. Renaming preserves the original filename. Older files remain available for backups.

## Set up a schedule

1. **Choose a collection.** Browse Golden Gate, Lake Tahoe or Sequoia. A checkmark identifies the scheduled collection. Selecting a thumbnail previews it. Choose **启用此组** to use the collection for scheduling.
2. **Download missing wallpapers.** Select **前往下载** to open System Settings → Wallpaper and download the corresponding landscapes. Availability depends on your macOS version and wallpaper catalog.
3. **Set the times.** Choose **日出日落** for local solar times or **自定义 → 编辑时段** to edit the schedule. Turn on **自动切换** to apply the current time slot.
4. **Keep Skyfade running.** Enable **登录时启动 Skyfade** in Settings to start at login. The menu bar remains available when the Dock icon is hidden.

| Action | Effect on the schedule |
| --- | --- |
| Set wallpaper · 设为壁纸 | A successful manual change pauses scheduling until you resume it. Waking, restarting or changing collections preserves the pause. |
| Run once · 立即执行计划 | Applies the current time slot and leaves the automatic switching preference unchanged. |
| Resume · 恢复自动切换 | Applies the current time slot immediately and schedules future changes. |

A time slot can span midnight, for example from 21:00 to 06:00. Gaps keep the previous wallpaper. Overlapping slots and identical start and end times must be corrected before saving.

## Backup and recovery

Skyfade writes the local macOS wallpaper configuration and reloads `WallpaperAgent`. Apple controls this file format, so system updates may affect compatibility.

Skyfade keeps the original configuration before its first change. To save a separate snapshot, open **设置 → 系统墙纸备份**. Backups contain system preferences only. They exclude images, videos and custom schedules.

> **Restore scope**　Restoring replaces wallpaper preferences for all Spaces and displays, including linked Lock Screen and screen saver settings. Skyfade saves the current configuration first and pauses scheduling after a successful restore. Choose **上次恢复前** to undo the last restore.

## Privacy and network use

- Skyfade calculates solar times on device. It does not upload or store coordinates. If location is unavailable, built-in collections use their fixed schedule and photo collections use 06:00 and 18:00 for sunrise and sunset.
- Update checks query GitHub for the latest release. You can turn off daily checks in Settings.
- macOS supplies the wallpaper assets. The installers do not bundle Apple’s wallpaper videos.

## Build from source

Use the Xcode 26 or later toolchain with the macOS 26 or later SDK. Run these commands from the repository root.

```bash
bash Tests/run.sh
bash 双击构建DMG.command
```

Tests use temporary preferences and leave the desktop unchanged. The build script produces both disk images on the Desktop by default. Set `SKYFADE_OUTPUT` to choose another output directory.

Packaging requires Python 3 and pip. If dmgbuild is missing, the script installs it into the build directory.
