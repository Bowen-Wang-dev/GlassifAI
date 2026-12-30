# Iris 技术调研与长期开发路线图

- 调研基线为 2026-12-29 的本地 Iris 工作树，HEAD 为 af9f813767257b004dae91fc38f6587e9813390d。
- 本轮只研究和规划。下文的工程方案、参数及验收门槛是下一阶段的候选，须经审核后才实施。历史测试和用户反馈按各自证据记录。
- 入口：[当前基线](#2-当前仓库与验证基线) · [视觉数据流](#3-当前架构) · [DAT](#5-meta-dat-120-能力) · [第三方对照](#7-第三方源码评估) · [Backlog](#10-任务-backlog) · [实验](#11-真机质量与稳定性实验) · [恢复](#15-下一次-session-恢复)

## 1. 项目背景与产品目标

Iris 原名 GlassifAI，源自 [GlassifAI 上游](https://github.com/iannellomarco/GlassifAI)，在 [Iris Fork](https://github.com/Bowen-Wang-dev/GlassifAI) 维护。开发与验收统一在 MacBook Air M5 的 macOS 环境进行，使用 Xcode、Swift、SwiftUI 和嵌入式 Rust。真机基线为 iPhone 17 Pro Max 与用户称为 Meta Adventurer 的眼镜。实验先记录 Meta AI 中的销售型号、代际、固件和佩戴状态。“Adventurer”作为用户设备称谓保留，传感器像素数、原生拍照上限、视场及固件适配以该设备的官方型号资料和原图为准。

主要用途是实时语音和按需看图。先保证可用单帧的清晰度、完整视场和拍摄时间可信，再优化帧率。用户已接受低 FPS。保留已确认的 Iris 原生 SwiftUI 外观、App Icon、眼镜和机器人线稿、通话控件的尺寸、间距和动画。相机默认关闭，iPhone 模式每次开新通话优先 Speaker，外接设备的实际路由由系统决定。摄像头、DAT 设备会话和 ChatGPT 语音会话有各自的生命周期。

## 2. 当前仓库与验证基线

| 本地目录 | 分支和 HEAD | 用途 |
| --- | --- | --- |
| GlassifAI-phase2 | feature/camera-audio-controls · af9f813767257b004dae91fc38f6587e9813390d | 本轮目标，origin 指向 Iris Fork，本地跟踪引用与 HEAD 一致 |
| GlassifAI-phase1 | feature/native-ui-redesign · 2f15061c02d42086be032a85be875dfa7851ce21 | Phase 1 历史对照 |
| GlassifAI | dat-1.2.0 · 589612c136d6c623ea6e446904a2c4aaa24e5e10 | DAT 迁移历史对照 |

Phase 2 在 ed06dff 增加独立相机与 iPhone 音频控制，在 2cfe3e4 加固实时会话，在 e6ed163 改名 Iris，0276391 调整启动与控件，af9f813 增加通话状态淡入淡出。工作树原有三处未提交修改：[ConversationComponents](../ios/GlassifAI/Runtime/ConversationComponents.swift) 的乐观界面过渡和退出动画完成后挂断，[ExperienceView](../ios/GlassifAI/Runtime/GlassifAIExperienceView.swift) 的显式开始／停止动作，以及 [RealtimeSession](../ios/GlassifAI/Runtime/GlassifAIRealtimeSession.swift) 的 ICE 等待取消检查、gatherOnce 和 DEBUG 启动时序。后续测试必须注明使用提交版或含本地差异的构建。追踪此差异前先回看 git diff。

入口为 ios/Iris.xcodeproj、Iris scheme。App Swift 代码仍位于 ios/GlassifAI，目标最低 iOS 17.2。调研机实际 xcodebuild 显示 Xcode 26.6（17F113）。历史交接中 Linux 与 Xcode 27 的运行建议以本轮 macOS 工作流和实际安装为准。依赖见 [Package.resolved](../ios/Iris.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)。DAT 1.2.0 固定 e632f79513909cfd4e250f050fbccf0bf6392ea1，LiveKit WebRTC 144.7559.11 固定 46f2af86f06b9a8a9158d37cadda5cb5a214e4c4。Rust 桥和 vendored Codex 的构建、分发边界见 [BUILDING](BUILDING.md)、[CODEX-IOS-PORT](CODEX-IOS-PORT.md)、[SECURITY-MODEL](SECURITY-MODEL.md)、[AUTHENTICATION](AUTHENTICATION.md)、[现有架构](ARCHITECTURE.md) 与 [第三方声明](../THIRD_PARTY_NOTICES.md)。

| 里程碑 | 状态 | 可追溯证据与覆盖范围 |
| --- | --- | --- |
| DAT 1.2.0 迁移 | Implemented | 589612c、本地固定包工作树和接口，旁路构建目录 .build-glassifai 下有历史 build、签名、设备安装／启动记录。该证据覆盖迁移和运行准备，画质、锁屏、Wi-Fi 需独立验收 |
| Phase 1 原生 UI 及 iPhone 预览 | Implemented | 350a9d7、a187a18、4747963、2f15061，[Phase 1 交接](../MACOS_HANDOFF.md)。本地 phase1-preview-continuous-regression.log 记录 19 项 Simulator 通过，有签名构建、安装日志及画面留档。辅助功能、物理路由、眼镜仍需人工签核 |
| Phase 2 独立控制与 Iris UI | Implemented | [Phase 2 交接](../MACOS_HANDOFF_PHASE2.md)、Iris [真机清单](IRIS_DEVICE_ACCEPTANCE.md)。本地 Phase2/acceptance.log 与 simulator-final.log 各记录 29 项通过，历史 Iris/ 下有构建及装机日志。日志无法替代当前工作树的真机验收，清单逐项初始待测 |
| 用户真机观察 | Researching | 公告牌回复读出顶部大字，小字被描述为模糊或反光。原生拍照观感更清晰且可见范围更广。锁屏后语音似乎可用，视觉不可用。暂无同场成对样本、实测帧尺寸、上传 JPEG、锁屏分层计数或可归因的设备日志 |

## 3. 当前架构

~~~mermaid
flowchart LR
  G[眼镜传感器] --> D[DAT DeviceSession 与 Camera]
  G --> N[眼镜原生照片对照]
  D --> S[Stream videoFramePublisher]
  D --> P[Stream.capturePhoto 与照片回调]
  P --> PO[现有照片预览状态]
  S --> F[前台 makeUIImage]
  S --> B[后台 sampleBuffer]
  B --> V[压缩样本 VideoToolbox]
  B --> C[原始像素缓冲]
  V --> C
  C --> CI[软件 CIContext 转 CGImage]
  F --> PRE[SwiftUI 预览 fill 与 clip]
  F --> J[节流 JPEG 0.58]
  CI --> J
  PH[iPhone AVCaptureSession] --> PR[iPhone 预览层]
  PH --> J2[采集队列 JPEG 0.58]
  J --> GU[来源及代次校验]
  J2 --> GU
  GU --> K[最近一张 JPEG 缓存]
  R[WebRTC 语音及 Rust sideband] --> H[视觉委派]
  H --> REQ[取新鲜 JPEG 与模型]
  K --> REQ
  REQ --> COD[Codex Responses 单张 JPEG]
  COD --> R
  CTRL[CameraControls] --> D
  CTRL --> PH
  CTRL --> CLEAR[停止切源暂停时清理与取消]
  CLEAR --> K
~~~

| 位置 | 可证实的数据行为 |
| --- | --- |
| [StreamSessionViewModel](../ios/GlassifAI/ViewModels/StreamSessionViewModel.swift#L395) | 当前启流为 .raw、selectedResolution（初值 .high）、24 FPS。标签 low 360×640、medium 504×896、high 720×1280 是代码请求标签。前台每次有效回调尝试 makeUIImage，同一 UIImage 分叉到显示和 JPEG。代理已有 capture UUID、stream 实例、当前状态防护 |
| [VideoPreviewView](../ios/GlassifAI/Runtime/VideoPreviewView.swift#L22)、[ExperienceView](../ios/GlassifAI/Runtime/GlassifAIExperienceView.swift#L204) | 眼镜缩略图 88×66，展开容器宽高比 0.75，两者渲染均 fill 再 clip。若源方向为竖向 9:16 且居中，约呈现原高的 42%（缩略图）或 75%（展开）。这是基于名义比例的显示几何推导。实际方向、偏移、视场来自真机四边标记 |
| [后台采集分支](../ios/GlassifAI/ViewModels/StreamSessionViewModel.swift#L196)、[VideoDecoder](../ios/GlassifAI/ViewModels/VideoDecoder.swift) | 回调进入 MainActor 后检查 UIApplication 是否 .background。有压缩 block buffer 时使用 VT，原始图像缓冲直接进入软件 CI。后台构造 CGImage 全缓冲矩形和 UIImage，跳过眼镜预览输出。decoderSpecification 为 nil，请求 BGRA/IOSurface，同步等待异步帧，按格式变化重建，回调错误可静默丢弃，无明确等关键帧与同格式连续失败恢复 |
| [GlassifAICamera](../ios/GlassifAI/Runtime/GlassifAICamera.swift#L125)、[StreamSessionView](../ios/GlassifAI/Views/StreamSessionView.swift#L163) | iPhone 相机预览各自走 AV 层 aspect fill。视觉用独立采样回调在采集队列从像素缓冲全 extent 转 JPEG。两源共用提交入口，在来源与代次有效时进入同一视觉缓存。iPhone 后台策略是关闭相机 |
| [JPEG](../ios/GlassifAI/ViewModels/StreamSessionViewModel.swift#L151)、[VisionFrameCache](../ios/GlassifAI/Runtime/CameraControls.swift#L164) | 两源都约每秒编码一次，固定质量 0.58。眼镜成功编码且 ≤1,500,000 B 才更新时间戳，过大或编码失败可能导致下一帧立即再试。缓存仍可保留前一个 JPEG 直到过期。缓存只保留最近一张，按提交 Date 至多 10 秒，无捕获 PTS、像素尺寸或源端生成时间。相机开着且无人提问也会编码 |
| [RealtimeSession](../ios/GlassifAI/Runtime/GlassifAIRealtimeSession.swift#L394)、[Rust 桥](../native/GlassifAICodexBridge/src/lib.rs) | WebRTC 语音独立运行，sideband 分流相机控制与视觉委派。Swift 检查缓存代次、OAuth 等待后重查，选账户已列出的优先视觉模型 gpt-5.6-sol 或第一个模型，以 JSON 单个 input_image 的 base64 data URL 发送现成字节，无显式 detail 字段。结果经 sideband 返回给语音，超时设置 45 秒。返回再次检查会话和代次。使用实际请求选中的模型记录验收，不把源码优先项当成服务端固定行为 |
| [静态照片入口](../ios/GlassifAI/ViewModels/StreamSessionViewModel.swift#L273) | 已订阅流内 PhotoData 并解成 UIImage 放到照片预览状态，同类有 capturePhoto(.jpeg) 方法。当前主视觉请求不读取这个入口或原始照片字节。没有独立 Camera.photo 路径 |

## 4. 四层视觉问题与根因状态

| 层 | 已确认 | 疑似／未调查 | 可证伪方法 |
| --- | --- | --- | --- |
| 传感器及眼镜原生照片 | 用户观察到原生照片更宽、更清晰 | 静态曝光、动态范围、稳定化、镜头校正、原生照片取景与视频模式差异未量化 | 三脚架固定眼镜、同距离和光照拍原图，保留有方向的尺寸、四边地标与中心投影。原图记录 EXIF 方向及实际机型，灯光和反光单独分组 |
| DAT 实际传输 | Iris 请求 high/24/raw。SDK 有码率及传输适配相关变更 | 真实像素尺寸、交付 FPS、链路、码率、硬件压缩和边缘丢失发生点未知 | 收取点记录 CVPixelBuffer/CMFormatDescription 尺寸、clean aperture、旋转、PTS、间隔、codec 和传输分类。用 .hvc1 样本测压缩 payload 码率，与 .raw 的像素缓冲字节分别报告 |
| 本地预览 | fill + clip 会裁切与容器比例不同的帧 | 主观取景偏移也可能来自方向、上游取景或截图缩放。当前无同一帧截图和全帧对照 | 同一捕获 ID 对照全幅等比 fit 导出、两种视图截图和方向箭头。测左右上下地标，确认相对中心与镜像 |
| 模型 JPEG | 单次显式 0.58 编码和限额。发送的是缓存 JPEG，路径不经过显示裁切。现有 app 侧未看到显式二次缩放、二次 JPEG 或把预览截图当输入 | makeUIImage 的黑盒处理、后台像素格式和方向、JPEG 压缩影响、旧帧、服务端采样及模型读字贡献待定。上游视频压缩后再 JPEG 是分层损失 | 对齐 PTS、尺寸、方向、地标、像素直方图。离线解码请求内的 base64，核对与缓存字节及尺寸。以同一解码帧逐档 JPEG 及已知清晰图片建立视觉模型上限。分开比较人工、Apple Vision OCR、模型转写 |

用户反馈还不能把相机视场较窄归因到某一层。当前最强的代码证据是预览有独立裁切、模型输入经低质量 JPEG、采集帧的真实性缺少诊断。公告板拍摄以暗部、眩光、对焦、头像运动和远处字号分别做对照。清晰度目标使用字符错误率和可读字号，引入客观视场和时效指标。

## 5. Meta DAT 1.2.0 能力

### 视频、分辨率与速率

固定 arm64 MWDATCamera swiftinterface 明确 StreamConfiguration 接受 UInt 帧率，公开 .high/.medium/.low 和 .raw/.hvc1，未在接口声明中列帧率枚举。官方 Camera streaming 示例指南在所读 main 快照明确列出 **2、7、15、24、30 FPS**，无参默认 .raw/.medium/30。1.2.0 二进制是否在本设备准确按最低档交付需真机核验。官方指南还描述网况差时先降分辨率，再降帧率（适应性降档最低到 15 的说明针对较高请求档。显式 2/7 请求的行为应单列验证，不能套这条下限）。[DAT 1.2.0](https://github.com/meta/meta-wearables-dat-ios/tree/e632f79513909cfd4e250f050fbccf0bf6392ea1) · [官方示例指南快照](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/camera-streaming/SKILL.md)

| 请求 FPS | 文档判断 | 实验顺序 |
| --- | --- | --- |
| 1、3、5、10 | 所读官方指南未列。UInt 允许表达这些整数，设备接受、失败、归一化属于未公开行为 | 不排入支持档的主矩阵。若确有价值，只在隔离实验记录回调，并且产品不依赖这些值 |
| 2 | 所读官方指南最低列出值。尚无此设备的交付证据 | 7/15 基线稳定后测试，重点看冷起、最大帧龄、视角切换和锁屏关键帧等待 |
| 7、15 | 官方列出，AutoLoom 有相应请求参数 | 优先做清晰度和感知延迟对照 |
| 24、30 | 官方列出，24 是 Iris 当前请求档 | 24 作为基线，30 用于验证功耗和自适应上界 |

帧率降低在固定链路预算下可能增加平均每帧字节，也可能让编码器同步下调目标码率。弱链路自动分辨率压低、动作模糊、I 帧频率和固件的其他策略都可能改变结果。比较实际 PTS、分辨率分布、压缩字节／帧、码率和 OCR。把低 FPS 请求、手机端少做 JPEG、服务器上传频率视为三个独立控制量。

### 蓝牙、Wi-Fi 和照片

- 蓝牙 LE 用于低带宽连接和控制，流的链路随平台、设备、权限和 SDK 可用能力变化。Meta 示例以 Wi-Fi 为 camera streaming 推荐路径，社区 #297 有旧版本的 Wi-Fi SoftAP 和 Bluetooth Classic/ExternalAccessory 回退实测，不能把其中的分辨率和吞吐外推到本机。HFP 属于语音路由，不能用作视频走何种链路的证据。模型请求另需 iPhone 互联网，SoftAP 可改变公网路径。用版本、关联证据和系统提示记录传输结果，留出无法判定类别。[官方集成文档](https://wearables.developer.meta.com/docs/develop/dat/build-integration-ios/) · [#297](https://github.com/meta/meta-wearables-dat-ios/discussions/297)
- 1.1.1 修复链路有余量时仍被限制在 500 kbps，1.2.0 新增 localNetworkPermissionDenied。1.2.0 的 Wi-Fi Aware 为实验性，iOS 26.5+，需要 Info.plist、已签名权益和官方配对确认。发布说明提到首次配对用 pairingCode、confirm/cancel，取消或 60 秒无响应回退 SoftAP。基线先验证已有路径和签名，Wi-Fi Aware 不进入首轮实施。版本说明给出机制，不给本眼镜性能承诺。[固定发行日志](https://github.com/meta/meta-wearables-dat-ios/blob/e632f79513909cfd4e250f050fbccf0bf6392ea1/CHANGELOG.md)
- 流内照片 Stream.capturePhoto(format:) 返回是否受理，photoDataPublisher 异步交付 JPEG 或 HEIC，错误看 errorPublisher。发行日志记载流内照片超时 10 秒。只有时间相关性和实际可读细节才能证明它优于流帧。1.2.0 对 standalone Camera.photo 提供 .small/.medium/.large/.full 与 .low/.medium/.high，start/stop、state、error、transferProgress，及照片字节和时间戳。此能力自 1.0 系列标记实验性，1.2.0 在 Photo.start 请求与 streaming 同样的 Wi-Fi 连接。流与 Photo 竞争相机，用停止 stream、启停 Photo、复启 stream 的序列做真机验证。Stream 暴露 start/stop 和 .paused 状态，未看到公开的 Stream.pause/resume。DeviceSession.pause/resume 自 1.1.0 起存在，作用域是整条设备会话。Iris 的 WebRTC 应可继续，硬件抢占、HFP 和恢复状态仍需检查。[固定发行日志](https://github.com/meta/meta-wearables-dat-ios/blob/e632f79513909cfd4e250f050fbccf0bf6392ea1/CHANGELOG.md)


## 6. 后台和锁屏的诊断与设计

[Meta Discussion #142](https://github.com/meta/meta-wearables-dat-ios/discussions/142) 的 [附件指南](https://github.com/user-attachments/files/26895606/BackgroundStreamingGuide.md) 早于 0.9。采用 [维护者更新](https://github.com/meta/meta-wearables-dat-ios/discussions/142#discussioncomment-19698077) 对应的 addCamera/config 和 camera.stream。维护者说明 .raw 后台停交帧，.hvc1 可继续交付压缩样本，硬件 VT 可能在进入后台时失效。运行真实双工通话和明确开启的眼镜相机时，按 Meta 和 iOS 支持的会话模式测试。后台音频继续只证明音频路径还在工作。

| 检查点 | 当前情况 | 后续观测和处理 |
| --- | --- | --- |
| 运行资格 | 源 Info.plist 声明 audio、bluetooth-central、bluetooth-peripheral、external-accessory。本地网络描述、Bonjour 和 ExternalAccessory 协议已有。源码 entitlements 文件只有 Keychain group | 对准备测试的签名产物读取实际 entitlement 键及 live 公网路径。本机 Iris/Device 留档产物的 Info.plist 可读取，codesign 对其 entitlement blob 发出无效警告，因此未据该留档确认签名能力。后续按实测构建重新核对。检查现有 HotspotConfiguration、Wi-Fi Info 和配置许可是否具备。若缺失，记录证据再决定是否另开签名工作 |
| 生命周期 | StreamSessionView 与 ExperienceView 均观察 ScenePhase，DAT 回调另检查 UIApplication；iPhone 相机进后台关闭 | 区分 inactive、background、锁屏、热恢复、终止。用单一事件时间线关联屏幕操作、scene、applicationState、AVAudioSession interruption、DAT device/camera/stream state。锁屏判定由实验操作记录，.background 同时可能由应用切换引起 |
| 收帧 | 当前 .raw 是后台无新帧的首要解释 | 对照 .raw/.hvc1，最先在回调入口统计接收序列和 PTS。分别核对眼镜连接、音频有效、压缩样本交付，锁屏后更换目标标记 |
| 解码 | 已有 VT 路径但 decoder 选择不显式，软件 CI 只负责像素转换 | 用官方 decoder spec 禁用硬件加速的方案独立做实验。记录 session create、实际选择的 decoder、输入及回调 OSStatus、失败计数、格式/参数集变更、重建代次和首关键帧等待。按序提交必要的参考样本，帧稀疏化放在解码输出侧。受控重建后等待可随机访问的同步帧并设超时，有界队列，取消旧回调 |
| 缓存和 UI | 旧预览可能保留直到流状态改变。后台分支即时转换全帧，前台重新依赖 SDK makeUIImage | 分离 UI 渲染和请求帧，暂停／断开／关闭清除缓存、待处理结果和预览。解锁后只呈现新代次的帧。没有真实新帧时进入等待或不可用。若演示预览显示上次帧，禁止进入模型缓存并显式标识过时 |
| 请求、响应与路由 | 真实音频 session、分离 URLSession 和 sideband，各自可能失败 | 按同一请求 ID 记录选帧、生成 JPEG、发送、首事件、完成、sideband 回传和语音首声。区分在线、凭证可访问性、网络切换、请求取消、HTTP 失败和缺帧。对照首开机解锁后再锁屏与正常反复锁屏。保留现行 Keychain／认证配置 |

官方 CameraAccess 同版示例的 CameraViewModel 使用 .hvc1/low/24，进入后台主动结束活动预览会话，示例的录制分支另处理压缩帧。VideoFrameDecoder 在支持系统上关闭硬件加速，处理格式／失效和下一关键帧，并允许显示上次成功帧。Iris 应借鉴恢复机制，视觉推理须用有独立时间戳的新成功帧。独立通话中的后台 JPEG 和网络返回仍需 Iris 真机证明。使用真正的音频会话遵循系统规则，后台几分钟或几小时后的冷启动、静止保活、锁着发起拍摄分别独立验证。系统杀进程、权限撤销、用户关相机后清除授权和缓存。[CameraAccess](https://github.com/meta/meta-wearables-dat-ios/tree/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/samples/CameraAccess) · [Apple ScenePhase](https://developer.apple.com/documentation/swiftui/scenephase) · [Apple 后台执行](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time) · [VideoToolbox](https://developer.apple.com/documentation/videotoolbox/vtdecompressionsession)

## 7. 第三方源码评估

调研日期统一为 2026-12-29。以下快照来自 GitHub 公共 ref 和定点文件。CI 与测试只记录查阅到的报告或测试体，本轮未运行第三方构建。正式复制前重新核查目标文件头、来源和分发限制，保留修改记录。

| 项目 | 分支或版本、SHA、许可证 | 实际检查与结论 |
| --- | --- | --- |
| [AutoLoom](https://github.com/tolgawox-byte/GlassifAI/tree/62e9222eebc006ecd0fa533628eb8f7169568c78) | autoloom-glasses-jarvis-v1 · 62e9222eebc006ecd0fa533628eb8f7169568c78 · 根 MIT（Marco Iannello），保留原文件版权与第三方声明 | 同源，13 个指定 Swift 模块、Package.resolved、NOTICE 表及相关 XCTest。其 DAT 1.0.1 为 0bd369298eef6a980ad0bdb6c8a5502f2c02a08c，WebRTC 与 Iris 同版。分支 HEAD 提交消息引用 CI 38505949350 对较早 6c840b5 的 393/395 iOS（2 跳过）及 13/13 Rust，HEAD 与设备行为需另验。其桌面伴侣、工具编排、记忆和 UI 不进入 Iris 本期 |
| [Meta 固定 SDK](https://github.com/meta/meta-wearables-dat-ios/tree/e632f79513909cfd4e250f050fbccf0bf6392ea1) | 1.2.0 标签 · e632f79513909cfd4e250f050fbccf0bf6392ea1 · Meta Wearables Developer Terms/AUP | 核对固定二进制 Swift 接口 Camera/Core、CHANGELOG、LICENSE。本标签树无 samples 目录 |
| [Meta 官方样例](https://github.com/meta/meta-wearables-dat-ios/tree/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/samples/CameraAccess) | main · 0b53e63aa8f2d45127d1887e8a425dd5236e3bf5（2026-12-17，Release 1.2.0）· Meta Terms/AUP，源码另看文件头 | 查看 CameraViewModel、VideoFrameDecoder、WiFiAwarePairingViewModel、Info.plist、CameraAccess.entitlements、Camera streaming 和 Voice Invocations 指南。用固定标签接口与同发布源码互证。样例签名包括 HotspotConfiguration、wifi-info、wifi-aware，按能力最小化评估。无需复制整个样例 |
| [GlassifAI 上游](https://github.com/iannellomarco/GlassifAI/tree/591b280810929f23ce8acdf0a5d6c28f896e3188) | main · 591b280810929f23ce8acdf0a5d6c28f896e3188 · MIT | 远端主线列出 d5fa48f 初始版本和 591b280 hands-free，已在本地历史。比对原始 StreamSessionViewModel、依赖锁和 LICENSE，原本 DAT 0.4.0。公开列表无 open PR，[迁移 PR #1](https://github.com/iannellomarco/GlassifAI/pull/1) 已关闭且 API merged=false，Iris Fork 有自身迁移 589612c。查到的最近列表未显示另有待合入项。本轮重点 Fork 为 AutoLoom，其余列表条目只作候选索引 |
| [OpenVision](https://github.com/soulful-ai/openvision/tree/94a269e316d5cef91be6ee06ef04726a29bd6e1c) | main · 94a269e316d5cef91be6ee06ef04726a29bd6e1c · MIT（OpenVision Contributors）。Vendor 各自许可 | GlassesManager 用 DAT 0.4.0 StreamSession、30 FPS、JPEG 照片入口。FrameChange 用小尺寸灰度签名计算归一化差异，另做描述相似度过滤。AudioCaptureService、AudioSessionManager 管本地音频输入和设备模式。SpeechActivityDetector、TurnTimeline 分离说话结束与请求时序。AIBackendProtocol、GeminiVisionService 可借接口分层与只对新场景触发的思路。旧 DAT 调用、模型密钥、AVAudioEngine 配置及 vendor 不纳入现行 Iris 集成。所读源码有场景策略，未取得相同眼镜的成绩或覆盖报告 |
| [Tupo Vision](https://github.com/KeonyRus/tupo_vision/tree/8e1355459b8dd726c183edd8f681b93d5f2d2eea) | main · 8e1355459b8dd726c183edd8f681b93d5f2d2eea · MIT（KeonyRus） | Kotlin 和 Android DAT 1.0.1。Frames 把最新 raw I420 转 NV21 再以 quality 82 编码 JPEG，照片分支处理 HEIC、EXIF 方向和 JPEG，Engine 请求 HIGH/7，按请求取流帧或照片，Gemini Live 另有质量 65。Responses 做文本／图片请求与增量消费。KeepAliveService 走 Android 前台服务和常驻通知，MediaWatch 观察路由／媒体状态。复用 on-demand 与时序分类思路，iOS 不移植 Kotlin、YuvImage、wake lock、媒体监听触发。源码树未找到可佐证的自动化媒体测试 |
| [VisionClaw](https://github.com/Intent-Lab/VisionClaw/tree/3f39807058c5ddf9faf763de3cbc70aa0b5f6fad) | main · 3f39807058c5ddf9faf763de3cbc70aa0b5f6fad · 根 LICENSE 为 Meta Developer Terms/AUP，无统一 MIT 许可凭据 | iOS CameraAccess 派生 StreamSessionViewModel 请求 .hvc1/15、区分前后台样本、软件 CI、统计请求与实际 FPS。VideoDecoder 优先软件 spec、有系统选择回退；GeminiConfig 是单独模型入口。可对照诊断并隔离硬件回退，授权范围另查。未审阅其全部 Android／模型路径或真机报告 |

### AutoLoom 逐模块复用判定

**可直接复用候选** 指无 DAT ABI 依赖的纯策略源及测试向量，可在许可证和文件依赖核对后择取。**适配** 需将实现接入 Iris 的 capture UUID、视图、WebRTC 或当前 SDK。完整复用需在下一轮设计评审通过。

| 文件 | 实现及依赖 | 测试线索 | Iris 取舍 |
| --- | --- | --- | --- |
| VideoDecoder.swift | VT Session 模式切换、错误分类、同步样本判定、回调输出与队列，软件模式禁用硬件，重启进入关键帧等待 | AutoLoomRayBanMediaTests 有 失效→重建、默认软件、等待同步帧测试 | 适配，优先组合 Meta 同版行为与 Iris 代次。为 nil 回调、OSStatus、取消、格式变化补测试。限制自动切硬件于前台实验 |
| StreamSessionViewModel.swift | profiles 7/15/24/30、传输 fallback watchdog、DAT 会话和两种照片、为音频临时让出相机 | AutoLoomCameraTests profile、fallback、计数，AutoLoomVisionAndAssistantTests 原始和压缩样本 | 适配配置数据结构、指标和回调分离。1.0.1 的错误／重连映射以 1.2.0 重做；不照搬默认 504p、自动显式开机或图库逻辑 |
| FrameSelection.swift | CVPixelBuffer 亮度采样，局部锐度、曝光、场景差异和新鲜度评分。纯 measureLuma、sceneDifference、score 可拆 | AutoLoomVisionPipelineTests 失焦、切景、过期和并列选新 | 最适合小范围复用纯策略与人工样本，接 Iris 帧类型后再标定，曝光分数避免投机选过亮 |
| FramePipeline.swift | CapturedFrame、FrameStore 限量与源／epoch，指标、像素复制、VisionFrameEncoder、PreviewRenderer。依赖 CoreVideo/CI/AVFoundation | AutoLoomCoreTests 缓存、编码与节流，VisionPipelineTests 环形帧和重置 | 适配时间戳、诊断计数、编码单入口。不复制全局 store 或 preview renderer，避免主线程容器及 UIImage 二次转换 |
| VisionCapture.swift | 细节分类、patch/字节预算、单未决 StillPhotoCoordinator 超时与迟到屏障、ImageIO 去元数据与必要时重编码 | AutoLoomVisionAndAssistantTests 迟到过期、大小和模型限制，VisionPipelineTests 文本区域 | 复用迟到隔离思想及纯边界测试。内容分类需支持中文与粤语，不能假定其模型像素预算适用。关闭其默认 upscale，保留全图，元数据只传必要方向 |
| LiveVision.swift | 明示启停、节流、场景差异和结果去重，绑定 FrameStore 与 AssistantOrchestrator | AutoLoomLiveVisionTests 模式显式、摄像头和会话前置、策略；视觉记忆另有测试 | 复用纯门槛和超时思路，连续上传后置且须产品授权。不要引进记忆或默认观察 |
| PhotoDirector.swift | ImageIO 降采样后计算亮度、边缘、缩略图比较，质量提示和二次采集辅助，含车辆业务状态 | AutoLoomDealerSuperModeTests photo hints | 可拆亮度、锐度提示和测量测试。不引入车辆 ID、展厅流程、自动连拍 |
| GlassesLifecycle.swift | 状态派生、HEVC 锁屏策略、停帧判定和 app/连接观测 | AutoLoomVoiceActionTests、AutoLoomRayBanMediaTests | 复用可判定的停帧决策与时钟测试，适配 Adventurer 与 1.2.0 错误，HEVC 是必要线索，真机结果决定对用户的承诺 |
| MediaResourceCoordinator.swift | 用活动集合仲裁摄像头、录制、语音、照片、唤醒等资源冲突 | AutoLoomJarvisExpansionTests 媒体冲突 | 复用冲突表模式，基于 Iris CameraControls 做相机所有权；预设真实通话允许与视频共存，照片只占摄像头 |
| AudioRouteMonitor.swift | AVAudioSession 当前端口、系统通知、偏好和 HFP 识别 | AutoLoomCoreTests 端口名和偏好 | 当前已有主 Actor 通知链，复用路由快照和诊断规则。属性名与实际发声真机核对，HFP 名称匹配只作建议，不自动抢其他配件 |
| AudioFlowWatchdog.swift | 根据 WebRTC 统计、事件和当前路由判断上下行无流，区别不可判定与无声 | AutoLoomRealtimeReliabilityTests | 优先复用纯 verdict 与统计差分测试，适配相同版本 WebRTC 数据源。静音／沉默不误判，恢复限次且保持用户路由 |
| VoiceCatalog.swift | 静态 voice 目录、存储迁移、失败回退阶梯和启动报告，含后端约定 | AutoLoomJarvisTests voice 列表和阶梯 | 只借能力探测与时序观察，不固定导入其 voice ID、语言、提供商或改 OAuth |
| WakePhrase.swift | 文本词边界匹配、Speech framework stream 和 AVAudioEngine，受音频会话及 OS 权限约束 | AutoLoomVoiceTests、AutoLoomJarvisTests 词边界和自然口令 | 可复用纯匹配测试思想，普通话和粤语需单独建立质量。监听器、后台常驻和麦克风控制暂缓，优先核对官方唤醒路径 |

Translation.swift 使用 Apple Vision OCR、NaturalLanguage 与 Translation framework，桥接 Async 翻译和语言包，包含文档／翻译测试以及 iOS 可用性判断。可改写 SignReader 及翻译状态模型，按当前 OS 列出识别语言并校验包是否离线可用；不移入其 AssistantOrchestrator、UI 设置、土耳其语默认词汇或文档读取。测试用例参见 [AutoLoom 测试目录](https://github.com/tolgawox-byte/GlassifAI/tree/62e9222eebc006ecd0fa533628eb8f7169568c78/ios/GlassifAITests)。[Apple Vision OCR](https://developer.apple.com/documentation/vision/vnrecognizetextrequest) · [Apple Translation](https://developer.apple.com/documentation/translation)

复用次序为帧质量纯函数与测试向量、解码恢复策略、单次拍照时序、音频统计判定。引入任何源码时记原路径、提交、版权、修改说明、依赖与测试。MIT 文件保留版权和许可文本，AutoLoom 中 Meta 源文件和 vendored 代码分别按上游声明核查。Meta Terms/AUP 的示例优先作为架构参考，发布资格由对应渠道与当时条款决定。


## 8. 候选方案和推荐架构

| 方案 | 潜在收益 | 成本和故障面 | 顺序 |
| --- | --- | --- | --- |
| 原视频配置，独立测量并改进 JPEG | 同源控制变量可快速衡量 0.58 带来的损失，减少无请求编码 | 不能提升已丢失的光学或传输信息 | P0 先建立基线，P1 进入普通模式 |
| high + 15/7/2 FPS | 可能得到更高每帧有效清晰度，减少帧处理成本 | 低档帧年龄、关键帧间隔、收帧突发、分辨率降档及收益待测 | 与高档基线对照，用字错误率及延迟选默认 |
| HEVC + 软件解码 | 已知可继续后台收样本，能观测压缩码率和失效点 | CPU、电耗、热与重建成本，不能任意跳过预测帧 | 视觉诊断后以可回退配置测试，锁屏默认候选须通过 B 组 |
| 流内 JPEG | 单张对应询问，不经过 Iris 视频 JPEG 品质设置，开发风险较低 | 实际尺寸／视场／等待可能与流相近，失败和迟到需隔离 | 高细节首选候选，实测可用后启用 |
| 实验性独立 .full/.high | 对文字可能明显改善，SDK 名义质量可调 | Wi-Fi 关联、抢相机、恢复、可发布性、数秒等待 | 只在验证版本做对照，发布取舍须用户决定 |
| OCR + 原图和可选文字 ROI | 本地可返回可置信文字，引导模型关注小字且保留全幅语境 | 误读、坐标方向、文字混合语言、上行体积，受模型多图支持约束 | 在已有可靠全图后试验，仅高细节启用 |
| 持续视觉 | 场景变化提示、对话上下文省手动请求 | 成本、隐私、热和重复描述显著增加 | 远期独立评审，默认关闭、本地先筛选 |

### 普通视觉模式

1. 摄像头由用户授权开启。采集沿用 DeviceSession/Camera/Stream，不随普通语音开始而开。UI 用自己的显示采样频率与显示内容，保留已确认风格。先做临时诊断的全幅对照，用户产品 UI 是否改 fit 由后续审核。
2. 管线以像素缓冲、捕获 PTS、单调到达时间、source/generation、方向、尺寸、clean aperture 为来源。协调器只拥有受限的帧引用或拷贝。第一版预算为每源最多 3 帧和大约 0.8 秒窗口，2 FPS 档可按实测调整候选密度，单帧过期仍硬性拒绝。iPhone 采集池优先只留一帧，记录内存和丢帧后再扩容。
3. 首轮可先做只在请求时编码最新帧，再引入亮度均匀、锐度、爆白/欠曝、抖动和场景差异。资格条件优先于打分。只比较同一当前场景的新帧，平分时优先最新。变化信号应抑制重复上传，不能拦截用户对同一画面进行不同提问。
4. 请求工单绑定会话、代次和截止时间。优先校验可用性，必要时短等新帧，仅对选中帧执行一次面向有效载荷的方向规范化和 JPEG 编码。尺寸匹配时保留全像素。质量从 0.85 做候选，通过实验选 0.75/0.85/0.92/0.95 中的质量和大小平衡。超限时从同一源缓冲按明确次序尝试可控的质量或尺寸，限制编码尝试数，记录最终选择且避免对前次 JPEG 转码。最终请求在发送前校验代次与新鲜度，响应回传时再校验。

### 高细节视觉模式

- 根据用户的视觉问题判断公告牌、菜单、文件／书、显示器、标签、小字、翻译和物件细节。普通模式始终能手动要求更清晰的一张。先尝试同一场景最好的全幅视频帧，明确高细节的请求可选择经过验收的流内静态拍照。复拍由清晰度失败、场景变动或用户要求触发，界面或语音提示处于拍摄。等待失败时说明使用了何种输入或报告当前不可用。
- 照片协调用单个拍摄工单，约束 generation、回调时间窗和 capture 状态。超时的迟到回调不分配给下次；SDK 无关联 ID 时保持单未决或等待已知边界后再受理。独立模式停止流、等待确认、启动 Photo、接收并验证字节、停止 Photo；仅在此前授权仍有效、设备仍连接的情况下恢复流和等新帧，关相机或断开立即取消，保留音频会话。
- OCR 从完整规范方向原图开始，读取混合中文与英文字段，保留置信度、边界框和版面。必要时以原像素 ROI 加边距为第二输入，原图始终随请求保留为上下文。模型接口多图不明时只发全图，可补本地 OCR 提示并标记不确定。任何插值或增强只可用于可读性对照，不纳入真实新增细节；读字缺失时让用户靠近、避开反光或重新取景。模型明示存储、计费和图片上限按实际账户接口核对。

## 9. 分阶段顺序与进入门槛

| 阶段 | 状态 | 范围 | 进入及退出条件 |
| --- | --- | --- | --- |
| Phase 1 | Implemented | SwiftUI 改造、iPhone 预览 | 历史 Simulator 证据已保留，沿用真机回归表 |
| Phase 2 | Implemented | 相机独立、音频路由、Iris 品牌及控件 | 先核对三处本地差异，真机试验前建立可重放基线 |
| Phase 3A | Planned | 基线验收、分层指标、固定标靶和原图对照 | 用户审核本文后才开始。退出须定位至少一段画质损失，留必要原始数值和无敏感内容的可比样本 |
| Phase 3B | Planned | HEVC/软件解码、回前台和锁屏视觉、基础连接诊断 | 3A 建立可复现的原路径和测量点。退出须支持已开通话及已开相机的锁屏新目标，或明确记录设备不具备的条件和恢复策略 |
| Phase 3C | Planned | 画质档、按需 JPEG、选帧。帧清晰度与 CPU 序列可并行试验 | 3A 指标可用，3B 路径用于每档锁屏回归。退出须提升可读性或降低开销且通过安全、稳定性预算 |
| Phase 4 | Planned | 高细节流内照片、OCR／ROI、音频及连接可靠性 | 3C 有可回退方案。独立照片研发与发布决策单列 |
| Phase 5 | Planned | 语音触发、多语种、会话恢复、诊断和轻量设置 | 媒体稳定性与权限体验基线已通过。连续视觉与实验性触发单列产品评审 |

建议下一轮只批准 **Phase 3A**。输入为已知构建、现有签名、标靶和真机可用窗口。先确定哪一层损害可读性，以及锁屏的最早断点。资料、指标和复现步骤齐全后再批准改动和真机部署。

## 10. 任务 Backlog

P0 为阻塞项，P1 为近期可靠性或核心能力，P2 为延后体验，P3 为需产品判断的扩展。状态值固定为 **Planned、Researching、Blocked、Ready、In Progress、Implemented、Verified**。Ready 需范围和依赖已就绪，Implemented 需实现和相关测试记录，Verified 需对该任务的验收场景有真实证据。非真机逻辑自动化可单独标记通过，无设备证据的设备功能仍为 Implemented。Blocked 应带阻塞条件。更新行时保留 ID，补证据链接、运行版本和结果日期。

| ID | 优先级 | 依赖 | 状态 | 内容及可核验验收 |
| --- | --- | --- | --- | --- |
| BAS-001 | P0 | 用户审核 | Planned | 固定真机基线、构建 ID 和工作树指纹，记录系统／固件、App 渠道及签名能力。重复执行设备清单 UI-01–08、CAM-01/06、DAT-01 和 RG-01。以所测构建和历史构建分别记结果 |
| VIS-001 | P0 | BAS-001 | Researching | 四层几何及清晰度。复现 3 次，分层同场标靶记尺寸、边缘、方向、裁切、OCR；校验上传 JPEG 与生成字节完全一致 |
| OBS-001 | P0 | BAS-001 | Implemented | Debug 按会话汇总收帧、转码、缓存与请求，结束时将最近一份写至应用容器的 Library/Caches/iris-vision-diagnostics.json。iOS 26.5 模拟器通过汇总导出和跨会话隔离两项测试，真机采样待测 |
| VIS-002 | P1 | VIS-001、OBS-001 | Researching | 正式支持档 2/7/15/24/30 请求与交付矩阵。同场比较尺寸、实际 FPS、压缩码率、可读性、首帧。选可重复改善的最低档或留回滚 |
| VIS-003 | P1 | VIS-001、OBS-001 | Planned | JPEG 改按需，质量档和超限逻辑。同源比较 0.58/0.75/0.85/0.92/0.95，连续无视觉提问时上传与编码为 0，验证高细节字错误率、大小和混合通话延迟 |
| VIS-004 | P1 | VIS-003、VIS-006 | Planned | 近期最佳帧，锐度/曝光/运动/场景。自动测试同场更清晰、换景首帧、方向变化、平分和越界帧场景；真人移动下无过时答复 |
| VIS-005 | P1 | VIS-003、VIS-006 | Researching | 流内照片按需。检查 return Bool、超时、取消和晚回调。与同场流帧和原生拍照量化，至少 3 次快开关与旁边语音不断 |
| VIS-006 | P0 | OBS-001 | Planned | 用 PTS、单调时钟、代次及应用状态判新鲜度。设备断开、场景切换、权限撤销、暂停和关机时失效；模拟时钟异常及迟到结果，违规旧帧上传为 0 |
| VIS-007 | P2 | VIS-005、VIS-006、用户批准试验 | Planned | standalone .full/.high 与流抢占实验。比较大小、OCR、传输时间及复启，恢复失败语音持续。分发可行性有 Meta 版本／渠道依据后才考虑产品化 |
| VIS-008 | P2 | VIS-003、VIS-004 | Planned | 文字阅读 OCR 与可选 ROI。量中英文错误率、版面、方向、响应延迟和模型多图可用性，局部补充保留全幅原图 |
| VIS-009 | P2 | VIS-004、VIS-006 | Planned | 场景变更与重复输入抑制，静态及曝光波动不过度触发，同画面显式第二问仍可执行 |
| VIS-010 | P3 | VIS-009、PERF-001、用户决策 | Planned | 连续视觉选择开关、明确指示、频率／字节预算和即时停止，证明不开启时无自动上传，断开／后台不继承授权 |
| NET-001 | P1 | BAS-001、OBS-001 | Researching | 区分 Bluetooth Classic、SoftAP、未知路径及网络断链。有效签名和权限对照、降档和状态能记录，模型公网可达性另测 |
| NET-002 | P2 | NET-001、用户批准试验 | Planned | Wi-Fi Aware 实验，iOS 版本、渠道、已有签名和配对码同意核对。测试 confirm、cancel、60 秒回退、权限拒绝与公网保持 |
| BG-001 | P0 | BAS-001、OBS-001 | Researching | .raw/.hvc1 同设备同场切后台锁屏，对比回调、时长和音频 HFP。至少 10 次过渡及 15 分钟正常语音后台运行，定位 transport 与 process 断点 |
| BG-002 | P0 | BG-001、VIS-006 | Planned | 软件 VT、串行解码、错误重建与关键帧门控。真实锁屏反复和格式变化后解锁无无限黑屏，无假新帧，恢复延迟量化 |
| BG-003 | P0 | BG-002、VIS-003 | Planned | 眼镜相机与语音已开启时，在锁屏切换目标并问答。新目标答案、请求、响应和语音链可追溯；关相机或断开不再发图。完成至少 10 轮和 60 分钟持续测试 |
| CON-001 | P1 | BG-001、VIS-006 | Planned | 折叠／摘下／重新佩戴、重连与 AutoDeviceSelector 恢复。设备可预备重连，用户关闭相机后保持关闭。有限退避，禁止抢另一副眼镜，失联不挂断尚存语音 |
| CON-002 | P1 | OBS-001、BG-002 | Planned | 区分 transport 停帧、decode 停帧、暂停、转码故障。测模拟帧抖动及真机长停帧，界面表达正确原因，重启有限 |
| CON-003 | P1 | BAS-001、CON-001 | Implemented | 设备、摄像头和语音独立生命周期已有实现，使用 CAM-01–08 与 DAT-03 验证三次启停和断开、摄像头 LED、旧帧及音频无中断 |
| CON-004 | P2 | CON-001、CON-003 | Planned | 优化前台佩戴眼镜后开启视频的等待时间。分别测冷启动和重开，记录点击到 DAT 会话启动、会话启动到首张可用帧的时间和 unavailable 次数。构建 5 用户确认前台能开启视频，连接速度仍可优化。 |
| AUD-001 | P1 | BAS-001 | Implemented | 现有音频路由监控。真机校验输入、输出和偏好，覆盖唯一 HFP、双配件及 AirPods，记录实际端口和物理发声 |
| AUD-002 | P1 | AUD-001、OBS-001 | Planned | 上行／下行无声、断流、静音与安静环境区分。利用 RTC stats 差分与通话状态；失效限次修复，误报警记录并复核 |
| AUD-003 | P1 | AUD-001 | Implemented | iPhone Speaker／Receiver 和外设回归，用 AU-01–05 验证。新通话默认 Speaker，不中断会话，外设实际路由显示准确 |
| AUD-004 | P1 | AUD-001、AUD-002 | Planned | 来电、Siri、其他 App、媒体服务重置和 HFP 断开。中断恢复旁路记录，切回不自动开相机，失败可重试 |
| AUD-005 | P1 | AUD-001 | Planned | 通话输出菜单显示扬声器、听筒，以及系统为本通话提供的可选外设，显示设备名称并勾选实际发声端。连接 AirPods 后仍验证能选回机身，拔出或切换外设时列表和勾选及时更新，通话持续 |
| UX-001 | P2 | BAS-001、用户决定渠道 | Researching | 官方 Hey Meta Voice Invocations 名称、注册批准、地区／语言、锁屏和冷启动。Mock 在开始后先确认链接，再验唯一确认回调。先试打开／回到 App，独立验证能否开始真实通话 |
| UX-002 | P2 | UX-001、CON-001 | Researching | 实验性 DAT Inputs 捕获键、触摸板/动作按钮能力，记录本机事件类型。现行 stream pause/resume 手势映射由 DAT-03 复测，避免双触发 |
| UX-003 | P3 | AUD-004、UX-001、用户授权常驻麦克风 | Planned | 自定义 EN/普通话/粤语唤醒，可前台受控试验，噪声和误触发量化。App 被终止和锁屏的启动分别评估 |
| UX-004 | P1 | BAS-001 | Implemented | 保护 Iris 原生 UI、图标、间距、转场、减少动态效果与 VoiceOver。跑 UI-01–08，注明已有本地改动及构建来源 |
| UX-005 | P2 | VIS-002、BG-003、OBS-001 | Planned | 可选画质档和低调诊断页，主界面只呈现可操作状态。诊断不含画面或凭证，记录可导出，默认策略有真机数据 |
| AI-001 | P1 | BAS-001 | Implemented | 保留现在的登录与模型发现，用 RG-01/02 验证。错误响应显示可操作信息，源或网络不可用时不臆测图片 |
| AI-002 | P2 | AI-001、VIS-003 | Planned | 模型选择和状态反馈，以账户可见与视觉能力为条件。验证图片、回退、取消、限流与已切换会话的旧回复 |
| AI-003 | P2 | AI-001、AUD-004 | Planned | 可恢复会话与上下文边界，语音与视觉任务独立，结束后取消旧工单。破网后凭证可用时开始新连接，是否续接已批准上下文单列 |
| AI-004 | P1 | OBS-001、AUD-002 | Planned | 测冷启动、语音首响应及视觉委派耗时，区分 ICE、信令、等待新帧与模型生成。验证快挂断及重连，不遮挡首个用户回合 |
| LANG-001 | P2 | AI-001、VIS-008 | Planned | 英语、普通话、粤语的命令识别、转述、文字阅读和翻译，使用固定语言样本和混合文字。分别验证能力及误触发，对翻译包缺失有可理解状态 |
| PERF-001 | P1 | OBS-001、VIS-003、BG-002 | Planned | 5/15/30/60 分钟比较两端电池、CPU、内存、热、编码、网络和 E2E，达成已批准门槛，报告环境和波动 |


## 11. 真机质量与稳定性实验

设备固定为 iPhone 17 Pro Max 和 Meta Adventurer。每轮记录日期、完整构建 ID/HEAD/dirty 指纹、macOS 与 Xcode、iOS build、眼镜销售型号、序列号脱敏别名、眼镜固件、Meta AI App 版、DAT pin 和可见签名能力。固定手机与眼镜起始电量区间、充电状态、屏幕亮度、音量、姿态、室温、距目标距离、场景照度、网络和配件。每条件至少三次独立重启采集，随机或交替条件顺序。单轮至少测起流后 60 秒，分出 0–30 秒适应阶段与稳定区间，不把热机和冷启放同一统计。固定设备姿态做几何和静物，用可重复走位测头部运动。上一组热负荷显著时先冷却再切组。

| 组 | 变量和控制组 | 场景及输出 |
| --- | --- | --- |
| Q1 几何归因 | 同一姿态拍眼镜原生原图、DAT 原始帧、流内照片、独立照片（许可时）、Iris 预览、上传 JPEG。原生和 DAT 不能同时取时锁住姿态和光照，记录拍摄顺序 | 使用[固定标靶和采样表](fixtures/IRIS_Q1_CAPTURE.md)。每层比视场内标志个数、比例、镜像、中心偏移、EXIF/clean aperture，按同一 PTS 对齐预览／JPEG 路径 |
| Q2 传输档 | low/medium/high × 2/7/15/24/30，先 high/24 raw 基线，做 high/15、high/7、high/2，medium/24 和 high/30 对照，再补其余组合。对可用档比较 raw/hvc1 与已辨认链路，1/3/5/10 单独可选探针 | 逐档记录请求与交付、稳定分辨率比例、首帧、PTS 中位/尾部 FPS 与丢帧。近距和较弱链路分层，截图裁切与实测原图分别存档 |
| Q3 JPEG | 同一解码帧五档 0.58/0.75/0.85/0.92/0.95。控制编码器版本、像素尺寸和方向，对照源清晰度和原样透传静态图。单独测超限分支 | 至少 6 个公开标靶场景、每个 3 帧。公告牌、白纸菜单、显示器、商品标签、书中文字、室外阴影与室内低光。覆盖移动、侧角、镜面反光和混合简繁／英语。记录文件体积、编码 p50/p95、OCR/CER、人读与同账户模型答对比例 |
| Q4 照片获益 | 视频、流内 JPEG、独立 full/high、眼镜原生原图。重复静态同景，比较一次真实请求截图的完整字节 | 细字可读性、视场、方向、拍摄／传输延迟、回流首帧、音频抖动、拒绝及迟到。比较 OCR 辅助、ROI、全图与同模型的多图接收结果 |
| B1 背景分层 | 前台、inactive、Home 后台、锁屏后 10 秒/1/5 分钟、解锁回前台。比较 raw/hvc1，软件与系统选择仅做允许的对照。音频活跃/中断和摄像头授权状态交叉 | 至少 10 次锁屏／解锁，锁屏后助手须辨认刚换的随机标记。收帧、解码、选择、编码、发送、首事件和语音逐段核对。测试通话中路由、无网、蓝牙断开、权限撤销、回前台首次新帧、新旧代次隔离 |
| B2 媒体竞争 | 正常语音、眼镜相机启停、流内照片、并发视觉问题、电话/Siri/外接配件、折叠／摘下／重戴、在附近重连 | 对照原设备清单 CAM/DAT/AU/VC。每轮变更真实目标，确认 LED、麦克风、真实路由和交互反馈，分别标识等待、拒绝、超时、暂停、过期、取消 |
| E1 能耗与长会话 | 5/15/30/60 分钟检查点，Q2 基线与入选档，纯语音、语音+空闲视频、语音+定时按需视觉、锁屏真实通话。固定测试请求间隔和字数 | 至少 3 个 60 分钟运行，记录眼镜／手机电池百分点、可用高精度功耗、CPU/内存峰值与趋势、热状态占比、链路与上传字节、帧龄和请求 p50/p95、无声和停帧次数。分有调试器与无调试器抽查 |
| E2 网络切换与回退 | 家庭 Wi-Fi、SoftAP、已支持 Bluetooth Classic、可用蜂窝和网络切换，Wi-Fi Aware 仅批准后独立测试 | 断网后重试、眼镜重连前后、Local Network 拒绝和恢复、DNS/公网请求时序。记录无法辨认传输时的观测来源，不用当前 Wi-Fi 图标猜媒体路径 |

### 指标记录和判断

1. 每段用单调时钟建立时间线。收帧记录序号、PTS、单调接收时刻、源代次、压缩／raw 类别、尺寸、像素格式、方向和状态。有效 FPS = 区间帧数除以实际采样窗。分别统计接收、成功解码、合格选择及实际发送。报间隔 p50、p95、最长停顿、分辨率驻留分布和是否伴随重复 PTS。以压缩块字节 × 8/秒估计 HEVC 视频 payload（不含链路开销）。Raw 像素缓冲只记内存处理量。网络账目分眼镜链路和手机上行，最终 JPEG 与 base64 JSON 也分别记录。
2. 同一标靶保存人工标注的 UTF-8 正文、字号和四边坐标。OCR 及 GPT 转写用字符编辑距离／标注字符数计算 CER，另列漏行率、逐行全对率和最小可读字号。混合语言保留文字、标点规范和分段。中心与边缘、运动与反光独立报告，保守答复无图或不确定时单列。记录亮度分布、过曝比例与锐度分数，性能判定以可读性为先，锐度分数作解释。
3. 以 signpost 或受控 debug 计时定位拍摄、VT、转换与编码。请求链统计用户说完到首个可用语音、选中帧年龄、发出到首事件和完整回答。若设备 OS 只给整数电池，报告重复的百分点区间和测量噪声。App CPU 与内存用 Instruments/MetricKit 可得项，热用 ProcessInfo thermalState 或设备指标。不把日志、调试器或截图的开销算进产品性能。
4. 建议门槛供用户审核：关键标靶 3 次重复可比，较 raw/high/24、JPEG 0.58 的 CER 至少相对下降 20% 或临界字号小一档。需要报告绝对差，在基线 CER 已为零时保持满分并使用更难标靶。画质增益以同一实际视场样本评价。正常视觉选择的帧年龄 p95 初始候选 ≤1.5 秒，绝对过期值从实测和场景设置决定。关闭、切源、权限撤销、断开及重建后旧帧发送 0，空闲按需视觉上传 0，B1 的 10 次锁屏与 3 次 E1 长轮全部记录。语音响应 p95 初始回归预算相对基线 +300 ms，底线是连续语音可用。普通视觉 p95 相对原路径不明显变差，讨论时再为流内照片、独立照片分别定预算。长会话应无异常退出、不可恢复停帧或持续 serious/critical 温度，CPU、内存、耗电相对数字及噪声须列出。门槛不达标时保持原有可回退开关并记录具体限制。
5. 所有日志写实验 ID 和关联信息，不写 OAuth token、图像 base64、个人图片、SSID、原始设备标识或完整字幕。素材用自制标靶，临时保存在受限本地目录，验收完成按用户同意的时限删除。JPEG 大小检验同时记录是否经过裁 ROI 或缩放和回退原因。

~~~text
实验 ID / 日期 / 执行人 / 构建指纹 / 对照构建
设备别名 / iOS build / 眼镜固件 / Meta AI / 签名能力摘要
用户动作 / 允许的会话 / 配件与实际 route / 场景、距离、照度
请求与实测档 / 链路证据 / codec / 状态时间线 / 中断原因
收到、解码、过期、缓存、发送计数 / 尺寸及 PTS / JPEG 字节及质量
CER、最小可读字号、视场标记 / 延迟 / CPU、内存、电池、热
结果 通过、失败、未测或不适用 / 日志或素材权限及留存 / 下一步
~~~

## 12. 权限、隐私和发布风险

- 相机关闭、显式中断、权限撤销、折叠或断开时取消拍照和可取消请求，清空 JPEG、像素缓冲、显示和 OCR 结果。已发送的请求无法撤回。显示状态与实际相机 LED 独立核验。通话可继续，后续观看用户须主动授权。任何自动重连与自动还原摄像头分开决策，预设保守关闭。
- 避免后台滥用：有效语音活动出现才依赖相应音频后台模式，不持续无声播放、不借模拟音频或隐蔽常驻启动摄像头。按用户授权和 OS 支持范围启用麦克风、相机、Bluetooth、局域网。实验 entitlement 的可用性、签名与发行能力独立验证。锁屏请求问题用生命周期、网络和已有凭证的实际状态定位。
- 现有请求指定 store=false，线上保留和隐私承诺仍由账户所用服务及其条款确定。诊断只持久化最小计数和时间，业务 UI 仅显示状态。原始照片可含 GPS、设备信息及方向。传输前检查 ImageIO 元数据，保留用于正确显示的方向或先规范化，禁传不必要字段。OCR 文本按同样的视觉隐私标准管理。
- 分发要区分生产、开发和 beta。Meta Developer Terms/AUP、Apple 隐私文本与频道能力以批准版本核对。实验性的 Voice Invocations、Inputs、Wi-Fi Aware、standalone Photo 独立隔离；当前项目不调整签名、App ID、OAuth 或账户机制。[Meta Terms](https://wearables.developer.meta.com/terms) · [Apple Background Execution](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time)

## 13. 决策记录

| 记录 | 状态和来源 | 决策及复核条件 |
| --- | --- | --- |
| ADR-001 | 既有产品要求 · 2026-12-29 | 画质、视场和新鲜度优先。选择最可读的实测低 FPS，24 作对照，不以大字一次答对定案 |
| ADR-002 | 既有产品要求 · 2026-12-29 | 独立控制相机、设备和语音。相机默认关，关相机即清理，设备恢复对语音与相机分别生效 |
| ADR-003 | 既有产品要求 · 2026-12-29 | 保留 Iris 原生 UI、既有账户登录与身份；本轮规划不改实现。从现行样式扩展，任何主预览取景调整先用诊断对照评审 |
| ADR-004 | 建议 · 2026-12-29 | HEVC 软件解码为后台候选，lock/foreground 端到端验证后决定默认。先证明真实新样本，再处理解码、缓存和网络 |
| ADR-005 | 建议 · 2026-12-29 | 最新源帧按需单次 JPEG 先行，择优评分随对照精度再引入，静态照片独立请求。局部 ROI 要带全场上下文，增强只用于显示或实验 |
| ADR-006 | 建议 · 2026-12-29 | 从 AutoLoom 选择纯模块与测试向量，Meta 同版做 API 依据，逐个集成附许可，使用 Iris 现有控制边界 |
| ADR-007 | 既有工作流 · 2026-12-29 | 所有开发、构建、测试、真机部署在 macOS，使用本地 HEAD 加工作树基线。提交、推送和阶段启动各按明确授权 |

## 14. 待确认和用户决定

| 事项 | 当前边界与获得答案的方式 |
| --- | --- |
| 设备身份与已安装构建 | 验收前记录实际商品型号／固件、iOS 与 Iris 构建。原生照片分辨率、视场和支持档与实验记录同存 |
| 画质默认和等待成本 | 由 Q1–Q4 得到 Pareto 结果，再决定默认普通档，是否允许高细节自动切换，以及可接受的等待时间。先记录已有用户允许低 FPS 的偏好 |
| 取景 UI | 由 VIS-001 同源截图决定产品 UI 是否改为全幅图、保留缩略图裁切或加取景提示。先保留现有设计样式 |
| Wi-Fi 与相机高质量发布 | 根据 NET-001 和官方许可决定是否在 beta 探索 Wi-Fi Aware 和 standalone 照片，以及是否允许后续签名变更 |
| Hey Meta 与锁屏启动 | 固定 Core Swift 接口有 VoiceInvocationsStream 与 LaunchApp。官方 1.2.0 主线示例标记实验性，需 Developer Center 批准、已注册 Bundle ID 与可识别 App 名称，接收后答复一次。用户所说 start GPT 是否可注册、当前地区语言、锁屏能否前台化并建立可用双工通话待 UX-001。Iris 未接此入口。Inputs 另为实验性，并依赖 started session。现有流暂停/恢复手势属于活跃会话控制。自定义语音匹配先做前台授权测试，冷启动、终止后常驻和长期后台无支持证据。[官方 Voice Invocations 说明](https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/plugins/mwdat-ios/skills/voice-invocations/SKILL.md) |
| 连续视觉和上下文留存 | 后期决定是否提供连续上传或跨会话存储。明确用户何时开始、停止、可看什么，先做有限本地筛选和成本评估 |
| 已有本地通话修改 | 需用户决定后续以当前三处修改做基线或单独收口。先保存实测对应工作树指纹，避免对通话启动结果错误归因 |

## 15. 下一次 Session 恢复

1. 打开本文件及 [真机清单](IRIS_DEVICE_ACCEPTANCE.md)，到 GlassifAI-phase2 运行 git status --short --branch、git log -1、git diff --stat 与 git diff。比较 §2 的 HEAD 和三处本地修改，只处理用户批准的差异。核对 Info.plist、实际签名产物、Xcode 与锁定依赖。旧手册项目名只作历史。
2. 读最近更新记录、ADR、Backlog 状态和最近试验 ID。先回溯最近失败环节及实验原始指标。若新工具链或固件有变化，把它标成新基线并保留旧值。
3. 在用户批准 Phase 3A 后优先 BAS-001、OBS-001、VIS-001，然后做 BG-001 和 NET-001 的归因。每次只改变一个主要变量，保持可回退的 raw/high/24、原图/原 JPEG 和合法语音会话对照。首轮结束回填实测值、版本和可证伪结论。
4. 状态转换记录于 §16。遇到数据缺口标明原因及下一次最省成本的复测；不得依据外部项目通过或模拟器通过标记眼镜 Verified。开发开工、安装、签名、提交和推送按下一轮授权处理。

## 16. 文档更新历史

### 构建 3 真机反馈

- 眼镜双向语音、前台相机换物识别和手动关相机通过。用户可见的内侧灯开相机时持续白色，关闭时先变黄再熄灭。关相机后语音继续。
- 眼镜相机在锁屏前能识别正确目标。锁屏后内侧灯由白变黄再熄灭，GPT 报告无可用画面。锁屏停流环节仍待回调和解码计数确认。优先验证已建立语音通话中的眼镜后台取帧，锁屏后换入从未入镜的物体来确认是新帧。
- iPhone 无耳机时扬声器 → 听筒 → 扬声器通过，通话持续。接入 AirPods 后，两个菜单选项都继续走 AirPods，菜单缺少其名称。用户选择保留单选菜单，增加可选外设和实际路由勾选，见 AUD-005。
- 用户报告 GPT 视场和清晰度低于眼镜采样画面，愿意用更低帧率换清晰度。用 VIS-001 分别比对预览、DAT 全帧与请求 JPEG，之后用 VIS-002 和 VIS-003 验证低 FPS 及压缩档。

### BG-001 下一轮对照构建

- Debug 启动环境变量 IRIS_DAT_BACKGROUND_HEVC=1 请求 .hvc1，同一构建默认仍用 .raw，两组保持原有分辨率和 24 FPS。将 HEVC 设为模拟器默认时，两项 DAT mock 视频集成测试无法按预期拿到预览，实际眼镜的 HEVC 交付还需核对。退出规则和切前后台时清除视觉缓存独立于编码档。
- 先做前台换物，再锁屏换入新物，测试结束立刻取报告。比较两档的眼镜收帧、解码、缓存和请求计数。先确认 HEVC 的前台首帧和锁屏新帧，再压低帧率或改 JPEG。

| 日期 | 基线 | 变更 | 后续 |
| --- | --- | --- | --- |
| 2026-12-29 | af9f813 + 三处既有工作树差异 · DAT 1.2.0 | 首版研究。追踪视觉和后台链路，记录 SDK／第三方固定快照、分期任务和真机矩阵 | 等待用户审核 Phase 3A。实测 FPS、带宽、清晰度和锁屏结果待补 |

### 构建 4 真机结果与构建 5 对照

- 构建 4 在 41.369 秒进入后台，最后一次眼镜回调在 41.381 秒。后台只处理了切换时留下的一张 720×1280 图像，之后 61 秒没有新回调。53.809 秒的视觉请求以无新鲜帧结束。报告未区分请求档，无法从中确认该轮已启用 HEVC。用户另观察到冷启动时预览等待过长，曾需要重新打开应用恢复。
- 构建 5 的真机 Debug 默认请求 HEVC、7 FPS、现有高分辨率档。参考 Meta CameraAccess 和 VisionClaw 按缓冲类型区分原始与压缩样本，压缩前后台均进入独立的串行软件解码。参考 AutoLoom 的启动观察与有限回退，成功以首张可用画面为准。前台遇到可恢复启动失败时清理并重建 DAT 会话，最多尝试一次 raw 对照。IRIS_DAT_BACKGROUND_HEVC=0 可选择真机 Debug 的 raw 对照，模拟器 DAT mock 保留 raw。
- 新增请求编码、压缩与原始样本、相机会话启动、首帧和重试计数。先核对真机前台首帧，再锁屏换物，挂断后立即保存报告。首次试验结果不推广为锁屏支持结论。

### 构建 5 真机结果与构建 6 改动

- 用户确认开着屏幕可以进入通话并打开视频，开镜等待优化见 CON-004。锁屏后内侧灯仍亮。视觉提问时助手沉默，追问后说还没收到图片。
- 该通电话在 78.820 秒进入后台，收到并解码 52 帧，最后一帧在 88.057 秒收到。7 张后台 JPEG 进入缓存。日志没有记录视觉请求或上传。88.057 秒后到解锁也未记录新帧，持续采集仍需真机复测。
- 构建 6 从 WebRTC 数据通道和现有旁路接收视觉委派，以委派 ID 去重。开关相机仍经旁路的独立用户指令校验。相机刚开启或场景切换后，可在请求中短暂等待一张新帧。记录两个入口的委派、用户回合、旁路状态和结果回传，视觉 HTTP 请求增加总资源时限。
- 对照 Meta CameraAccess 的软件解码和 VisionClaw 的后台帧处理，结合构建 5 的后台解码记录，优先修复视觉请求入口。复测时先亮屏辨认一次，再锁屏 5 秒和 30 秒分别换入新物体提问，最后解锁挂断并保存报告。

### 构建 6 真机结果与构建 7 改动

- 用户确认最后一次亮屏识别正常在锁屏功能改动之前。构建 6 亮屏有 183 张 JPEG，进后台 34.6 秒内有 32 张 JPEG。启动通话后 4.997 秒视觉委派旁路报错，11.507 秒收到开镜请求，15.081 秒收到首张可用画面。整通电话无视觉请求记录。该报告的旁路状态只有失败分类，原因仍待确认。
- 构建 7 在可重试的旁路失败后，由 iOS WebSocket 使用现有通话 ID 加入同一端点并回传同一委派 ID。诊断分别记录通话连接、旁路重连、HTTP 状态、系统网络错误码和眼镜视频流状态。后台 JPEG 有效期为 3 秒，最多等 3 秒取新帧。
- 参考 [VisionClaw 的 LiveKit 通话](https://github.com/Intent-Lab/VisionClaw/blob/3f39807058c5ddf9faf763de3cbc70aa0b5f6fad/samples/CameraAccess/CameraAccess/OpenClaw/LiveKitSession.swift) 对照眼镜帧到媒体发布的边界，参考 [AutoLoom 的视觉执行器](https://github.com/tolgawox-byte/GlassifAI/blob/62e9222eebc006ecd0fa533628eb8f7169568c78/ios/GlassifAI/Runtime/AssistantOrchestrator.swift) 对照按询问选择 JPEG 的调用。Iris 已测到 JPEG 后继续查现有 OpenAI 通话委派连接。
- 真机先完成亮屏问答，再锁屏 5 秒和 45 秒分别换入新物并提问。验证收到委派、发图、结果回传和听到回答。构建 6 在最后一帧与解锁之间有约 10 秒空窗，长时间后台仍需单独验证。

### 构建 8 前台视觉恢复对照

- P0 以构建 3 的已验证源码快照为对照，独立工作树基于 28c4436，使用原版通话 UI。恢复 raw / 24 FPS、原相机生命周期、原视觉委派处理和原请求时限。构建 7 与锁屏实验保留在原工作树。
- 客户端按已有账户路径处理当前视觉委派，记录旁路状态、图像请求 HTTP 状态及回传入队计数。诊断不落盘图片、原话或凭证。开镜速度仍按 CON-004 单独测量。
- P1 以锁屏后出现的全新物体为验收输入。完成 P0 真机对照后，再以 Meta CameraAccess 的 HEVC 和软件解码方向分离验证 DAT 供帧与视觉请求交付。进度和原始证据索引见 [开发进度](IRIS_DEVELOPMENT_PROGRESS.md)。

## Build 9 核心真机验收

P0 和 P1 核心真机验收已完成。Build 9 双向语音正常，手动开镜后正确识别亮屏物体。锁屏约 10 秒换物后仍能识别，随后数分钟内多次识别新物体。用户确认接受。

设备记录后台收帧及解码各 1,663 帧，缓存更新 220 次，最后收帧距进入后台约 241 秒。后台 6 次图片请求均返回 HTTP 200，分析完成与回复入队各 6 次，发图帧龄 43–636 毫秒。原始报告留存在本地。

下一轮先补两项本轮未单独测试的真机回归：解锁后换物验证预览和识别恢复，手动关镜后换物验证旧缓存失效及普通语音继续。

Build 8 本地稳定基线为 8f5972c，32 项模拟器测试通过，恢复备份位于本地 Build8Archive。Build 9 的 35 项模拟器测试通过，签名安装后读回 1.0（9）。验收源码与已测试的源码差异一致。两处 AGENTS.md 的效率规范一致。历史实验见开发路线图与进度记录。
