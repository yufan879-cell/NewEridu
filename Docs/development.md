# 构建、验证与打包

## 构建

在 macOS 的图形登录会话中操作。`./build.command` 以当前架构构建桌面应用，最低部署版本为 macOS 14，`./build.command debug` 可关闭优化。发布 ZIP 在 Apple 芯片 Mac 上构建与验证。Intel 未测。

脚本只打包 Info.plist、可执行程序、图标、许可证和值班猫的四个文件，签名方式为 ad hoc。输出在 `dist/新艾利都值班室社区版.app`。同一目录已有合法社区版时会替换其 Contents，上一版暂留在 `.build/`。更新前请先退出旧进程。

## 验证

```sh
./Tests/run.sh
./build.command
APP="dist/新艾利都值班室社区版.app"
codesign --verify --deep --strict "$APP"
ERIDU_TEST_SESSION="$(uuidgen)" "$APP/Contents/MacOS/Eridu" --audit --system-check --startup-check
ERIDU_TEST_SESSION="$(uuidgen)" "$APP/Contents/MacOS/Eridu" --audit --system-check --boards --community
```

- 第一个命令用模拟目录和合成数据，检查屏幕定位、桌宠尺寸、角色包导入导出与动画序列、文件拖放和微信附件路径匹配。
- 启动检查使用独立临时存档，确认首帧、偏好恢复、打赏菜单和目标网址，不打开浏览器。
- 最后一个命令把控制中心的离屏预览保存在 `dist/.build/audit/`。提交截图前核对是否含个人信息。其他历史验收入口可能依赖私有素材，不适合作为社区版通用测试。

## 可选的八人视觉包

`Tools/cast_pack.py` 从显式指定的已审核资源目录生成独立数据文件，不修改源文件。开发者需要自行准备有权使用的输入，本仓库没有提供这些输入。请把结果保存到仓库以外。

```sh
/usr/bin/python3 -IB Tools/cast_pack.py "$HOME/MyLibrary/Resources" "$HOME/NewEridu-Cast8-v1.eridupack"
./Tests/cast.sh "$HOME/NewEridu-Cast8-v1.eridupack"
```

格式为八字节的 `NECAST01`、四字节大端清单长度、UTF-8 JSON 清单和顺序存放的文件内容。每项含相对路径、字节数和 SHA-256。`CastArchive.swift` 固定了随发布版验证过的清单摘要，非配套内容不会被接受。若制作自己的版本，请先审查素材和权限，再更新源码中的 `manifestID`，重新编译并使用配套文件测试。不要关闭摘要检查。

导入器不会从包里执行脚本。`LocalLibrary` 在主线程切换库并清除旧的图像和动作索引，用户设置继续使用社区版的独立目录。`Tests/cast.sh` 在隔离存档中验证文件打开回调、切换角色、待机解码、重复安装、截断文件和下次启动。该测试需要图形登录会话和额外约 2 GB 临时空间。

## 可选的八人语音包

仅使用允许处理的本地文件。`Resources` 需要八份原始 `Packs/<角色>/voices.json` 和 `VoiceVariants.json`、`MotionVoiceCues.json`、`TrioVoiceCues.json`。第二个参数是这些索引内 WAV 相对路径的共同起点。构建时需要足够的临时空间。

```sh
/usr/bin/python3 -IB Tools/voice_pack.py "$HOME/MyLibrary/Resources" "$HOME/MyRecordings" "$HOME/NewEridu-Voice8-v1.eriduvoice"
./Tests/voices.sh "$HOME/NewEridu-Voice8-v1.eriduvoice" "$HOME/NewEridu-Cast8-v1.eridupack"
```

`VoiceEncode.swift` 使用系统 AAC 编码器，把 WAV 转成 M4A，保留声道数并逐个解码校验时长。打包脚本移除 M4A 的空白预留区，调整偏移，不改动 AAC 载荷。原始文件保持不变。不同系统版本或编码器的输出可能不同。

格式与视觉包共用流式读取器。语音包标识为 `NEVOIC01`，清单上限为 4 MiB，内容只允许 JSON 与 M4A。打包器将每段录音归到 `Audio/<角色>/<记录 ID>-<语种>.m4a`。开发者如需构建自己的配套版本，请先核对清单、权限、素材数量和所有录音，更新 `VoiceArchive.manifestID` 及相应的数量检查后重新构建。不要关闭校验。

`VoiceLibrary.swift` 负责连接索引与录音。测试在隔离目录内检查两种安装顺序、重复安装、重启、损坏文件、收藏、动作配音和中日文解码。请为测试额外保留约 4 GB，测试完成后临时目录自动清理。

## 生成发布文件

先运行构建和验证，再执行 `/usr/bin/python3 -I -B Tools/release.py`。脚本在 `dist/` 下创建一个新的发布目录，包含 macOS 应用 ZIP、源码 ZIP 和 `SHA256SUMS.txt`。若改动了文件布局，请同步调整脚本清单。打包前请自行检查新增代码与媒体的内容和来源。

## 源码入口

| 模块 | 对应实现 |
| --- | --- |
| 启动、热键和桌面窗口 | [EntryPoint](../Sources/Eridu/EntryPoint.swift)、[Desktop](../Sources/Eridu/Desktop.swift) |
| 应用状态、图片与角色库 | [Library](../Sources/Eridu/Library.swift)、[LocalLibrary](../Sources/Eridu/LocalLibrary.swift) |
| 工坊、序列帧与播放 | [Workshop](../Sources/Eridu/Workshop.swift)、[FrameAssets](../Sources/Eridu/FrameAssets.swift)、[IdleCanvas](../Sources/Eridu/IdleCanvas.swift) |
| 文件、工作流与专注 | [Station](../Sources/Eridu/Station.swift)、[FlowHub](../Sources/Eridu/FlowHub.swift)、[Study](../Sources/Eridu/Study.swift) |
| 自愿打赏 | [ProjectSupport](../Sources/Eridu/ProjectSupport.swift)、[控制中心](../Sources/Eridu/ControlCenter.swift)、[GitHub 赞助配置](../.github/FUNDING.yml) |

## 开发参考

[待机动画工具](../Tools/Idle/README.md)用于制作符合既有骨架和尺寸约定的帧包，依赖自备输入。应用构建不调用 Blender。

[本地 AI 引擎](../Resources/AI/Engine/)含 Python 与 C++ 代码，`weights.json` 仅记录预期文件大小和摘要。`Tools/BuildAI.sh` 只编译 Apple 芯片的本地计算库。实验代码还依赖 Python、NumPy、PyTorch、tokenizers、适配的模型、角色配置和参考数据。社区版的构建脚本不安装或打包这些组件。外接角色库不会作为推理程序的来源。
