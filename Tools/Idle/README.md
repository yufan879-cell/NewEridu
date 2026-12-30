# 待机动画制作工具

这套开发工具独立于应用构建。仓库保留时间轴、骨骼求解、光栅化和帧包编码的源码，输入模型、贴图、渲染结果和第三方依赖由开发者自行准备。以下为原工程的输入约定，使用前请确认你拥有相应权限。

- 在仓库根目录运行 `zsh Tools/Idle/build-renderer.zsh` 编译 C++ 光栅器，需要 libpng，可通过 `LIBPNG_PREFIX` 指定前缀。
- Blender 后台脚本 `render.py` 使用 Blender 自带的 Python 和 NumPy。`stage.py` 在仓库的上一级按 `*/*/<模型名>.fbx` 查找模型，同目录放贴图。请使用单独的工作目录和可信输入。
- `pack.py` 用支持 WebP 的 Pillow 处理 `.build/Idle21/frames/<片段>` 下的连续 RGBA PNG。生成的 `.frames` 和 `.json` 位于 `Resources/Idles/`，同名旧文件会被替换。请自行备份。
- 索引按每秒 50 帧记录裁剪框和字节长度。播放器按偏移读取各帧，沿用统一的脚底线与站高。社区版只从已连接的本地角色库读取这类数据。

| 片段 | FBX 文件名，不含扩展名 | 动作和形变 |
| --- | --- | --- |
| dance | Sunna | sunna、footwork、counterstep、hem、dynamics、wrist |
| phone | Sunna | sunna、handheld |
| spirit | Miyabi | miyabi、katana、pleats、wrist |
| bird | YixuanCostume | yixuan、silk、perch |
| blade | YeShunguang | shunguang、turning、seal、swordhand |
| trio | Eldreda、Lindverne、Dracaene | sunbringer、constellation、shaft、sole |
| duet | Lindverne、Dracaene | whisper、sole |
| wing / moon | Remielle / RemielleCostume1 | remielle、featherwork、preen |
| teaDance / teaPhone | Sunna | teatime、sunna、counterstep、handheld |
| pinkDance / pinkPhone | Sunna | sundress、sunna、counterstep、handheld |
| garden | Miyabi | garden、miyabi、katana、pleats |
| cloud | YixuanCostume 及本机 Yixuan.pmx | cloud、pmxreader、yixuan、perch |
| dawn | YeShunguang | dawnlight、shunguang、swordhand |
| parade / secrets | 对应的三位或两位挽昼 | outing、sunbringer、whisper、shaft |
| treasure | Eldreda、Lindverne、Dracaene | outing、treasure、dynamics |
| tide | Remielle | tide、remielle、featherwork、preen |

`wardrobe.py` 分配衣装和时间轴。`atelier.py` 提供衣料、几何裁片和局部变形。主衣装与替换服饰共用骨架时，先关闭被遮住的部分，再添加新衣装。仪玄原皮另读项目上级 `仪玄/*/Yixuan.pmx` 及其配套贴图，用到观海子的模型。请保留本机的原始说明和使用条件，不要将模型或贴图加入发布文件。
