# GlassifAI Phase 2 · macOS 交接

基线为 Fork 的 feature/native-ui-redesign 在 2026-12-28 核实的提交 2f15061c02d42086be032a85be875dfa7851ce21。它包含 a187a18 的音频路由主线程修复，以及 4747963、2f15061 的 iPhone 预览修复。Fork 的 main 合并提交 5f35b76 与该基线的源码树一致。Phase 1 的 MACOS_HANDOFF.md 保留。

本阶段用 swiftui-native-design-27 的控件、状态和验收规范延续原有主界面。在 Session 区域新增原生摄像头按钮和 iPhone 音频输出 Menu。视频状态单独显示，音频输入和输出分别显示系统实际端口名称。按钮复用现有原生样式和兼容回退，保持 iOS 17.2 最低部署版本。

## 修改与运行方式

| 路径 | 职责 |
| --- | --- |
| ios/GlassifAI/Runtime/CameraControls.swift | 主 Actor 串行摄像头状态机、语音命令识别和核验、纯 Swift 视觉缓存 |
| ios/GlassifAI/Runtime/GlassifAICamera.swift | iPhone 权限、硬件队列、帧代次、扩展预览清空 |
| ios/GlassifAI/ViewModels/StreamSessionViewModel.swift | DAT 设备会话与 Camera 分离，摄像头功能启停、状态回调与清理 |
| ios/GlassifAI/Views/StreamSessionView.swift | 绑定两个驱动、来源、场景和实际捕获状态 |
| ios/GlassifAI/Runtime/GlassifAIExperienceView.swift | Session 摄像头按钮、状态恢复、Speaker / Receiver 菜单与真实路由 |
| ios/GlassifAI/Runtime/PhoneAudioOutput.swift | 机身音频路由偏好及外接设备策略 |
| ios/GlassifAI/Runtime/GlassifAIRealtimeSession.swift | 音频会话管理、视觉请求防护、会话内语音命令与结果 |
| native/GlassifAICodexBridge/src/lib.rs | 引导现有客户端委派处理相机指令并转交完成的用户转写 |
| ios/GlassifAITests/CameraControlTests.swift 与 scripts/check-ui.sh、scripts/validation/ | 本阶段纯 Swift 测试、Linux 入口、Xcode 归属和范围检查 |

应用每次启动默认关闭摄像头。Meta 注册和设备可用性监控持续独立运行。连接设备、开启或结束语音、返回前台都不会启动摄像头。切换来源会关闭旧摄像头，新来源等待显式启用。iPhone 进入后台关闭相机，回来后须再次开启。眼镜保留原有后台采集路径，但仅限用户已开启且设备仍可用的流。断开、权限或运行错误后需显式重试。

CameraControls 的启停由单个主 Actor worker 串行执行。开始后检查 AVCaptureSession 的运行和中断状态，或等待 DAT StreamState.streaming。应用收到暂停或停止时同步更新视觉状态。旧摄像头未确认停止时阻止开启另一来源。DAT 关相机只停止 Camera 功能，保留可用 DeviceSession 和蓝牙音频。眼镜流暂停和恢复仍可用于原有静音动作。停止事件同时可由手势、折叠、断开或故障触发，Phase 2 不再用这类事件结束语音。结束通话使用主界面现有按钮。

启停、来源切换和流暂停时立即使旧视觉缓存失效，并取消可取消的视觉请求。iPhone 停止时清空采集队列与扩展预览渲染器，DAT 停止时解除帧监听，清空预览、照片、节流时间戳和解码器。采集代次和当前来源在写入前再次核验。请求在取得 OAuth 会话后、发出图片前再检查缓存代次和新鲜度，返回时也检查代次。重新开启后必须有新 JPEG 才能回答视觉问题。已经传给远程服务的数据无法撤回。

语音控制复用现有 FramelessBidi 客户端委派及原有 speakable context 回传。Rust 桥转发完成的用户转写。Swift 只接受肯定、完整的中英文短命令，并要求委派与近期完成的用户转写一致。在当前会话中单次消费转写、按委派 ID 去重、等待共享摄像头控制返回成功或失败后再回传结果。普通聊天、疑问、否定和部分字幕不触发。固定框架依赖及 ChatGPT OAuth 没有变更。实际服务是否通过 sideband 提供完整转写、委派内容和回答时序仍需真机确认。缺少完整转写时返回验证失败，主屏按钮可继续控制。

