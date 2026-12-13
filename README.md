# 贴吧 Lite · iOS

SwiftUI 第三方贴吧客户端，面向 iPhone 与 iPad。移植自 [Aur5411/TiebaApp](https://github.com/Aur5411/TiebaApp) 的 1.9.1 版本。本仓库保留 Android 主分支完整提交历史和源码，另有 [GitHub Fork](https://github.com/Pedrol1908/TiebaApp)。

**[下载 iOS 预览版 22（未签名 IPA）](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-22/Tieba-unsigned.ipa)** · [发布页及校验值](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-22) · [功能核对与已知差异](PORTING.md) · [Android 原始文档](README.android.md)

要求 iOS / iPadOS 27.0 或更高版本。IPA 没有内置签名，安装时需使用自己的有效 Apple 开发签名与描述文件。可直接用 Xcode 打开 Tieba.xcodeproj，选择自己的开发团队和可用的 Bundle Identifier，在已配对的设备上运行。

## 使用

- 游客可浏览推荐、热帖、热榜和吧内帖子，查询 UID，查看公开资料。搜索框支持贴吧链接，帖子菜单提供排序和跳转。
- 使用百度网页登录后可切换账号，也可以在账号管理中刷新登录状态。登录凭据放在本机钥匙串。安全模式默认开启，应用会拦截社区写入。
- 设置里可调整阅读、导航、正则屏蔽和记录偏好。可以从自选照片提取主题色，或在大图浏览时收藏表情。第三方回帖镜像需要主动开启，启用后仅在官方回帖为空时发送公开的用户 ID 与页码。
- 发布、互动和签到依赖服务端核验，尚未完成真实账号和真机验收。部分 Android 平台功能缺少等价实现，请先查看[核对表](PORTING.md)。

## 第 22 版

- 支持进吧多列与筛选、沉浸阅读、屏蔽折叠或完全隐藏、夜间压暗正文图、抬高底部操作栏。
- 增加系统文件选图、三种水印、原文件选项、文字草稿自动保存、回复定位、慢速签到和可选更新检查。未处理的图片可能包含拍摄位置，默认关闭原文件上传。
- 保留第 21 版的重复图片定位及页签返回修复。通过 Swift 离线回归、20 项游客联网检查、12 个模拟器页面启动检查和 3 条 XCUITest 点按测试。[查看构建记录](https://github.com/Pedrol1908/Tieba/actions/runs/49073474328)。
- 可选回帖镜像的部分普通回复会误开楼中楼，详见[已知差异](PORTING.md)。

## 快捷入口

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

表情索引由 Tools/emotes.py 从 Android 默认映射与本地 WebP 资源生成。协议表直接从 app/src/main/protos 与 OfficialProtobufTiebaApi.kt 生成。只有修改上游协议时才需要安装 Python 的 grpcio-tools，并重新运行 `python3 Tools/schema.py`。生成后执行 `git diff -- iOS/Schema.json` 核对变化。

## 许可与声明

本项目与百度公司无关，仅供学习交流，禁止商业用途。遵循 [GNU GPL v3](LICENSE)。感谢 Aur5411、HuanCheng65、FluxTie 及上游贡献者。贴吧内容权利归相关权利人所有。
