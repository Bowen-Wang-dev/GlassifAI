# GlassifAI Phase 1 — macOS 交接

交接日期：2026-12-28（UTC）。本阶段在 Ubuntu 24.04.5 LTS / aarch64 开发。

**交付状态：Linux 源码开发与可执行检查完成；Apple SDK 构建、SwiftUI 实际渲染、Simulator、iPhone 部署和眼镜真机验收尚未执行。不得把 Swift 语法解析或下述 XCTest 通过当作 iOS 构建成功。**

## 1. 范围与设计方向

目标用户在佩戴 Meta 眼镜或拿着 iPhone 时，快速开始 ChatGPT 语音对话，并清楚知道当前设备、麦克风、音频和视频是否可用。

- 主任务：打开应用 → 完成原有 ChatGPT 登录 → 点击底部 Start conversation → 看到 Connecting / Listening / Thinking / Speaking 等真实会话状态。
- 完成信号：语音状态、完整可滚动字幕，以及可触达的 End conversation。静音和打断响应使用原有方法。
- 次要任务：设置、账户管理、选择原有视频来源、注册眼镜、展开视频预览。
- 主界面从全屏摄像头改为语音助手；视频使用 88×66 的实时缩略预览入口和可展开 Sheet，保留原有视频来源与数据链路。
- 使用 NavigationStack、系统 Toolbar、ScrollView、Form、List、Section、Picker、NavigationLink、Button、LabeledContent、Sheet 和 confirmationDialog。没有装饰性渐变、发光、嵌套玻璃卡片或自制模糊。
- 使用系统 SF Symbols、语义化前景色与背景色，移除强制深色模式。
- 主要操作位于 safeAreaInset 底部区域；长文本可滚动，不截断字幕；大号辅助字体将状态行改为纵向布局。VoiceOver 为状态和操作提供名称，装饰图形隐藏。动作触控内容至少 44 pt；系统导航按钮沿用原生布局。
- Reduce Motion 禁用界面状态的显式过渡动画；Reduce Transparency 采用原生 bordered 回退；连接成功、失败和复制验证码使用系统 sensoryFeedback。
- 未增加独立摄像头开关、唤醒词、语音调用名或未实现按钮。

### 状态与恢复路径

| 状态 | 界面与恢复 |
| --- | --- |
| ChatGPT 恢复中 / 登录中 | 明确的 ProgressView 文案 |
| 等待设备码验证 | 可选择的一次性验证码、复制反馈、打开原有 OpenAI 验证 URL |
| 登录失败 | 保留原错误文本，Try again 仍调用原 startLogin 流程 |
| 账户已连接 | 真实身份、计划和模型数量；断开前有系统确认 |
| 眼镜注册中 | 显示等待 Meta AI；禁用重复注册，保留 Use iPhone camera 退出路径 |
| 眼镜未连接 / 可用 / 视频流已连接 | 分别来自 hasActiveDevice、streamingStatus，而非根据选择的来源猜测已连接 |
| DAT SDK 不可用 | 明确说明此设备不支持，提供设置中的 iPhone 来源恢复路径 |
| 眼镜相机 / 本地网络权限不足 | 保留原 glassesIssue 文案；本地网络拒绝可跳转应用系统设置；眼镜权限提示到 Meta AI 审批 |
| iPhone 相机拒绝 / 启动失败 | 显示现有 camera.errorMessage，权限拒绝时提供系统设置入口 |
| 麦克风拒绝 / 未授权 | 显示真实 AVAudioApplication 权限；拒绝时有系统设置入口；UI 不自行申请权限 |
| 语音失败 | 不截断错误信息；Try conversation again 调用原 voice.start |
| 音频路由 | 分别读取当前输入、输出 portName；空路由明确显示 No active input/output；不假设蓝牙成功 |
| 视频等待 / 暂停 / 错误 | 不将旧图帧当作直播；保留原占位说明及设置恢复路径 |

### 必须保留的行为边界