音频策略由 Realtime 对象统一管理。启动会话时通过 LKRTCAudioSession 的配置锁与引用计数进行配置和激活，并同步更新 WebRTC 音频配置模板。使用 playAndRecord、voiceChat、现有混音与蓝牙 HFP 选项。当 iPhone 偏好为 Speaker 且系统未检测到外接输入或输出时使用 defaultToSpeaker。Receiver 移除该选项，让系统选择机身听筒或外接设备。眼镜优先 HFP，切回 iPhone 会清除本模块设置的 HFP 输入偏好。切换路由无需重建 WebRTC 会话。路由通知及中断后的重应用在主 Actor 更新，状态行读取 currentRoute。眼镜蓝牙不可用时显示实际路由和蓝牙设置恢复提示。

## 核实的 API 与待验证风险

- Meta DAT 1.2.0，锁定 e632f79513909cfd4e250f050fbccf0bf6392ea1。查阅对应的 MWDATCamera、MWDATCore arm64 Swift 接口，核对 WearablesInterface.checkPermissionStatus / requestPermission / createSession、DeviceSession.stateStream / addCamera、Camera.stop / state、Stream.start / state / statePublisher / videoFramePublisher。
- WebRTC 144.7559.11。核对项目固定发布包的校验和和 iOS RTCAudioSession 头文件，以及上游配置模板 API。macOS 构建需要实际核对 Objective-C 到 Swift 的导入以及 WebRTC 线程上的音频设备行为。
- Apple AVFoundation 和 AVFAudio。核对 AVCaptureSession、AVCaptureDevice 相机权限、AVSampleBufferVideoRenderer.flush、AVAudioSession.currentRoute、routeChangeNotification、playAndRecord、voiceChat 和 defaultToSpeaker。Apple 现行 defaultToSpeaker 文档与归档 QA1754 对配件行为的描述不同，验收要覆盖配件接入前后。系统可能不会选择用户预期的机身输出，实际状态以端口为准。眼镜未暴露 HFP 身份匹配 API，现有策略选择可用 HFP，需用同时连接其他蓝牙耳机的场景复测。
- DAT 的 Camera.stop 后同一 DeviceSession 重新 addCamera、无帧和暂停状态转换、背景视频路径、真实流断开与相机指示灯均待设备确认。
- Linux 没有 Xcode 和 Apple SDK。Swift 语法解析和纯 Swift XCTest 无法验证 UIKit、SwiftUI、AVFoundation、WebRTC、Meta SDK 或 Rust iOS framework 集成，也无法验证 UI 实际渲染与辅助功能。生成的 framework 须在 Mac 重新构建以包含本阶段的 Rust 源码。

参考来源为 Apple AVAudioSession CategoryOptions.defaultToSpeaker 文档及 QA1754、Apple AVSampleBufferVideoRenderer.flush 文档、Meta DAT 固定版本的 Swift interfaces，以及 LiveKit WebRTC 144.7559.11 发布包的 RTCAudioSession / RTCAudioSessionConfiguration headers。

## Linux 已执行

    PATH=/opt/glassifai-tools/swift-6.2.3-RELEASE-ubuntu24.04-aarch64/usr/bin:$PATH bash scripts/check-ui.sh

Swift 6.2.3 的 Swift 5 模式语法解析、swift-format 严格检查、OpenStep 源文件归属及 plist/scheme/固定依赖、iOS 17.2 核查通过。23 项 XCTest 全部通过，其中 Phase 1 展示用例 13 项，本阶段 10 项。新增用例覆盖默认关闭、共享启停、快速切换、停止失败保护、旧帧、视图缓存、后台、断开、暂停、中英文转写授权及音频策略。使用 Git diff 检查修改范围、空白、凭证模式和生成物。设备 SDK 测试与 CameraPreviewTests 保留给 Xcode。Linux 未构建 Rust iOS framework。

## macOS 获取、签名与构建

先核对原 Mac 工作目录的 git status 和 origin，保留本地改动、现有证书和 Meta 配置。已有干净的 Fork 副本可运行：

    git fetch origin feature/camera-audio-controls:refs/remotes/origin/feature/camera-audio-controls
    git switch --track origin/feature/camera-audio-controls
    git log -1 --format='%H %s'

