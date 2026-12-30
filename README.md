# 新艾利都值班室 · NewEridu
[![Release](https://img.shields.io/github/v/release/yufan879-cell/NewEridu)](https://github.com/yufan879-cell/NewEridu/releases/latest) [![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE) ![macOS](https://img.shields.io/badge/macOS-14%2B-lightgrey) ![Swift](https://img.shields.io/badge/Swift-5.9-orange) [![Downloads](https://img.shields.io/github/downloads/yufan879-cell/NewEridu/total)](https://github.com/yufan879-cell/NewEridu/releases)

[下载 macOS 程序](https://github.com/yufan879-cell/NewEridu/releases/download/v0.24.0/NewEridu-0.24.0-macOS-arm64.zip) · [下载源码](https://github.com/yufan879-cell/NewEridu/releases/download/v0.24.0/NewEridu-0.24.0-source.zip) · [SHA-256 校验文件](https://github.com/yufan879-cell/NewEridu/releases/download/v0.24.0/SHA256SUMS.txt) · [发布说明](https://github.com/yufan879-cell/NewEridu/releases/tag/v0.24.0)

> 素材包说明：本次仅发布程序、源码及校验文件，视觉和语音素材包未发布。素材包的公开分发需要官方授权；用户可以自己提取有权使用的素材并导入，请遵守权利人的相关条款。

一只会帮你收文件的 Mac 桌宠。用 Swift、AppKit 和 SwiftUI 开发，灵感来自《绝区零》。

从下载目录拖来一份 PDF，从聊天窗口再拿两张图，全都丢给桌宠。等写完邮件，点它身上的文件徽标，勾选三份附件，一次拖进邮件。还可以让它陪你专注 25 分钟。

**社区版 0.24.0**　macOS 14+ · Apple 芯片 · [MIT](LICENSE) · [在爱发电支持作者](https://afdian.com/a/wszzhylcfyyy)

![社区版控制中心。左下角是爱发电入口，首页可导入视觉包、语音包或添加自己的角色。](Docs/home.png)

## 安装和换班

1. 从本仓库的 **Releases** 下载 `NewEridu-0.24.0-macOS-arm64.zip`，解压后打开「新艾利都值班室社区版」。应用使用本机临时签名，未经 Apple 公证。若系统阻止打开，可按下方步骤从源码构建。
2. **有八人视觉包**时，双击 `NewEridu-Cast8-v1.eridupack` 即可导入。也可以点首页「导入八人包」选择这个文件。第一次从值班猫开始导入时，千夏会直接上桌，另外七位可以在「角色选择」里换班。无需解压或重启。[八人名单、资源说明和排查](Docs/characters.md)
3. **有八人语音包**时，双击 `NewEridu-Voice8-v1.eriduvoice`，或从首页点「导入语音包」。可直接在「语音收藏馆」选择角色试听。语音和视觉包支持任意顺序，也可以在访达中同时选中两个文件打开。安装完成后按角色匹配配音，不用重启。[语音内容与管理](Docs/characters.md#八人语音包)
4. **只下载主程序**也能使用值班猫。右键调大小或切换模式，把文件拖给它，再点文件徽标，试试把不同目录的文件一起拖走。
5. **换成自己的角色**。点首页「角色工坊」，填一个新角色名，点「从立绘添加」，选择有权使用的透明 PNG，再点「设为默认并切换」。也可以[使用已有的兼容角色库](Docs/characters.md)。
6. 点「专注一轮」开始计时。关掉控制中心后桌宠继续值班。找不到它时，从菜单栏猫形图标选「召回并恢复控制」。

## 桌宠能做什么

| 想做的事 | 去哪里 |
| --- | --- |
| 让几位伙伴轮班或同时在桌面出现 | 多人联动 → 同屏、加入轮换 |
| 改昵称、设置摸头回应、绑定一段动作 | 角色工坊的素材管理、点击区域和事件绑定 |
| 用一组图片或 GIF 做自己的待机动作 | 角色工坊 → 分层与帧 |
| 暂存截图、合并 PDF、批量处理图片 | 随身文件站、格式转换、工作流中心 |
| 写目标、开番茄钟、记待办和日记 | 专注与学习、日记与提醒 |

默认快捷键为 ⌃⌥F 打开文件站，⌃⌥S 打开控制中心，⌃⌥R 召回桌宠，⌃⌥H 隐藏或恢复，⌃⌥M 静音，⌃⌥P 切换鼠标穿透。可在「快捷键」中修改。

## 社区版包含什么

随包提供值班猫、桌宠程序、角色工坊和桌面工具。项目保留原工程的衣装、步行、待机与语音系统，具体演出取决于你自己的资源。**应用 ZIP 和源码 ZIP 不含游戏角色素材**。可选视觉包与程序分开保存，包含 8 位角色、18 套动态衣装和 20 段待机，不含原始模型、录音、字幕库或官方画集。独立语音包提供 7,897 段中文和 7,071 段日文录音、字幕及动作配音索引。两个可选资源包均不适用代码的 MIT 许可。这是独立爱好者项目，与游戏官方无隶属关系。

本地 AI 的接口和引擎源码供开发参考。发布的应用不含推理后端、模型权重、角色知识库和参考录音，无法直接聊天或合成语音。部分 Office、音视频和 WebP 转换需另装 LibreOffice、FFmpeg 或 cwebp。基础桌宠和专注计时可离线使用。

## 从源码构建

在安装了 Xcode 命令行工具的 Mac 上，进入仓库根目录运行以下命令。项目使用 Swift 5.9 或更新工具链，未依赖第三方 Swift 包。

```sh
./build.command
open "dist/新艾利都值班室社区版.app"
```

用 `./Tests/run.sh` 运行独立测试。参阅[构建、验证与打包](Docs/development.md)和[贡献指南](CONTRIBUTING.md)。

## 数据和权限

- 社区版单独保存设置和记录，位置为 `~/Library/Application Support/NewEriduCommunity/`。本地备份可能包含明文日记、偏好和文件路径，请妥善保管。
- 普通文件可能只保留原件引用。请把重要文件另存到长期使用的位置。在文件夹视图里改名、移入废纸篓等操作会影响磁盘原件。
- 访问文件夹时 macOS 可能请求权限。「微信代点下载」默认关闭，选用时需要辅助功能权限，用于尝试点击你拖入的单个附件对应的下载按钮。
- 「打赏作者」仅在主动点击时用浏览器打开[爱发电主页](https://afdian.com/a/wszzhylcfyyy)。所有功能免费，打赏完全自愿，应用不经手支付。

## 许可

原创程序、随附值班猫及项目文档使用 [MIT 许可证](LICENSE)，署名 NewEridu Contributors。游戏名称、商标、角色及第三方素材归各自权利人所有，项目许可证不授予这些素材的使用或再分发权。请只导入可信且有权使用的内容。
## 常见问题

**不导入素材包能使用吗？** 可以使用随包提供的值班猫和桌面工具。视觉及语音素材需另行取得使用权。

**应用打不开怎么办？** 预编译版本未经 Apple 公证；也可按照上面的步骤从源码构建。

## 赞助

如果你也喜欢新艾利都的伙伴，欢迎请开发者喝一杯咖啡。你的支持会成为我持续更新桌宠的动力！

[爱发电赞助入口](https://afdian.com/a/wszzhylcfyyy)