未修改 OAuth、Keychain、device-code 轮询、WebRTC、蓝牙/HFP 路由、眼镜手势、Meta DAT、相机默认启动、相机/视频生命周期、应用名称、Bundle ID、签名、权限声明和注册配置。

StreamSessionView.swift 只新增传给 UI 的只读参数。检查脚本移除这一参数块后，要求该文件与基线逐字节一致。因此 task、onChange、onDisappear、activateCaptureSource、重试节奏、默认开启和切换来源时结束语音的行为均保留。

新 VideoFrameView / VideoPreviewView 没有 start、stop、task、onAppear 或 onDisappear 采集操作。真正的“打开/关闭 Sheet 不影响采集”的运行时结果仍须在 macOS/真机核实。原有后台帧处理和照片相关实现保留，未增加新 UI 功能。

## 2. Design Skill 与来源

- 名称：swiftui-native-design-27（显示名称 SwiftUI Native Design 27）。
- 仓库：https://github.com/RichardZhengQuan/swiftui-native-design-skill
- 固定 Git Commit：3b44c1105b74cb391dcf196a0806e446b6bc2b87。
- 仓库路径：.agents/skills/swiftui-native-design-27。
- Linux 实际安装路径：/root/.codex/skills/swiftui-native-design-27。
- 版本：SKILL.md 没有语义化版本字段；以完整 Git Commit 标识所用版本，27 表示设计目标代际。
- SKILL.md SHA-256：57f5fe473912b69b8590d9b16fe7825062a3fd5826d3cfd04db509ee3706d4da。
- 使用 Codex 自带 skill-installer 的 install-skill-from-github.py，指定 --ref 固定提交安装。安装前检查确认该 Skill 不存在；本轮直接读取完整文件，不依赖重新发现 Skill。
- 已完整读取 SKILL.md、agents/openai.yaml 和以下全部 references：native-component-map.md、swiftui-27-design.md、ux-contract.md、verification.md。
- Skill 中提到的 /Users/richardq/Documents/Components 在当前 Linux 环境不存在；没有虚构该目录的组件证据，也没有复制第三方 UI kit 资产。
- UX contract 在本节与第 1 节中落实；验证合同中要求的 Apple 构建/运行/截图因本阶段环境限制，明确转交本文件第 8–10 节验收。

固定版本重新安装命令（在有 Codex 官方安装脚本的机器上）：

    python3 ~/.codex/skills/.system/skill-installer/scripts/install-skill-from-github.py \
      --repo RichardZhengQuan/swiftui-native-design-skill \
      --path .agents/skills/swiftui-native-design-27 \
      --ref 3b44c1105b74cb391dcf196a0806e446b6bc2b87

## 3. 修改文件与组件职责

| 文件 | 变化 / 职责 |
| --- | --- |
| ios/GlassifAI/GlassifAIApp.swift | 移除强制深色；原生登录入口；复用账户状态展示；保留应用入口、恢复和 DAT 初始化 |
| ios/GlassifAI/Runtime/GlassifAIExperienceView.swift | 语音优先主界面、真实状态绑定、底部动作、设置与预览 Sheet；仅只读音频路由/权限 |
| ios/GlassifAI/Runtime/GlassifAITheme.swift | NativeActionStyle、NativeActionGroup、SessionStatusRow、OpenSystemSettingsButton；原生按钮与兼容回退 |
| ios/GlassifAI/Runtime/ConversationPresentation.swift（新增） | 不依赖 Apple 平台专用框架的纯展示模型：会话/麦克风文案、操作状态、独立音频输入输出 |
| ios/GlassifAI/Runtime/ConversationComponents.swift（新增） | ConversationSummary、ConversationCaption、ConversationActions；状态、完整字幕与操作；隔离的组件预览 |
| ios/GlassifAI/Runtime/ChatGPTAccountView.swift（新增） | ChatGPTAccountContent、ChatGPTAccountView、迁移后的 ChatGPTConsentView；共享登录展示、账户 Form、断开确认 |
| ios/GlassifAI/Runtime/VideoPreviewView.swift（新增） | 被动 VideoFrameView 与可关闭 VideoPreviewView；复用当前 AVCaptureSession/UIImage |
| ios/GlassifAI/Settings/SettingsView.swift | 原生 Form：原有来源选择、账户详情、系统权限入口和现有能力说明 |
| ios/GlassifAI/Views/HomeScreenView.swift | 原生眼镜注册 List；GlassesSetupContent 分离展示和现有注册动作 |
| ios/GlassifAI/Views/StreamSessionView.swift | 仅增加 SDK 可用性、连接、视频直播判定、本地网络权限显示参数 |
| ios/GlassifAITests/ConversationPresentationTests.swift（新增） | 13 项纯展示 XCTest，同时加入 Xcode 测试目标和 Linux runner |
| scripts/validation/PresentationTestRunner.swift（新增） | Linux XCTest 入口；不属于 iOS App target |
| scripts/validation/check-project.py（新增） | 无外部依赖的 OpenStep 项目解析、源文件归属、范围及敏感文件检查 |
| scripts/check-ui.sh（新增） | 可重跑的语法解析、XCTest、项目、范围、diff 和 swift-format 检查 |
| MACOS_HANDOFF.md（新增） | 本交接文档 |

