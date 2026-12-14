# 贴吧 Lite · iOS

SwiftUI 第三方贴吧客户端，面向 iPhone 与 iPad。移植自 [Aur5411/TiebaApp](https://github.com/Aur5411/TiebaApp) 的 1.9.1 版本。本仓库保留 Android 主分支完整提交历史和源码，另有 [GitHub Fork](https://github.com/Pedrol1908/TiebaApp)。

**[下载 iOS 预览版 34（未签名 IPA）](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-34/Tieba-unsigned.ipa)** · [发布页及校验值](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-34) · [功能核对与已知差异](PORTING.md) · [设置对照](PREFERENCES.md) · [Android 原始文档](README.android.md)

要求 iOS / iPadOS 27.0 或更高版本。IPA 没有内置签名，安装时需使用自己的有效 Apple 开发签名与描述文件。可直接用 Xcode 打开 Tieba.xcodeproj，选择自己的开发团队和可用的 Bundle Identifier，在已配对的设备上运行。

[第 34 版真机验收清单](CHECKLIST.md)共 29 项。先核对原始 IPA 摘要，签名安装后用游客身份测试 01–08、23、26、28、29。也可以[下载离线填写页面](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-34/CHECKLIST.html)，在浏览器中记录结果，关闭前导出或复制报告。第 29 版的吧页可能误显示未签到，请优先使用当前版本。旧版配套文件可从[第 27 版](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-27)和[第 25 版](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-25)下载。

## 使用

- 游客可浏览推荐、热帖、热榜和吧内帖子，查询 UID，查看公开资料。搜索框支持贴吧链接，帖子菜单提供排序和跳转。
- 使用百度网页登录后可切换账号，也可以在账号管理中刷新登录状态。登录凭据放在本机钥匙串。安全模式默认开启，应用会拦截社区写入。
- 设置里可调整阅读、导航、正则屏蔽和记录偏好。可以从自选照片提取主题色，或在大图浏览时收藏表情。第三方回帖镜像需要主动开启，启用后仅在官方回帖为空时发送公开的用户 ID 与页码。
- 发布、互动和签到依赖服务端核验，尚未完成真实账号和真机验收。部分 Android 平台功能缺少等价实现，请先查看[核对表](PORTING.md)。

## 第 34 版

- 可以在「设置 → 签到黑名单」提前输入尚未关注的吧。旧版一键签到页面取消勾选的记录会保留。名单由本机账号共用，一键签到和每日自动签到都会跳过排除项。单独在吧页手动签到仍由本人决定。
- 修复关注动态空白和吧页签到状态错误。关注列表按账号保存刷新时间。查看单个吧时可以选择通用栏目和排序，支持按吧记住发布时间或回复时间。
- 支持在帖子列表中点赞或取消。列表与详情共用状态，遇到超时请先刷新核对。取消关注时可明确选择「保留关注」。
- 在设置中调整图片与视频圆角。在「关于」页快速连续点按版本号 7 次可切换实验功能。已开启的自动预览版检查可以随时关闭。
- Xcode 27.1 和 iOS SDK 27.1 编译。离线测试处理 115 个模拟响应。37 项游客联网检查通过。仅更改应用隐私声明和核对工具后重新打包。[同一份 Swift 代码的 12 条 iPhone 点按测试](https://github.com/Pedrol1908/Tieba/actions/runs/49206689582)全部通过，复核了 14 个 iPhone 和 4 个 iPad 模拟器画面。[查看构建记录](https://github.com/Pedrol1908/Tieba/actions/runs/49210076268)。
- [设置对照](PREFERENCES.md)覆盖上游的 69 个委托属性。真机签名、账号操作、跨日后台运行和稳定性仍需单独验证。

## 第 29 版

- 在「设置 → 颜色与背景」选择本地图片或打开推荐壁纸。拖动、捏合或用滑块调整裁切区域，点「使用」才保存。支持从背景图提取颜色、选择阅读底色、调节不透明度和模糊。系统开启「降低透明度」时隐藏背景图片。
- 推荐壁纸仅在主动打开后访问上游的第三方图源。目录缓存可清理，不会连带删除已经保存的背景图。来源、网络和文件处理详见[核对表](PORTING.md)。
- 首页「只推荐已关注的吧」按吧 ID 筛选，变更设置或关注关系后刷新。收起列表图片后仍可点图片数量进入图集。
- 检查更新时，GitHub 接口限流或返回部分服务端错误会改查项目的公开发布订阅，并核实 IPA 下载入口。不会自动安装。
- 使用 Xcode 27.1 和 iOS SDK 27.1 编译。两套 Swift 离线测试覆盖 88 个模拟响应，34 项游客联网检查和 8 条 iPhone 点按测试通过。复核了 14 个 iPhone 和 4 个 iPad 模拟器画面。[查看构建记录](https://github.com/Pedrol1908/Tieba/actions/runs/49098445401)。

## 第 27 版

- 编辑器支持切换本次上传的原图选项。多张图片按选取顺序分别换行。未经处理的原文件需额外允许，提交前会再次确认。每个上传分块都会重新检查当前账号和安全模式。
- 新主题默认在个人主页隐藏。回复楼中楼时增加目标用户标记，使用文字和默认表情。旧草稿保留已有隐私选项。回复成功后可显示服务端返回的经验增量。
- 手动和每日签到都会复查账号与排除列表。缺页、重复页或批量结果不完整会提示核对。单吧签到检查返回账号和状态，显示实际返回的经验增量。
- 「我的关注」可以筛选互关，在自己的列表中确认取消或恢复关注。支持查看关注和粉丝总数。安全模式下不显示修改关系的按钮。
- Xcode 27.1 与 iOS SDK 27.1 编译。两套 Swift 离线测试覆盖 73 个模拟响应，32 项游客联网检查和 6 条 iPhone 模拟器点按测试通过。[查看构建记录](https://github.com/Pedrol1908/Tieba/actions/runs/49088462362)。

## 第 25 版

- 长帖倒序从最新回复开始。点击卡片上的回复数可以跳到回复区。翻页从上一页最后一条回复继续，按楼号跳转会核对实际楼层。历史记录可恢复楼号和「只看楼主」状态。
- 收藏列表支持查看更新楼层、跳到最新回复和移除失效记录。后台提醒按回复、提及和赞分别处理。切换账号时清理旧通知。
- 可以粘贴分享文案预览贴吧或帖子，使用「静谧蓝」「深邃灰」「纯黑」夜间配色。修复第 22 版可选镜像把普通回复误判为楼中楼的问题。
- 补充投票、验证码、回帖编号和分块上传的错误处理。写入超时后不会自动重发，请先在官方客户端核对结果。默认关闭原文件上传，未处理的图片可能包含拍摄位置。
- Xcode 27.1 与 iOS SDK 27.1 编译。通过 32 项游客联网检查，另用 37 个模拟响应核对请求和错误处理。复核了 13 个 iPhone、3 个 iPad 模拟器画面，5 条 iPhone 点按测试全部通过。[查看构建记录](https://github.com/Pedrol1908/Tieba/actions/runs/49080301007)。

## 快捷入口

在吧页菜单点「复制本吧快捷链接」，可以粘贴到「打开指定贴吧」快捷指令中，也可以直接输入完整吧名。

在系统「快捷指令」中使用「打开贴吧功能」，可选择搜索、我的消息、我的收藏和签到。签到快捷入口只打开页面。部分功能需先登录或关闭安全模式。

支持上游的 `tblite://thread/帖子编号`、`tblite://forum/吧名`、`tblite://notifications/0`、`tblite://favorite`、`tblite://history` 和 `tblite://search`。可以在应用搜索框粘贴贴吧网页链接。

## 构建与测试

需要 macOS 和带 iOS 27 或更新 SDK 的 Xcode。应用本身无需第三方 Swift 包。在项目根目录运行以下命令。

```bash
python3 Tools/emotes.py
python3 Tools/audit.py
bash Tools/test.sh
bash Tools/device.sh
python3 Tools/verify_ipa.py
```

产物为 build/Tieba-unsigned.ipa 和 build/SHA256SUMS。也可在 [Actions](https://github.com/Pedrol1908/Tieba/actions/workflows/ios.yml) 手动运行构建，按需开启模拟器验证。网络探测只读，服务不可用时会在日志中标出。离线回归独立执行。

要重建本次发布的离线验收页面，请将同版原始 IPA 放在 build 目录，并在包含对应 CHECKLIST.md 的提交中运行 `python3 Tools/checklist.py build/Tieba-unsigned.ipa build/CHECKLIST.html`。脚本核对构建号、版本、字节数、SHA-256 与检查项编号。

表情索引由 Tools/emotes.py 从 Android 默认映射与本地 WebP 资源生成。协议表直接从 app/src/main/protos 与 OfficialProtobufTiebaApi.kt 生成。只有修改上游协议时才需要安装 Python 的 grpcio-tools，并重新运行 `python3 Tools/schema.py`。生成后执行 `git diff -- iOS/Schema.json` 核对变化。

### 在自己的 Mac 上打包开发签名版

先在 Xcode 里选好开发团队、唯一的 Bundle Identifier 和已注册的测试设备，确认已在本机配置 Apple Development 证书与有效的开发描述文件。使用下列命令时，将前两个参数替换为自己的 Team ID 和 Bundle Identifier，第三个参数是构建号。

```bash
bash Tools/signed_device.sh TEAMID1234 com.example.Tieba 34
```

脚本使用本机 Xcode 编译源代码，校验签名、团队、应用标识、平台、设备列表和有效期，将带开发签名的 IPA 与校验值放进独立的 build/development.* 目录。目标设备必须包含在开发描述文件中。此命令不会上传证书、注册设备或发布 IPA。开发签名包嵌有描述文件，请保留在本地。

这条本地打包路径已检查脚本语法和模拟描述文件。尚未使用真实开发证书完成签名或安装。GitHub 上的发布包由独立的未签名流程生成。真机测试项目见[核对表](PORTING.md#真机验收清单)。

## 许可与声明

本项目与百度公司无关，仅供学习交流，禁止商业用途。遵循 [GNU GPL v3](LICENSE)。感谢 Aur5411、HuanCheng65、FluxTie 及上游贡献者。贴吧内容权利归相关权利人所有。
