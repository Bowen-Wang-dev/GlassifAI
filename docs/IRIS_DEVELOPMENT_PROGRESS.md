# Iris 开发进度

## P0 前台视觉恢复对照 · 构建 8

- **已确认**。当前独立工作树为 feature/iris-foreground-vision-recovery，基于 28c4436。用于恢复的构建 3 快照在上一级 Iris 构建目录的 MainDiagnosticsSource.ldZ8K0，签名构建参数在 main-diagnostics-device.log，用户通过记录见路线图 §16。构建 4 报告 iris-build4-report.MgmKWF/report.json 记录前台识图完成一次，用时 3.652 秒。构建 7 的 build7-latest-report.json 记录 404 帧、55 张入缓存 JPEG、旁路 HTTP 403、零视觉请求。
- **当前假设**。前台恢复对照可区分较早链路今天是否仍可工作。构建 3 到 7 的 OAuth Swift 实现及 Rust 桥源码没有相应变化，403 的具体服务端原因待确认。构建 7 收到有效 JPEG，因此单独更改编码参数无法解释那次零视觉请求。设备此次读取确认安装前版本为 7。
- **实际修改**。恢复构建 3 的相机采集、视觉委派、图片请求及结果回传。加入 HTTP 状态和回传入队诊断、模拟器事件回放测试。原锁屏实验工作树和 phase2 工作树独立保留。当前本地仓库与远端分支列表未找到 IRIS_HANDOFF.md、IRIS_VISION_RESEARCH.md、IRIS_BUILD_HISTORY.md 或单独的归档分支，以上述快照、Git 及现存两份 Iris 文档补足对照。
- **参考代码**。GlassifAI 591b280 走 24 FPS，从眼镜缓冲编码 JPEG，再按需发图。AutoLoom 62e9222 使用 JPEG data URL，并按任务选择真实帧。Meta CameraAccess 0b53e63 用 HEVC 24 FPS 和独立解码。VisionClaw 3f39807 向 LiveKit 发布真实视频轨道，并保留后台媒体轨道。Iris 当前的按需图像请求链路与该轨道机制不同。
- **模拟器**。32 项全部通过。新增测试通过 DAT mock 播放视频，用生产相机绑定接收 JPEG，回放普通交流及视觉委派，检查真实请求体的 JPEG 与问题、解析模拟 SSE、核对同一委派收到答案，关相机后无第二笔图像请求。WebRTC 双向音频、账户实时服务与物理眼镜由真机验证。
- **装机**。使用同一工作树完成签名构建并通过 codesign 校验。设备安装后读回 Iris 1.0（8）。构建和设备回执在上一级 Iris 构建目录的 build8-device.log、build8-install.json 和 build8-verify.json。
- **当前唯一下一步**。在 iPhone 的构建 8 执行亮屏换物验收，挂断后核对旁路、发图及回答记录。

## P1 锁屏持续取帧 · 构建 9

### 基线和供帧调查

- 用户已通过构建 8 的前台换物、关镜和双向语音验收。ForegroundVisionRecovery 已归档到本地 8f5972c，P1BackgroundVision 的 iris-p1-background-lockscreen 从此处创建。构建 7 和主线工作树保持原状。设备读取 build8-p1-report.json 记录 631 帧、33 次缓存、两次 HTTP 200 和完成、一次无新帧、三次回复入队。构建 8 在新工作树重跑 32 项模拟器测试通过，见上级目录 p1-baseline.log。
- 核对上级目录 iris-build4/5/6-report.* 和 build7-latest-report.json。构建 4 后台边界后约 12 毫秒就没有回调。构建 5 后台约 9.24 秒收到并解码 52 帧，更新 7 次 JPEG。构建 6 后台约 35 秒收到并解码 246 帧，更新 32 次，旁路早已断开。构建 7 前台有 404 帧，旁路 403，零请求。已排除固定九秒上限的推断，无法从旧记录确定回调中断原因。构建 8 的请求链路有实机成功证据，暂不改动。
- 查阅 AGENTS、路线图、验收、P0 进度和上述参考项目记录。Meta DAT 1.2.0 e632f79 的 CHANGELOG 明确 raw 后台暂停、hvc1 可继续。MWDATCamera 接口支持选择编码。CameraAccess 的 VideoFrameDecoder 关闭硬件加速，后台录制期间暂停预览。Apple 的 playAndRecord 和 UIBackgroundModes 文档支持真实音频通话，现有配置已声明音频和配件用途。未发现持续时长保证。
- 本阶段仅更新本进度。下一步从手动开启时选择 HEVC，隔离回调、解码、缓存和委派的生命周期，在不改请求协议下独立验证 A 和 B。

### 采集和通话生命周期

