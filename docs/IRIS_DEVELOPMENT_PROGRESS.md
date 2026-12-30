# Iris 开发进度

## P0 前台视觉恢复对照 · 构建 8

- **已确认**。当前独立工作树为 feature/iris-foreground-vision-recovery，基于 28c4436。用于恢复的构建 3 快照在上一级 Iris 构建目录的 MainDiagnosticsSource.ldZ8K0，签名构建参数在 main-diagnostics-device.log，用户通过记录见路线图 §16。构建 4 报告 iris-build4-report.MgmKWF/report.json 记录前台识图完成一次，用时 3.652 秒。构建 7 的 build7-latest-report.json 记录 404 帧、55 张入缓存 JPEG、旁路 HTTP 403、零视觉请求。
- **当前假设**。前台恢复对照可区分较早链路今天是否仍可工作。构建 3 到 7 的 OAuth Swift 实现及 Rust 桥源码没有相应变化，403 的具体服务端原因待确认。构建 7 收到有效 JPEG，因此单独更改编码参数无法解释那次零视觉请求。设备此次读取确认安装前版本为 7。
- **实际修改**。恢复构建 3 的相机采集、视觉委派、图片请求及结果回传。加入 HTTP 状态和回传入队诊断、模拟器事件回放测试。原锁屏实验工作树和 phase2 工作树独立保留。当前本地仓库与远端分支列表未找到 IRIS_HANDOFF.md、IRIS_VISION_RESEARCH.md、IRIS_BUILD_HISTORY.md 或单独的归档分支，以上述快照、Git 及现存两份 Iris 文档补足对照。
- **参考代码**。GlassifAI 591b280 走 24 FPS，从眼镜缓冲编码 JPEG，再按需发图。AutoLoom 62e9222 使用 JPEG data URL，并按任务选择真实帧。Meta CameraAccess 0b53e63 用 HEVC 24 FPS 和独立解码。VisionClaw 3f39807 向 LiveKit 发布真实视频轨道，并保留后台媒体轨道。Iris 当前的按需图像请求链路与该轨道机制不同。
- **模拟器**。32 项全部通过。新增测试通过 DAT mock 播放视频，用生产相机绑定接收 JPEG，回放普通交流及视觉委派，检查真实请求体的 JPEG 与问题、解析模拟 SSE、核对同一委派收到答案，关相机后无第二笔图像请求。WebRTC 双向音频、账户实时服务与物理眼镜由真机验证。
- **装机**。使用同一工作树完成签名构建并通过 codesign 校验。设备安装后读回 Iris 1.0（8）。构建和设备回执在上一级 Iris 构建目录的 build8-device.log、build8-install.json 和 build8-verify.json。
- **当前唯一下一步**。在 iPhone 的构建 8 执行亮屏换物验收，挂断后核对旁路、发图及回答记录。
