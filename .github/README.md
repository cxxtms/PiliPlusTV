<div align="center">
    <img width="120" height="120" src="../assets/images/logo/logo.png">
    <h1>PiliPlus TV</h1>
    <p><a href="https://github.com/lemonteaau/PiliPlus">PiliPlus lemontea fork</a> 的安卓电视版，为 Chromecast（带 Google TV）和其他安卓电视设备适配遥控器。</p>
</div>

## 和手机版的区别

- **遥控器操作**：所有页面都能用方向键、确定键和返回键操作，选中的内容有明显边框。视频自动全屏；全屏时按左右键快退快进，按上下键打开面板（选集、弹幕、画质、倍速、字幕、点赞、相关视频）。
- **扫码登录**：登录页直接显示大二维码，用手机上的哔哩哔哩官方 App 扫码即可。
- **接收手机投屏**：手机上的 PiliPlus **不用换版本**，在视频页点「投屏」，选择名字以「(PiliPlus)」结尾的设备。B 站视频会在电视上以原视频打开，弹幕、选集和画质都可用；其他支持 DLNA 的应用也能投普通视频。手机和电视要在同一个局域网，并且电视上开着本应用。
- 独立包名 `com.cxxtms.piliplustv`，可以和手机版同时安装。

全部按键说明在「设置 → 电视与遥控器」。其余功能与[上游](https://github.com/lemonteaau/PiliPlus#readme)相同。

## 下载

到 [Releases](../../../releases/latest) 下载：

| 设备 | 文件 |
| --- | --- |
| Chromecast（带 Google TV）等多数电视设备 | `…-armeabi-v7a.apk` |
| 64 位系统的电视设备 | `…-arm64-v8a.apk` |

应用内的「检查更新」也从这里下载。

## 开发

电视版的改动和同步上游的步骤见 [tool/tv/README.md](../tool/tv/README.md)。

## 许可与致谢

[GPL-3.0](../LICENSE)。本项目基于 [lemonteaau/PiliPlus](https://github.com/lemonteaau/PiliPlus)，它的上游是 [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)，源自 [PiliPalaX](https://github.com/orz12/PiliPalaX) 和 [pilipala](https://github.com/guozhigq/pilipala)。完整致谢见[上游的说明](../README.md#致谢)。