Runtime 和 GlassifAITests 已使用项目原有 PBXFileSystemSynchronizedRootGroup。新增 Swift 文件自动归入原有 App / Test target，不需要修改 project.pbxproj。项目解析器实际确认 21 个 App Swift 文件和 2 个测试 Swift 文件的完整归属。

原生实现例子（对应真实符号）：

    // ConversationActions — 主操作，适配当前会话状态
    Button(action: onCall) {
      Label(presentation.primaryAction,
            systemImage: presentation.isActive ? "phone.down.fill" : "waveform")
    }
      .nativeActionStyle(prominent: true)

    // NativeActionStyle / NativeActionGroup — iOS 26 起的原生玻璃
    if #available(iOS 26.0, *), !reduceTransparency {
      content.buttonStyle(.glassProminent)
      // 相邻会话动作由 GlassEffectContainer(spacing: 12) 协调
    }

以上为实际实现的节选；Apple SDK 编译仍由 macOS 阶段验证。

## 4. SwiftUI / Liquid Glass API 与兼容性

最低部署版本仍是 **iOS 17.2**，项目 Swift 语言模式仍为 **5.0**。没有依赖升级或项目配置更改。

| API | Apple 官方引入版本 / 本次使用 |
| --- | --- |
| .buttonStyle(.glass), .glassProminent | iOS 26.0；if #available(iOS 26.0, *)；较旧系统和 Reduce Transparency 回退 .bordered/.borderedProminent |
| GlassEffectContainer(spacing:content:) | iOS 26.0；同样 availability/辅助功能检查，仅协调操作控件 |
| NavigationStack | iOS 16；原生主屏、登录、设置、注册和预览导航 |
| safeAreaInset(edge:alignment:spacing:content:) | iOS 15；底部安全操作区域 |
| ViewThatFits | iOS 16；操作横排容不下时改为纵排 |
| LabeledContent | iOS 16；状态与账户信息 |
| sensoryFeedback、onChange 双参数、#Preview | iOS 17 系列能力；最低部署 17.2 已覆盖，宏仍需 Apple SDK 编译验证 |
| AVAudioApplication.shared.recordPermission | iOS 17.0；只读麦克风权限，不改变请求时机 |
| AVAudioSession.currentRoute / routeChangeNotification | iOS 6.0；只读当前输入输出及变化通知，不设置 category/mode/preferredInput |
| AVCaptureDevice.authorizationStatus(for:) | 只读视频权限；相机错误、运行状态、前台恢复时更新展示 |

iOS 27 设计目标通过原生组件在对应 SDK/系统下的表现实现。本阶段没有发明或依赖未经核实的 iOS 27 专属 API；玻璃 API 按 Apple 实际公布的 iOS 26 可用性使用，而非机械照抄 Skill 中通用的 27 版本示例。请用 Xcode 27 / iOS 27 SDK 完成目标设计审核；源码中这些玻璃符号至少需要包含它们的 Xcode 26+ SDK，单靠 availability 不能让旧 SDK 识别新符号。