- 复核 VisionClaw 3f39807 的 StreamSessionViewModel 和 AutoLoom 62e9222 的 VideoDecoder，分别采用 hvc1 与软件解码。现有 ChatGPTKeychain 使用首次解锁后本机可读的访问级别，无需降低安全设置。已将构建 8 源码、桥接二进制、签名应用及校验清单另存到上级 Build8Archive。
- 修改 VideoDecoder、StreamSessionViewModel、CameraControls、StreamSessionView、GlassifAIRealtimeSession 和 VisionDiagnostics。真机选择 hvc1、7 FPS，分辨率不变。串行软件解码，限制在途帧，后台只生成每秒最多一张 JPEG，前后台切换保留解码引用并隔离旧图。以回调时间计龄，后台限 3 秒。关镜或通话结束立即禁止接收并调用原有停止流程。未改请求体、认证、SSE、委派回传、音频策略和界面。
- 首轮原有 32 项模拟器测试通过。DAT 模拟设备用 raw。已确认 plant.mp4 包含 hvc1，可直接抽取压缩样本。下一步增加分段诊断、HEVC 样本回放、缓存及挂断测试，随后签名部署。实际锁屏持续性仍待真机验证。

### 模拟器回放与回归

- 本阶段修改 ForegroundVisionTests、VisionDiagnosticsTests，补充 VideoDecoder 在解码前拒绝重复 PTS、跨队列只读样本传递，清理 StreamSessionViewModel 不再使用的导入。GlassifAIRealtimeSession 检查实际数据通道是否打开，通道关闭或 ICE 终止时停止用镜。
- 上级目录 build9-simulator.log 和 build9-simulator-final.log 均为 35 项通过，零失败。原有 32 项含 DAT MockDeviceKit 前台 raw 和协议回放。新增 3 项覆盖真实 hvc1 压缩样本在模拟场景切换时连续解码、无预览更新的后台 JPEG、请求图片字节比对、模拟 SSE 与回复、解锁、关闭与挂断、无通话保护和过期。复测加入跨场景排队样本、重复 PTS 断言。扩展诊断测试验证分段统计和请求时间线。已排除应用必然依赖前台预览才可发图的假设。尚未验证真实锁屏、在线模型或可听语音。
- 另跑 scripts/check-ui.sh，语法通过，Linux 专用入口在 macOS 独立 swiftc 找不到 XCTest。旧 Phase 2 白名单在干净构建 8 上同样报超范围，未改校验脚本。已单独运行项目结构检查、相对 8f5972c 的文件卫生检查和 git diff --check，均通过。Build8Archive 的三项 SHA-256 校验通过。
- 下一步按构建号 9 签名安装，读回版本，收集同次通话的 10 秒、60 秒、5 分钟换物证据。

### 签名、安装与等待验收

- 构建 9 的 Debug 真机编译成功，codesign 深度严格验证通过。安装前比对 ios 源码差异与模拟器通过时一致。已安装到 Bowen 的 iPhone 17 Pro Max，通过 devicectl 独立读取 Iris 1.0（9），标识符 dev.bowen.glassifai.l838c2q2j4。证据在工作树上级 build9-device.log、build9-install.json、build9-verify.json。已排除仍安装旧版本的情况。原有蓝牙选项弃用警告保留，未调整音频。
- 本阶段补充 docs/IRIS_DEVICE_ACCEPTANCE.md 的构建 9 验收及 A、B 分段判读。完整差异在上级 iris-build9.diff。P1 修改保留在独立分支工作区，未提交或推送。
- 下一步由佩戴者执行同一通话锁屏换物，挂断后告知结果。在下次通话覆盖前从设备拉取 Library/Caches/iris-vision-diagnostics.json，核对后台帧时间戳、缓存、请求帧龄、模型完成与回复入队。仍不能从模拟器或安装成功判断真实 5 分钟持续性。若供帧中止，先对照手动停止、DAT 状态和解码记录，再决定是否做最小采集实验。

## Build 9 核心真机验收

P0 和 P1 核心真机验收已完成。Build 9 双向语音正常，手动开镜后正确识别亮屏物体。锁屏约 10 秒换物后仍能识别，随后数分钟内多次识别新物体。用户确认接受。

设备记录后台收帧及解码各 1,663 帧，缓存更新 220 次，最后收帧距进入后台约 241 秒。后台 6 次图片请求均返回 HTTP 200，分析完成与回复入队各 6 次，发图帧龄 43–636 毫秒。原始报告留存在本地。

下一轮先补两项本轮未单独测试的真机回归：解锁后换物验证预览和识别恢复，手动关镜后换物验证旧缓存失效及普通语音继续。

Build 8 本地稳定基线为 8f5972c，32 项模拟器测试通过，恢复备份位于本地 Build8Archive。Build 9 的 35 项模拟器测试通过，签名安装后读回 1.0（9）。验收源码与已测试的源码差异一致。两处 AGENTS.md 的效率规范一致。历史实验见开发路线图与进度记录。
