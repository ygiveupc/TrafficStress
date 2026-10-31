# 流量压测（HarmonyOS NEXT / 鸿蒙原生）

一款适配鸿蒙（HarmonyOS NEXT）的**原生手机端流量压测工具**，纯 ArkTS + ArkUI 开发，
不含任何 Android 兼容层，采用 Stage 模型、API 12 起步的通用写法，可直接运行于
HarmonyOS 5 / 6 / 7（鸿蒙 7）真机。

> ⚠️ **合规与风险声明（务必阅读）**
> - 本工具仅供**自有网络、自有设备**做性能与流量测试，**严禁对任何未授权的第三方服务器压测**，恶意压测涉嫌违法（DDoS），责任由使用者自行承担。
> - 该类工具**无法通过华为应用市场审核上架**，仅支持签名后本地 HAP 安装或私有分发。
> - APP 内流量统计为**应用内部请求统计值，仅供参考**，与运营商计费流量存在误差（不含协议头、重传开销，响应体可能被解压），**不能作为计费依据**。

## 功能清单

| 模块 | 能力 |
| --- | --- |
| 参数自定义 | 目标流量额度（MB，支持快捷档位 100MB/500MB/1GB/2GB）、并发请求数（1~32，系统硬上限）、可选限速（100KB/s~20MB/s）、压测源（预置公开测速节点 + 自定义地址） |
| 任务控制 | 开始（带流量风险确认弹窗）/ 暂停（冻结计数）/ 继续（累计续跑）/ 停止（确认弹窗） |
| 数据监控 | 实时网速（默认 **200ms** 刷新，可切 100/200/500ms）、累计已消耗流量、额度进度条、有效时长、峰值速率、成功/失败数、速率柱状图（时间窗随刷新率自适应） |
| 运行保护 | 达到额度**自动停止**；连续 8 次请求失败**熔断停止**；Wi-Fi ↔ 移动数据切换提示（可配置自动暂停）；**切后台自动暂停**（不强行保活）；无网络/超时/SSL 异常捕获，不闪退 |
| 界面 | 鸿蒙原生浅色风格，卡片式布局，轻量无依赖 |

## 工程结构

```
TrafficStress/
├── AppScope/                          # 应用级配置（bundleName、图标、应用名）
├── entry/src/main/
│   ├── module.json5                   # 权限声明：INTERNET、GET_NETWORK_INFO
│   └── ets/
│       ├── entryability/
│       │   └── EntryAbility.ets       # 生命周期：onBackground 自动暂停压测
│       ├── pages/
│       │   └── Index.ets              # 主界面（参数/监控/记录/合规提示/控制条）
│       ├── model/
│       │   └── StressTypes.ets        # 枚举、配置/快照/记录模型、格式化工具
│       └── service/
│           ├── StressEngine.ets       # 压测引擎（并发池/额度保护/限速/熔断/采样）
│           ├── NetWatcher.ets         # Wi-Fi/移动数据切换监听
│           └── RecordStore.ets        # 压测记录持久化（用户首选项）
├── build-profile.json5                # compatibleSdkVersion: 5.0.0(12)
├── tools/gen_icon.py                  # 图标生成脚本（纯 Python，可复现）
└── README.md
```

## 编译与安装

1. 用 **DevEco Studio 5.0 及以上** 打开 `TrafficStress` 目录，等待 hvigor 同步完成；
2. 连接鸿蒙真机（或启动模拟器），File → Project Structure → Signing Configs 勾选
   *Automatically generate signature*（自动签名需要登录华为账号）；
3. 直接点击 Run 运行，或在 `entry/build/default/outputs/default/` 产出
   `entry-default-signed.hap`；
4. 本地安装（私有分发）：
   ```bash
   hdc install entry-default-signed.hap
   ```

### 关于「鸿蒙 7」适配说明

工程按 API 12（HarmonyOS NEXT 5.0）为兼容基线，全部使用 API 12 即有的稳定接口
（`@kit.NetworkKit`、`@kit.ArkData`、`@kit.AbilityKit`），在鸿蒙 6 / 7 上向后兼容直接运行。
若你的 DevEco 只装了更高版本 SDK，把根目录 `build-profile.json5` 中
`compatibleSdkVersion` 改为对应值即可，代码无需改动。