2026-12-28 已读取 Apple 官方 DocC JSON 中的声明和 platforms.introducedAt，确认玻璃类型、容器 initializer、AVAudioApplication.shared/recordPermission、currentRoute、routeChangeNotification、ViewThatFits 和 sensoryFeedback。声明核对不是 Apple SDK 类型检查。

官方参考：

- https://developer.apple.com/design/human-interface-guidelines
- https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass
- https://developer.apple.com/documentation/swiftui/glassprominentbuttonstyle
- https://developer.apple.com/documentation/swiftui/glassbuttonstyle
- https://developer.apple.com/documentation/swiftui/glasseffectcontainer
- https://developer.apple.com/documentation/swiftui/glasseffectcontainer/init(spacing:content:)
- https://developer.apple.com/documentation/avfaudio/avaudioapplication/recordpermission-swift.property
- https://developer.apple.com/documentation/avfaudio/avaudioapplication/shared
- https://developer.apple.com/documentation/avfaudio/avaudiosession/currentroute
- https://developer.apple.com/documentation/avfaudio/avaudiosession/routechangenotification
- https://developer.apple.com/documentation/swiftui/viewthatfits
- https://developer.apple.com/documentation/swiftui/view/sensoryfeedback(_:trigger:)

## 5. Linux 环境与安装工具

原有工具：Git 2.43.0、GitHub CLI 2.45.0、Python 3.12.3、curl；工作目录最初为空且不是 Git 仓库。

已安装：

- 官方 Swift 6.2.3 RELEASE，target aarch64-unknown-linux-gnu。
- 路径：/opt/glassifai-tools/swift-6.2.3-RELEASE-ubuntu24.04-aarch64/usr/bin。
- 随 Toolchain 提供的 swift-format 6.2.3、编译器与 XCTest；没有额外安装 SwiftLint，也没有升级核心依赖。
- 来源：https://download.swift.org/swift-6.2.3-release/ubuntu2404-aarch64/swift-6.2.3-RELEASE/swift-6.2.3-RELEASE-ubuntu24.04-aarch64.tar.gz
- 下载归档 SHA-256：48dc99bcabc54feadd2942f4830be854ca2396e2db4ca4ec6b6c926a25c87d55。此为本地下载后计算的摘要，未宣称另行完成发布者签名验证。
- 指定设计 Skill 安装于第 2 节路径。

工具与缓存均位于仓库外。没有新增系统 apt 包，不需要在 macOS 复制 Linux 二进制。

## 6. Linux 实际检查与测试

运行命令：

    PATH=/opt/glassifai-tools/swift-6.2.3-RELEASE-ubuntu24.04-aarch64/usr/bin:$PATH \
      bash scripts/check-ui.sh

结果：

- Swift 6.2.3、Swift 5 语言模式，对全部 21 个 App 和 2 个 Test Swift 源文件执行 -frontend -parse，通过。只做语法解析，不解析 Apple 模块、不展开验证 SwiftUI Preview 宏。
- 纯模型、原有 CaptureSource 与同一份 ConversationPresentationTests.swift 真正编译为 Linux XCTest 可执行文件：**13 项测试、0 失败**。覆盖准备、连接、监听、思考、讲话、静音、错误保留与重试文案、拒绝/未授权优先级、空路由、独立输入输出、多端口、来源持久化兼容性。
- 官方 swift-format lint --strict：11 个新增或重写 Swift 文件通过。StreamSessionView 保留原始生命周期格式，不进行整文件格式化。
- 使用独立 OpenStep parser 解析 project.pbxproj；源引用/同步目录归属、Info.plist、entitlements、scheme XML、Package.resolved 检查通过。
- DAT 固定 1.2.0，revision e632f79513909cfd4e250f050fbccf0bf6392ea1；WebRTC 固定 144.7559.11，revision 46f2af86f06b9a8a9158d37cadda5cb5a214e4c4；锁文件与项目未修改。
- UI 文件允许清单检查通过；StreamSessionView 除新增显示参数外与基线逐字节相同。OAuth、核心通信、采集、配置、native/、vendor/ 均没有 diff。
- bash -n scripts/check-ui.sh 与 git diff --check 通过。
- 新增/修改文件经过私钥、GitHub credential、Bearer credential、JWT、OpenAI credential 模式扫描和生成物/缓存检查；未发现命中。扫描是启发式，提交前也人工审查 diff；没有把认证命令输出、OAuth 数据、账户凭证或设备标识写入仓库。