新工作目录可用：

    git clone --branch feature/camera-audio-controls --single-branch https://github.com/Bowen-Wang-dev/GlassifAI.git GlassifAI-phase2
    cd GlassifAI-phase2

使用可用的 Xcode 27 / iOS 27 SDK 审核目标设计。Xcode 应沿用原有 Meta DAT 1.2.0、WebRTC 144.7559.11 固定依赖。先备份旧的生成物，并用项目原脚本重新生成包含最新 Rust 桥的 framework：

    xcodebuild -version
    xcodebuild -showsdks
    ./scripts/build-native.sh
    xcodebuild -project ios/GlassifAI.xcodeproj -scheme GlassifAI -resolvePackageDependencies
    xcodebuild -project ios/GlassifAI.xcodeproj -scheme GlassifAI -destination 'generic/platform=iOS Simulator' -configuration Debug CODE_SIGNING_ALLOWED=NO build
    xcrun simctl list devices available
    xcodebuild -project ios/GlassifAI.xcodeproj -scheme GlassifAI -destination 'platform=iOS Simulator,id=<simulator-udid>' test

需要原 Mac 已生效的开发团队、证书、设备配置和 Meta 注册参数。使用原 Bundle ID、注册信息及 callback。未跟踪的 framework、签名密钥和本地配置分别在本机处理。真机先用原有效签名在 Xcode 选择设备构建和部署，再执行下面的清单。

## Simulator 验收

- [ ] 使用 Xcode 构建、运行 App 和相关测试，至少包括 CameraControlTests、ConversationPresentationTests、CameraPreviewTests 和可用的 DAT mock 集成测试。
- [ ] 覆盖紧凑竖屏、横屏和宽屏，检查 Safe Area、浅色、深色、原有玻璃和兼容回退。
- [ ] 检查大号 Dynamic Type、VoiceOver 朗读按钮的名称和实际状态、菜单及预览 Sheet 焦点和关闭行为。
- [ ] 确认相机默认关闭、无 iPhone 相机或 DAT 时呈现错误并允许恢复。模拟器音频设备和摄像头结果不用于真机验收。

## iPhone 和 Meta Adventurer 验收

- [ ] 回归 Phase 1 登录同意页、设备码复制和验证、账户恢复或断开、失败重试、眼镜注册及 callback、设置、字幕、开始和结束会话、静音、打断、音视频状态、缩略图和扩展预览。缩略图在打开和关闭扩展预览时一直更新。
- [ ] 冷启动、连接眼镜、切换来源、开始语音时都无自动相机启动。确认两种相机均能手动开启和关闭，停止时检查 iPhone 相机指示和眼镜采集指示、预览清空、取消后续图片发送，且语音不中断。
- [ ] 在分别打开和关闭时尝试视觉提问，观察空缓存、新帧、关闭瞬间已有网络请求、快速连续操作和来源切换，确保不会复用旧图片或同时开启两个摄像头。
- [ ] 通话中实测 Turn on/off the camera、Enable/Disable vision、打开/关闭摄像头、开启/关闭视觉。测试普通提及、提问和否定语句。对照设备指示和实际状态确认成功后才反馈，拒绝授权、关闭、断开或重复请求有真实反馈。
- [ ] iPhone 无配件时默认 Speaker，听筒和扬声器双向切换。检查切换时同一通话持续、输入端口和麦克风静音/取消及打断行为。检查系统输出名称与物理发声位置相符。
- [ ] 验证有线耳机、AirPods、外接音频及系统主动切换路由。检查连接、拔出、来电中断、重新激活后显示与实际路由一致。
- [ ] Meta Adventurer 蓝牙 HFP 音频与麦克风正常，切换来源或调整 iPhone 扬声器偏好不会污染眼镜路由。缺少 HFP 时有实际端口和恢复提示，重连可恢复。
- [ ] 检查眼镜暂停/恢复静音手势、折叠、摘下、断开重连、重开相机和退至后台/锁屏/返回。流停止后语音保持，可用手机上的结束键。检查摄像头权限撤销和重新授权。
- [ ] 真机检查新按钮和菜单的触达性、VoiceOver、浅色深色、不同字号、展开预览以及长设备名称。复测温度、耗电和后台流稳定性。
