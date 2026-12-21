# Soluna

[English](README.md) · **简体中文**　|　[下载最新版](https://github.com/kcdchairs/Soluna/releases/latest) · [更新日志](CHANGELOG.md) · [反馈问题](https://github.com/kcdchairs/Soluna/issues)

Soluna 根据当地日出、日落或自定义时间表，自动切换 macOS 内置的动态墙纸。你可以在 24 小时时间轴上预览全天安排，也可以从菜单栏查看下一次切换时间。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/Soluna-Dark.png">
  <img src="docs/images/Soluna-Light.png" alt="Soluna 主窗口，展示金门大桥夕阳预览、四个时段和当天的切换计划" width="990">
</picture>

## 下载与安装

需要 **macOS 15 或更高版本**。在苹果菜单中打开「关于本机」，根据芯片或处理器选择安装包。

| Mac 类型 | 安装包 |
| --- | --- |
| Apple 芯片（M 系列） | [Soluna-AppleSilicon.dmg](https://github.com/kcdchairs/Soluna/releases/latest/download/Soluna-AppleSilicon.dmg) |
| Intel 处理器 | [Soluna-Intel.dmg](https://github.com/kcdchairs/Soluna/releases/latest/download/Soluna-Intel.dmg) |

打开磁盘映像，将 Soluna 拖入「应用程序」。升级前请先从菜单栏退出旧版。当前构建采用临时签名，未经 Apple 公证，首次打开时 macOS 可能会提示无法验证开发者。

## 设置切换计划

1. **选择系列。** 在侧栏浏览金门大桥、太浩湖或红杉森林。勾号标记当前计划使用的系列。点击缩略图只会预览，点击「启用此组」才会更换计划使用的系列。
2. **准备墙纸。** 如果预览区显示「前往下载」，请在「系统设置 → 墙纸」中下载对应的风景。可用资源取决于 macOS 版本及系统墙纸目录。
3. **选择时间。** 在「今日计划」中选择「日出日落」，或选择「自定义 → 编辑时段」。开启「自动切换」后，Soluna 会立即执行当前时段的计划。
4. **保持运行。** 如需每次登录后继续执行计划，请在「设置」中开启「登录时启动 Soluna」。隐藏 Dock 图标后，仍可从菜单栏打开主窗口。

| 操作 | 对自动切换的影响 |
| --- | --- |
| 设为壁纸 | 手动设图成功后持续暂停。唤醒、重启或换组都不会自动恢复。 |
| 立即执行计划 | 只应用当前时段的墙纸，保留开关状态。 |
| 恢复自动切换 | 立即应用当前时段的墙纸，之后继续按计划切换。 |

自定义时段可以跨越午夜，例如 21:00 至次日 06:00。时段之间有空档时，上一张墙纸会持续显示。起止时间相同或时段重叠时，需要调整后才能保存。

## 配置与恢复

Soluna 通过写入本机墙纸配置并重新加载 `WallpaperAgent` 应用动态墙纸。该配置格式由 macOS 管理，系统升级可能影响兼容性。

首次修改前，Soluna 会保留原配置。你也可以在「设置 → 系统墙纸备份」中手动备份。备份只包含系统配置，不包含图片、视频或 Soluna 的自定义时间表。

> **恢复范围**　恢复会替换所有空间和显示器的墙纸配置，包括关联的锁屏和屏幕保护程序设置。Soluna 会先保存当前配置，恢复成功后暂停自动切换。如需撤销，请选择「上次恢复前」。

## 隐私与网络

- 日出日落时间由设备本地计算。Soluna 不上传或持久保存坐标，无法获取位置时使用自定义时间。
- 检查更新时，Soluna 会向 GitHub 查询最新正式版。可在「设置」中关闭每日检查。
- 墙纸资源由 macOS 提供，安装包不包含 Apple 的墙纸视频。

## 从源码构建

在 macOS 上使用 Xcode 26 或更新版本的工具链和 macOS 26 或更新版本的 SDK。在仓库根目录运行以下命令。

```bash
bash Tests/run.sh
bash 双击构建DMG.command
```

测试使用临时配置，不更改当前桌面。构建脚本默认在桌面生成两种架构的 DMG，可通过环境变量 `SOLUNA_OUTPUT` 指定输出目录。