检查脚本会与第 11 节基线比较，严格限制 Phase 1 范围。后续阶段有意修改核心文件时，应审查并相应调整检查基线/清单，不应为让检查通过而绕开限制。

## 7. 仓库缺失项、已知限制与风险

1. **生成的 ios/Frameworks/GlassifAICodex.xcframework 不存在**，这是仓库现有忽略规则与构建流程的设计。native Rust 源码、C header/modulemap 和构建脚本存在；macOS 需要保留其原有可用生成物，或用原脚本重新生成。Linux 没有伪造 framework。
2. **Fork 不代表用户此前 Mac 的所有本地修改。** 检出基线不包含 DEVELOPMENT_TEAM；Info.plist 中 MetaAppID、ClientToken、TeamID 依赖 META_APP_ID / CLIENT_TOKEN / DEVELOPMENT_TEAM 占位设置。Linux 无法知道之前成功部署使用的本地值、证书、设备注册或未提交源码。请首先对照原 Mac 副本检查，保留原有有效配置，勿编造值或替换现有工作副本。
3. 原 README/CONTRIBUTING 写 Xcode 27，docs/BUILDING.md 写 Xcode 26.4+，两者已有不同描述。本阶段未改这些原文件；本交接建议用 Xcode 27 SDK 审核目标设计。
4. 没有 Apple SDK，**SwiftUI 泛型/actor 隔离、Preview 宏、完整 availability 类型检查、链接、DAT 包和 Rust 桥的集成编译都尚未验证**。官方文档可用性核对不能消除此风险。
5. 所有 SwiftUI 预览、颜色/对比度、玻璃形状、字幕增长时的滚动、Dynamic Type 极值、VoiceOver 焦点、系统 Sheet 适配均待实际渲染。
6. 单个 AVCaptureSession 同时显示主屏缩略图和 Sheet 预览的行为、Sheet 内实时 UIImage 刷新和帧率、后台/锁屏与返回前台必须在 iPhone 验证；没有为了 UI 改动采集实现。
7. 当前权限展示在出现、场景回前台、语音状态、相机错误/运行状态以及路由通知时刷新。真实系统权限弹窗后的时序、蓝牙热插拔、iOS 17.2 的回退与 iOS 27 的玻璃样式均待验证。
8. 原有 DAT 集成与眼镜手势测试依赖 MWDATCamera / MWDATMockDevice，未在 Linux 运行；没有制作假 SDK 来声称通过。
9. 没有已知 Linux 语法/测试/格式失败；不代表没有潜在 Apple 编译或运行问题。ChatGPT 私有传输的既有兼容性风险未在本阶段改动。

## 8. macOS 获取、构建与签名

先检查当前 Mac 工作副本 git status 和 git remote -v，保护未提交修改；若包含此前成功部署的配置或源码，先安全保存并比较，不能盲目覆盖。

新目录克隆：

    git clone --branch feature/native-ui-redesign --single-branch \
      https://github.com/Bowen-Wang-dev/GlassifAI.git GlassifAI-phase1
    cd GlassifAI-phase1
    git status --short --branch
    git log -1 --format='%H %s'

已有干净 Fork 副本（先确认 origin 为 Bowen-Wang-dev/GlassifAI）：

    git fetch origin feature/native-ui-redesign
    git switch --track origin/feature/native-ui-redesign