## 关键设计说明

- **并发模型**：压测是 I/O 密集型任务，采用「异步 HTTP 请求并发池」而非真实多线程：
  单线程事件循环即可打满下行带宽，同时天然规避线程爆炸、CPU 满载与发烫；
  并发数即同时在途的 HTTP 请求数，硬上限 32。
- **额度保护**：引擎每完成一次请求累加响应体字节，`totalBytes >= quotaBytes` 立即
  `finish(StopReason.QUOTA)` 自动停止，防止超额消耗套餐产生话费。
- **限速实现**：按「已消耗字节 vs 理论允许字节（限速 × 有效时长）」的差值节流，
  消耗超前则等待，实现简单且误差可控。
- **刷新率与平滑**：UI 刷新间隔可调（100 / 200 / 500ms，默认 200ms）。字节数通过
  `requestInStream` 的 `dataReceive` 流式回调**边下边计数**，速率按「最近 1.5s 滑动窗口」
  计算——刷新越快只是越跟手，读数不会出现 0 与峰值反复横跳。速率曲线渲染 40 根柱子，
  时间跨度随刷新率自适应（100ms→4 秒，200ms→8 秒，500ms→20 秒），并在曲线下方标注。
- **吞吐优化**：每个并发 worker 复用一个 `HttpRequest`（keep-alive 连接复用），
  避免小分片高并发时反复 TCP/TLS 握手拖垮速度；停止/暂停/超额时统一销毁在途请求。
- **流量统计口径**：统计 HTTP **响应体字节数**（`ArrayBuffer.byteLength`），
  不含请求头/响应头、TCP/IP 协议开销与重传，且 HTTPS 响应体如被 CDN 压缩，
  统计的是解压后大小——因此与运营商计费存在误差，界面已标注声明。
- **后台策略**：遵循鸿蒙后台管控规范，**不申请长时任务、不强行保活**；
  `EntryAbility.onBackground()` 中直接暂停引擎，回前台后用户可手动继续。

## 预置压测源

| 名称 | 地址 | 说明 |
| --- | --- | --- |
| Cloudflare（推荐） | `https://speed.cloudflare.com/__down?bytes=4194304` | 官方测速端点，单次 4MB，国内外均可用 |
| 中科大镜像 | `https://mirrors.ustc.edu.cn/ubuntu-releases/26.04.1/ubuntu-26.04.1-live-server-amd64.iso` | **实测最快**：教育网 CDN，峰值 40MB/s+ |
| 网易镜像 | `https://mirrors.163.com/ubuntu-releases/26.04.1/ubuntu-26.04.1-live-server-amd64.iso` | 公共镜像站大文件，国内速度快 |
| 自定义 | 用户输入 | **仅限自有或已获授权的服务器** |

> 已实测淘汰的源：OVH / Hetzner（国内基本超时）、阿里云镜像（302 跳转到 http 明文被系统拦截）、
> 华为云镜像（WAF 指纹拦截 HTTP 418，换浏览器 UA 也无效）。
> 引擎已带浏览器 UA 头；国内镜像为大文件（ISO）下载，靠流式计数 + 额度刹车控制用量，
> 请控制额度、不要长时间反复拉取，避免给镜像站造成无谓压力。

## 常见问题

- **Q：为什么统计速度和测速软件对不上？**
  A：统计口径不同（本工具统计应用内响应体字节，不含协议开销；且 HTTPS 解压、
  缓存命中都会影响数值），本工具的统计值仅用于额度控制，不作计费依据。
- **Q：切后台为什么自动暂停？**
  A：鸿蒙对普通应用后台活动管控严格，强行保活易被系统冻结且违反平台规范；
  如确需后台运行，请自行按规范申请 `continuousTask` 长时任务（需向用户说明用途）。
- **Q：能压测任意网址吗？**
  A：不能。只允许公开测速节点或你拥有/已获书面授权的服务器，否则涉嫌违法。
