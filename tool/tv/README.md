# 电视版开发说明

电视版的代码几乎都在上游没有的文件里，所以上游更新可以直接合并。

| 位置 | 内容 |
| --- | --- |
| `lib/tv/focus/` | 遥控器焦点：方向键移动、选中边框、长按菜单 |
| `lib/tv/player/` | 全屏播放时的按键和面板 |
| `lib/tv/login/` | 扫码登录页 |
| `lib/tv/cast/` | 投屏接收（DLNA：SSDP 发现、SOAP 控制、事件） |
| `android/app/tv.gradle`、`android/app/src/tv*` | 包名、签名、电视启动器入口和横幅 |
| `test/tv/` | 电视版的测试 |
| `tool/tv/` | 脚本；`ci/` 供组织的共用发布流程调用 |

上游文件里只有几处一两行的接入点，用这条命令可以全部列出来：

```bash
git diff upstream/main -- lib/ android/app/build.gradle.kts ':!lib/tv'
```

## 首次准备

需要 git、PowerShell（`brew install powershell`，上游的补丁脚本要用）、Android SDK 和 JDK 21。

```bash
tool/tv/setup.sh
```

它会下载项目指定版本的 Flutter 并打上上游的补丁，放在 `~/fvm/versions/<版本>-piliplus`，不影响其他 Flutter。

## 同步上游

```bash
tool/tv/sync_upstream.sh
```

它把上游 main 合并进来，并去掉上游自己的 GitHub Actions。有冲突时会列出文件并停下，不会推送。合并后重跑 `tool/tv/setup.sh` 和测试。

## 测试与构建

```bash
(cd tool/tv/ci && ./gradlew testDebugUnitTest)
```

```bash
tool/tv/build_debug.sh
```

调试版的应用名是「PiliPlus TV debug」，包名带 `.debug`，和发布版可以并存。它用 Flutter 的 profile 模式构建：debug 模式的代码不经编译，在电视上会很卡。默认构建 32 位（Chromecast），要 64 位就加参数 `android-arm64`。

模拟器上请在「设置 → 音视频设置」里关掉「开启硬解」：模拟器的硬件解码器会卡住或颜色不对。硬解只能在真机上测。

## 发布

改 `tool/tv/ci/version.properties` 里的 `versionName`（格式 `<上游版本>-tv.<序号>`），可以另写 `release-notes/<版本>.md`，推送到 main 后由 [cxxtms/workflows](https://github.com/cxxtms/workflows) 的共用流程测试、构建、签名并发布。