如果本地已经存在同名分支，改用 git switch feature/native-ui-redesign 后检查与远程的差异；仅在预期情况下 git pull --ff-only，避免覆盖本地工作。

确认 Xcode / SDK：

    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    xcodebuild -version
    xcodebuild -showsdks

若实际使用 Xcode-beta.app，请把 DEVELOPER_DIR 指向真实安装路径。确认安装了目标 Simulator runtime，保持现有 iOS 17.2 部署版本。

仅在 framework 缺失或需要复现时，用原有脚本生成桥；需要 Mac 上已有 Rust/rustup，脚本会获取原有 iOS target 和依赖：

    ./scripts/build-native.sh

检查实际生成的 ios/Frameworks/GlassifAICodex.xcframework 后构建：

    xcodebuild -project ios/GlassifAI.xcodeproj -scheme GlassifAI \
      -destination 'generic/platform=iOS Simulator' -configuration Debug \
      -derivedDataPath /tmp/GlassifAI-Phase1-DerivedData \
      CODE_SIGNING_ALLOWED=NO build

选择真实 Simulator UUID 后运行纯展示测试与原有手势解释器测试：

    xcrun simctl list devices available
    xcodebuild -project ios/GlassifAI.xcodeproj -scheme GlassifAI \
      -destination 'platform=iOS Simulator,id=<simulator-udid>' \
      -only-testing:GlassifAITests/ConversationPresentationTests \
      -only-testing:GlassifAITests/GlassesGestureInterpreterTests test

然后按原项目说明运行 DAT mock 集成测试（需要 DAT mock 资源和支持的 Simulator）；不要用 Linux 测试结果替代它们。

物理设备：打开 ios/GlassifAI.xcodeproj，核对原本成功部署的签名团队、Meta 设置和账户。**本阶段禁止更改应用名、Bundle ID、签名/Meta DAT 注册配置。** Bundle ID 仍为 com.marcoiannello.GlassifAI，URL callback 仍是 glassifai://。不要照抄原 README 中“换 Bundle ID”的一般建议而擅自改当前用户注册。保持原设备权限和有效注册；证书/Token 只在本机安全配置，不能提交。

有原有有效签名环境时：

    xcodebuild -project ios/GlassifAI.xcodeproj -scheme GlassifAI \
      -destination 'generic/platform=iOS' -configuration Debug \
      -allowProvisioningUpdates build

若无签名/注册值，向用户核对原 Mac 配置；不要自行选择新团队、生成注册值或更改身份。部署到用户指定 iPhone；设备 ID、DerivedData 实际路径和任何登录数据不应进入提交、截图或日志附件。

## 9. Preview、Simulator 与辅助功能验收（尚未执行）

预览定义仅提供测试状态，不宣称已经渲染：

- ConversationComponents.swift：Ready light 320×568、Speaking dark 393×852、Muted accessibility3、Connecting、Error wide 744×600、Permission denied。预览不实例化摄像头、WebRTC 或鉴权会话。
- ChatGPTAccountView.swift：signed out、error dark、loading、consent accessibility3、verification compact、connected；验证码 DEMO-CODE 和账户 Preview account 仅在 DEBUG 预览中，回调为空，不执行真实 OAuth。
- HomeScreenView.swift：compact 注册前、dark 大字注册中；回调为空。
- VideoPreviewView.swift：无眼镜、相机权限不足；session/image 为 nil，不启动硬件。
- SettingsView.swift：light、dark accessibility2。读取原有共享状态但预览本身不自动登录、不恢复或退出账户。

核验清单：

