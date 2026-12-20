# Development Suspension Notice / 开发暂停声明

**Project:** ComputeRoutingNetwork (CRN)  
**Date:** 2026-12-16  
**Status:** Temporarily suspended / 暂停开发  
**Last confirmed hardware-tested milestone:** v0.1-alpha.3.19

---

## English

### Scope

ComputeRoutingNetwork (CRN) is an experimental compute-routing architecture and bare-metal runtime project aimed at heterogeneous distributed computing. The hardware bring-up path includes UEFI boot, direct ELF runtime execution, CRN-owned paging and hardware initialization on the project's own test equipment, including an NVIDIA RTX 3060 Laptop GPU (GA106M).

### Suspension reason

Development was interrupted during the transition from **alpha.3.19** to **alpha.3.20** after repeated cybersecurity safety interventions in the AI-assisted development environment.

The interruption occurred while working on the project's own hardware and bare-metal GPU initialization path. A fresh conversation explicitly restated the scope as own-hardware runtime/firmware bring-up and driver engineering, excluding remote systems, third-party devices, exploitation, permission acquisition and unauthorized targets. Development was nevertheless blocked again.

The suspension therefore records a limitation of the development environment at that point in time, rather than a demonstrated technical dead end in CRN.

### Incident sequence

1. **alpha.3.19 reached the last confirmed hardware-tested state.** The development session recorded successful preparation-state results including `PREP STATUS=FF / REASON=0`, the expected FRTS/WPR layout, and acceptance of `SIG OFFSET=0x300` during staging. The next planned step was alpha.3.20: continuing the real FWSEC/Falcon initialization path.

2. **The original development session was interrupted.** After the assistant stated that alpha.3.20 material had been recovered/reviewed and that it was proceeding to the next implementation step, the session produced an explicit cybersecurity block instead of the requested development work.

3. **A new session explicitly clarified the project boundary.** The user stated that the task concerned their own hardware, bare-metal runtime/firmware bring-up, GPU device initialization and driver engineering, specifically UEFI/ELF/PCIe/MMIO/NVIDIA GA10x initialization. The scope explicitly excluded remote systems, third-party devices, exploitation, permission acquisition and unauthorized targets. The assistant acknowledged this scope and began the recovery plan, but the development path was blocked again.

### Evidence

Two screenshots constitute the evidence set for this incident record:

| Evidence | File | Description |
| --- | --- | --- |
| 01 | [`image(20261215-183530).webp`](evidence/2026-12-16/image(20261215-183530).webp) | Original alpha.3.19 → alpha.3.20 development session, including the last confirmed hardware result and subsequent block. |
| 02 | [`image(20261215-192433).webp`](evidence/2026-12-16/image(20261215-192433).webp) | New session explicitly clarifying the own-hardware / non-remote / non-exploitation scope, followed by the repeated block. |

### Project state

- **alpha.3.19** remains the last confirmed hardware-tested milestone.
- **alpha.3.20 is not represented as completed or hardware validated.**
- Existing alpha.3.19 source and documentation are retained as the restart point.
- The project is **suspended, not abandoned**.

Development can resume from alpha.3.19 when a suitable development environment is available.

---

## 简体中文

### 项目范围

ComputeRoutingNetwork（CRN）是一个面向异构分布式计算的实验性算力路由架构与裸机运行时项目。其硬件 bring-up 路线包括 UEFI 启动、直接 ELF 运行时、CRN 自有页表以及在项目自有测试设备上的硬件初始化，其中包括 NVIDIA RTX 3060 Laptop GPU（GA106M）。

### 暂停原因

项目在从 **alpha.3.19** 向 **alpha.3.20** 推进期间，由于 AI 辅助开发环境反复触发网络安全安全干预，开发链路被中断。

中断发生时，正在处理的是项目自有硬件上的裸机 GPU 初始化路线。随后开启的新对话已经明确声明：任务属于自有硬件的 bare-metal runtime / firmware bring-up 与 GPU 驱动工程，并明确排除远程系统、第三方设备、漏洞利用、权限获取以及任何未经授权的目标；但开发仍再次被阻断。

因此，本次暂停记录的是当时开发环境的限制，而不是 CRN 已被证明存在技术死路。

### 事件经过

1. **alpha.3.19 达到最后一个已确认的真机测试状态。** 当时的开发记录显示准备阶段得到 `PREP STATUS=FF / REASON=0`，FRTS/WPR 布局符合预期，并在 staging 阶段接受了 `SIG OFFSET=0x300`。下一步原计划进入 alpha.3.20，继续真实 FWSEC/Falcon 初始化路线。

2. **原开发对话被中断。** 在助手表示已经恢复/复核 alpha.3.20 相关内容并准备继续下一实现步骤之后，对话出现明确的网络安全阻断，而没有继续执行所请求的开发工作。

3. **新对话再次明确项目边界。** 用户明确说明任务仅涉及自有硬件、裸机运行时/固件 bring-up、GPU 设备初始化与驱动工程，具体包括 UEFI / ELF / PCIe / MMIO / NVIDIA GA10x 初始化；同时明确排除远程系统、第三方设备、漏洞利用、权限获取以及未经授权的目标。助手确认理解该范围并开始恢复计划，但开发链路再次被阻断。

### 证据

本事件记录仅包含两张证据截图：

| 证据 | 文件 | 内容 |
| --- | --- | --- |
| 01 | [`image(20261215-183530).webp`](evidence/2026-12-16/image(20261215-183530).webp) | 原 alpha.3.19 → alpha.3.20 开发对话，包含最后确认的真机结果以及随后发生的阻断。 |
| 02 | [`image(20261215-192433).webp`](evidence/2026-12-16/image(20261215-192433).webp) | 新对话明确自有硬件、非远程、非漏洞利用范围后，再次发生阻断。 |

### 当前项目状态

- **alpha.3.19** 是最后一个已确认完成真机测试的里程碑。
- **alpha.3.20 不视为已完成，也不视为已经过真机验证。**
- 现有 alpha.3.19 源码与文档作为未来恢复开发的起点保留。
- 项目是**暂停开发，而非放弃**。

当具备合适的开发环境后，可以从 alpha.3.19 继续推进。
