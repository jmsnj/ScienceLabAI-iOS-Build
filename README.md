# ScienceLab AI · 智能科学实验室

面向个人非商业学习的 iPhone / iPad Xcode 工程。最低系统为 **iOS 16.0 / iPadOS 16.0**。应用使用 SwiftUI、WebKit、SQLite FTS5、Swift Charts、Security 和 CryptoKit，无第三方 Swift 依赖。工程和应用目标的 Debug、Release 均指定 16.0。

## GitHub Actions 构建

[查看构建与下载产物](https://github.com/jmsnj/ScienceLabAI-iOS-Build/actions/workflows/ios.yml)

推送到 main 时自动在 macOS 15 Intel 上构建。仓库维护者可选择 Run workflow 手动指定 macOS 26、macOS 15 或 macOS 15 Intel。每个运行器单独排队。工作流在 macOS 上执行核心测试、检查配置，并用 Xcode 构建模拟器 Debug 和真机 Release。工作流会核对两个成品的最低系统版本与内置资源。

登录 GitHub，打开成功的运行记录，下载 Artifacts 下的 ScienceLabAI-iOS16 压缩包。产物保留 30 天，包含以下文件。

- `ScienceLabAI-unsigned.ipa` 需要自行签名后才能在真机安装。
- `ScienceLabAI-simulator.zip` 解压后，在启动的模拟器上运行 `xcrun simctl install booted ScienceLabAI.app`。
- `SHA256SUMS` 可用 `shasum -a 256 -c SHA256SUMS` 核验。

## 在 Mac 上运行

1. 用 Xcode 16 或更新版本打开 `ScienceLabAI.xcodeproj`，选中 ScienceLabAI scheme。使用 iPhone 或 iPad 模拟器运行可先体验内置实验。
2. 真机运行时，在 Signing & Capabilities 选择自己的 Team，把示例 Bundle Identifier `org.example.ScienceLabAI` 改成唯一值。设备需允许开发者模式。签名由本地 Xcode 管理。
3. 先打开「欧姆定律」，改变电压，在右上角的实验记录中点「记录当前可读状态」。成功时同时记录电压、电阻与理论电流。在记录页可分组看曲线、使用离线计算器、查看来源和导出报告。
4. 点实验库齿轮配置 AI。填写服务商提供的 Base URL（如 `https://api.openai.com/v1`）、模型 ID 与自己的密钥。也可使用支持该协议的其他供应商或本地服务。地址末尾不用加 `chat/completions`。获取列表需要服务支持 `GET /models`，失败时可手填模型。按「保存」后生效。
5. 打开实验，在 iPhone 点「AI 助手」，iPad 常规宽度下直接使用侧栏。系统不会因打开面板重新载入实验。输入问题后先点「预览」，核对附件和发送目标，再点「发送」。如服务不支持视觉、工具或流式回复，关闭对应功能即可。实验可独立于 AI 使用。

## 实验资源

| 来源 | 数量 | 方式与限制 |
| --- | ---: | --- |
| PhET 中文 HTML5 | 3 | 内置酸碱溶液、欧姆定律、光的折射 |
| PhET 中文 HTML5 | 13 | 按需下载，支持校验、移除、回退到清单中的上一版及重新安装 |
| ChemCollective | 1 | 在线打开原版虚拟化学实验室，按画面理解 |
| CircuitJS1 | 1 | 在线运行，读取公开电路导出接口，长电路可能回退到视觉理解 |
| Ray Optics | 1 | 在线运行。当前站点未暴露可验证的场景 JSON，优先使用画面 |
| myPhysicsLab | 1 | 在线受迫单摆，通过公开模型方法读取运动状态，可记录摆角、角速度与总能量 |

在卡片的「…」中查看来源、许可和模型局限。手动导入只接受与对应清单当前版本 SHA-256 一致的官方 HTML 文件。检查更新只提示版本差异，未经审核的新版不会自动执行。若要扩展目录，开发者应在 LabContent/Manifests 增加清单，独立核验版本、许可、哈希、初始状态和模型，再重新构建。在线平台可能修改界面、记录访问或调整接口，内容与语言由各站点决定。

PhET 普通版按当前可见的无障碍控件读取部分状态，不含付费 PhET-iO。开始页、隐藏面板和 Canvas 图形可能没有可读数值。AI 对截图的理解依赖视觉模型，不能作为精密测量。画面与控件是按请求先后采集，快速运动时请先暂停。不同实验的历史和数据按实验 ID 隔离，同一实验再次打开保留本地记录，网页本身的运行状态不跨重启保存。

## 科学资料与隐私

- 本地知识库含 13 条按实验主题整理的 OpenStax 原理摘要，使用 SQLite FTS5 检索，附原始章节链接。参考范围有限，回答仍需复核。
- 提供欧姆定律、强酸近似、小角度单摆、摄氏度换算与物质的量浓度五种确定性计算。启用工具后可接受一轮白名单计算请求。工具不能改变实验，也不向网页提供系统访问权限。
- 仅支持 OpenAI Chat Completions 兼容协议。未提供 Anthropic / Gemini 原生协议、高级自定义请求头、Token 账单、自由化学求解引擎或任意第三方插件执行。
- API Key 在本机钥匙串中按配置和地址保存。网页收不到密钥。无密钥局域网服务可用 `http://主机名.local:端口/v1`，该方式不加密，限信任的局域网，推荐 HTTPS。localhost 指设备本身。模型测试会请求指定服务，启用视觉时使用应用生成的测试图标。
- 截图、参数和历史默认均关闭。预览始终包含问题、实验基本资料与检索摘要。参数选项包括笔记和最近 30 个测量点，历史选项包括近期 8 个操作及 6 条对话片段。只保存本地记录，截图不写入相册。AI 服务商可能留存请求。JSON 含本实验完整记录与对话，分享前请检查。
- CSV 为测量表，JSON 为实验档案，PDF 为依据记录生成的分页报告，TXT 为对话。实验中未加入广告、注册或应用级第三方跟踪 SDK。

## 验证

在 Mac 的工程目录执行 `bash Scripts/verify-mac.sh`。脚本运行清单检查、核心测试、Xcode 有效配置检查、模拟器 Debug 和免签真机 Release 构建，并检查两个应用包的 MinimumOSVersion。另可执行 `python3 Scripts/validate.py --remote` 核验官方文件。安装 Playwright 和 Chromium 后，`node Tests/bridge.cjs` 测试三项内置实验，附带目录参数可测试全部 16 项（目录中每份 HTML 需按清单 ID 命名）。

本次 Linux 环境已完成 Swift 源码解析、可移植核心编译运行、工程文件解析、32 个官方文件的哈希核对和 16 个固定版本的离线 Chromium 加载检查。实测欧姆定律电压由 4.5 V 变到 5 V，桥接读数跟随变化。四个在线入口通过浏览器加载检查，测试时使用经 HTTPS 校验的同站资源回放。AI 请求逻辑使用本地模拟服务验证，Linux 的流测试使用数据转行适配，不覆盖 Apple 平台原生传输。

未在 Xcode、Apple 模拟器或 iOS 16 真机编译运行，未使用真实付费模型。真机验收时请核对横竖屏和触控、面板开合后参数、离线启动、Keychain、异常断网、视觉误读、API 限额及长报告分页。浏览器加载测试不能证明仿真模型在全部条件下的准确性。

第三方许可和来源详见 [NOTICE.md](NOTICE.md)。