- [ ] 用 Xcode 27 构建并启动 App 与全部相关 Canvas，保存不含个人信息的真实截图。
- [ ] 最窄 iPhone、常见大屏 iPhone、iPad regular / Split View / compact height，检查所有滚动内容与底部安全区域。320×568 组件预览是压力尺寸，不代表支持该物理设备型号。
- [ ] light / dark / Increase Contrast / Reduce Transparency。iOS 17.2（可获取的兼容 runtime 或实机）检查 bordered 回退；iOS 26 / 27 检查系统玻璃。
- [ ] Dynamic Type 从默认到 accessibility5，长邮件、长模型名、长错误、长实时字幕没有裁剪、重叠或不可触达动作。
- [ ] VoiceOver 顺序、状态合读、验证码逐字符、动作名称、Sheet 打开/关闭后的焦点恢复；视频不产生逐帧语音打扰。
- [ ] Reduce Motion 下没有显式状态过渡；系统 ProgressView 和触觉反馈符合系统辅助功能设置。
- [ ] 连接中重复操作被禁用且仍有说明；连接失败、权限拒绝、无设备、视频暂停、网络断开均可理解并有现有恢复路径。
- [ ] iPad 键盘/指针、系统导航返回、Done/Cancel、确认断开对话框可正常使用。

## 10. iPhone + Meta Adventurer 回归（尚未执行）

- [ ] 使用原有效安装身份升级，不破坏原签名、Meta 注册或 Keychain 会话。
- [ ] 冷启动恢复现有 ChatGPT 登录；首次登录 consent → 原 device-code → 浏览器验证 → 返回 → 成功；复制/重开验证页可用。
- [ ] 验证码过期、取消浏览器、网络不可用、恢复失败时显示原错误并可重试；账户断开确认后原 logout 清理仍然发生。
- [ ] iPhone 来源：相机仍按原有默认行为启动；开始/结束语音不新增摄像头启停；缩略预览和 Sheet 都实时更新；关闭预览不停止视频。
- [ ] 新注册眼镜、已注册眼镜、拒绝注册、设备远离/折叠、回到前台、系统/Meta 权限拒绝与重新授权；回调仍由原 RegistrationView 处理。
- [ ] 原 glasses 自动连接、重试、视频流、帧数据与视觉问题回答可用；暂停/失联时不错误显示直播。
- [ ] 切换 iPhone / Glasses 保留原停止语音和切换采集语义；没有新独立相机开关。
- [ ] ChatGPT 语音连接、长回答、打断、静音/取消静音、结束、错误重试；讲话期间也可直接访问静音。
- [ ] iPhone/眼镜 HFP 麦克风与扬声器按原规则路由；UI 分别显示真实输入和输出；断开/重连蓝牙后正确更新，没有 UI 触发路由变更。
- [ ] 眼镜触控：streaming ↔ paused 切换静音；长按、摘下、折叠触发 stopped 后结束；没有增加冷启动唤醒。
- [ ] 相机、麦克风、蓝牙、本地网络授权首次弹窗与拒绝后回设置再返回；不因展示层改变权限请求时机。
- [ ] 锁屏、后台、来电/音频中断、返回应用、打开/关闭设置和预览：采集与通话生命周期保持原有行为。
- [ ] 温度、帧率与耗电：尤其同时存在缩略图和扩展 AVCaptureVideoPreviewLayer 时检查。

Phase 2 的独立摄像头控制、Phase 3 的 DAT Voice Invocation 核实和唤醒功能均未实施。

## 11. Git 与提交信息

- Fork / 唯一推送目标：https://github.com/Bowen-Wang-dev/GlassifAI
- 分支：feature/native-ui-redesign。
- 检出基线：589612c136d6c623ea6e446904a2c4aaa24e5e10（Migrate GlassifAI to Meta Wearables DAT 1.2.0）。
- 本次交付提交标题：feat(ui): redesign GlassifAI around native voice conversations。
- 本文档与代码/测试在同一个交付提交中。为避免在文件里记录无法自洽的“自身提交 Hash”，请用下面命令取得包含本文档的精确提交；最终交付报告同时给出完整 Hash：

      git log -1 --format='%H %s' -- MACOS_HANDOFF.md
      git rev-parse HEAD
      git status --short --branch

- 分支链接：https://github.com/Bowen-Wang-dev/GlassifAI/tree/feature/native-ui-redesign
- 不合并 main，不创建 PR，不 force push，不修改原上游。
