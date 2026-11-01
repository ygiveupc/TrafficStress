# 铁锅炖（HarmonyOS NEXT / 鸿蒙原生）

一款适配鸿蒙（HarmonyOS NEXT）的**原生手机端网络工具**（流量压测 + 网络测速 + 诊断），纯 ArkTS + ArkUI 开发，
不含任何 Android 兼容层，采用 Stage 模型、API 12 起步的通用写法，已在
**HarmonyOS 7.0（API 26）真机实测通过**。

当前版本：**1.4.0**

> ⚠️ **合规与风险声明（务必阅读）**
> - 本工具仅供**自有网络、自有设备**做性能与流量测试，**严禁对任何未授权的第三方服务器压测**，恶意压测涉嫌违法（DDoS），责任由使用者自行承担。
> - 该类工具**无法通过华为应用市场审核上架**，仅支持签名后本地 HAP 安装或私有分发。
> - APP 内流量统计为**应用内部请求统计值，仅供参考**，与运营商计费流量存在误差（不含协议头、重传开销，响应体可能被解压），**不能作为计费依据**。

## 功能清单

| 模块 | 能力 |
| --- | --- |
| 参数自定义 | 目标流量额度（MB，快捷档 100MB/500MB/1GB/2GB）、并发数（1~32）、可选限速（100KB/s~20MB/s）、压测源（预置 + 多源轮换 + 自定义）、最长运行时长（不限 / 1 / 5 / 15 / 30 分钟） |
| 任务控制 | 开始（流量风险确认 + **源预检**）/ 暂停（冻结计数）/ 继续（累计续跑）/ 停止（确认弹窗） |
| 数据监控 | 实时网速（默认 **200ms** 刷新，可切 100/200/500ms）、累计流量、额度进度、距自动停止倒计时、有效时长、峰值速率、成功/失败数、速率柱状图 |
| 运行保护 | 额度达到**自动停止**；时长到点**自动停止**；连续 8 次失败**熔断**；Wi-Fi ↔ 移动数据切换提示（可自动暂停）；**切后台自动暂停**；网络异常不闪退 |
| 网络测速 | 三段式测速（延迟 / 下载 / 上传），6 并发下载、爬坡期不计入，输出 Mbps 与宽带档位评级 |
| 网络工具箱 | TCP Ping（最小/平均/最大时延 + 丢包率）、端口探测（telnet 等价）、DNS 解析、HTTP 探测（状态码/耗时/大小） |
| 记录 | 本地持久化；点击查看完整详情，一键复制导出 |
| 网络信息 | 当前出口 IP、归属地、运营商，网络切换自动刷新 |
| 界面 | 鸿蒙原生浅色风格，卡片式布局，底部三页签：首页做概览，工具箱是功能宫格（压测/测速/诊断各自独立页面），**零三方依赖** |

## 工程结构

```
TrafficStress/
├── AppScope/                          # 应用级配置（bundleName、图标、应用名）
├── entry/src/main/
│   ├── module.json5                   # 权限：INTERNET、GET_NETWORK_INFO
│   └── ets/
│       ├── entryability/EntryAbility.ets   # 生命周期：onBackground 自动暂停
│       ├── pages/
│       │   ├── Index.ets              # 主界面（参数/监控/记录/控制条）
│       │   └── Tools.ets              # 网络工具箱
│       ├── model/
│       │   ├── StressTypes.ets        # 枚举、配置/快照/记录模型、格式化工具
│       │   └── Theme.ets              # 主题色（主页与工具页共用）
│       └── service/
│           ├── StressEngine.ets       # 压测引擎（并发池/额度/限速/熔断/多源/预检）
│           ├── NetWatcher.ets         # Wi-Fi/移动数据切换监听
│           ├── NetTools.ets           # 网络诊断（TCP 探测/DNS/HTTP）
│           └── RecordStore.ets        # 压测记录持久化
├── docs/
│   ├── ARCHITECTURE.md                # 架构与关键设计决策
│   ├── DEVELOPMENT.md                 # 开发环境、构建、调试、排错
│   └── ROADMAP.md                     # 路线图与技术债
├── scripts/
│   ├── build.ps1                      # 一键构建（含签名）
│   └── install.ps1                    # 一键安装/启动/看日志
├── CHANGELOG.md
├── build-profile.example.json5        # 无签名信息的配置模板
├── tools/gen_icon.py                  # 图标生成脚本（纯 Python，可复现）
└── README.md
```

## 编译与安装

**推荐用脚本**（自动处理 JBR / SDK / hvigor 环境）：

```powershell
.\scripts\build.ps1      # 构建
.\scripts\install.ps1    # 安装并启动
```

**手动方式**：

1. 用 **DevEco Studio 5.0 及以上** 打开 `TrafficStress` 目录，等待 hvigor 同步完成；
2. 连接鸿蒙真机，`File → Project Structure → Signing Configs` 勾选
   *Automatically generate signature*（需登录华为账号）；
3. 点击 Run 运行，或产出 `entry/build/default/outputs/default/entry-default-signed.hap`；
4. 本地安装：`hdc install entry-default-signed.hap`。

> 首次在不同电脑上构建时，先把 `build-profile.example.json5` 复制为 `build-profile.json5`
> （仓库里故意不提交本地签名配置，避免密钥密码泄露）。

### 关于「鸿蒙 7」适配说明

工程按 API 12（HarmonyOS NEXT 5.0）为兼容基线，全部使用 API 12 即有的稳定接口
（`@kit.NetworkKit`、`@kit.ArkData`、`@kit.AbilityKit`），在鸿蒙 6 / 7 上向后兼容直接运行。
已在 HarmonyOS 7.0.0.109 / API 26 的 Mate 60 RS 上完成真机验证。

## 关键设计说明

- **并发模型**：压测是 I/O 密集型，采用「异步 HTTP 请求并发池」而非真实多线程，
  单线程事件循环即可打满下行带宽，天然规避线程爆炸、CPU 满载与发烫。
- **流式采样**：字节数通过 `requestInStream` 的 `dataReceive` **逐块累加**，
  速率按最近 1.5s 滑动窗口计算，与 UI 刷新频率解耦——刷新越快只是更跟手，读数不会 0 与峰值横跳。
  额度也是边下边判，达到即掐断连接（实测 100MB 额度停在 100.01MB）。
- **单请求 16MB**：4MB 分片时 TCP 还在慢启动阶段请求就结束了，实测同源 4MB 分片仅 8MB/s、
  连续下载可达 68MB/s。加大分片后 8 并发能跑满线路。
- **源预检 + 反爬识别**：镜像站被高频访问后会返回 HTTP 200 + 几百字节的「Verifying your browser」
  验证页。开始前用 64KB 小请求预检，运行中识别「响应 < 8KB 且以 `<` 开头」，命中即判失败并熔断。
- **多源轮换**：单次任务在多个预置源间轮换请求，把压力分摊到不同站点，避免单站触发风控。
- **限速实现**：按「已消耗字节 vs 理论允许字节（限速 × 有效时长）」的差值节流。
- **流量统计口径**：统计 HTTP **响应体字节数**，不含协议头、TCP/IP 开销与重传；
  HTTPS 响应如被 CDN 压缩，统计的是解压后大小——与运营商计费存在误差，界面已标注。
- **后台策略**：遵循鸿蒙后台管控，**不申请长时任务、不强行保活**；
  `EntryAbility.onBackground()` 直接暂停引擎，回前台后可手动继续。

更详细的设计取舍见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 预置压测源

| 名称 | 地址 | 说明 |
| --- | --- | --- |
| **CERNET 镜像（推荐）** | `https://mirrors.cernet.edu.cn/ubuntu-releases/.../ubuntu-26.04.1-live-server-amd64.iso` | 教育网统一入口，**302 自动就近调度**到最近节点；实测 68 MB/s |
| 多源混合 | 在以上预置源间轮换 | 分摊单站压力，避免触发镜像站风控 |
| Cloudflare | `https://speed.cloudflare.com/__down?bytes=16777216` | 官方测速端点，国内线路较慢但稳定 |
| 网易镜像 | `https://mirrors.163.com/ubuntu-releases/.../ubuntu-26.04.1-live-server-amd64.iso` | 公共镜像站大文件，速度中等 |
| 自定义 | 用户输入 | **仅限自有或已获授权的服务器** |

> **已淘汰的源**（实测结论）：
> - 中科大：高频访问后返回 873 字节反爬验证页（HTTP 200 + HTML），App 无法执行 JS 通过校验
> - 阿里云：302 跳转到 http 明文地址，被系统拦截
> - 华为云：WAF 指纹拦截 HTTP 418，换浏览器 UA 也无效
> - OVH / Hetzner / Tele2 / Linode：国内基本超时
> - 清华 TUNA / 北外 BFSU：当前网络下连接不通
>
> 镜像站是公益服务，请控制额度、不要长时间反复拉取。大型压测请改用自有服务器。

## 常见问题

- **Q：为什么速度只有几 KB？**
  A：多半是该源返回了反爬验证页。新版本会预检拦截并在界面提示「该源返回了网页而非文件」，
  换一个源或选「多源混合」即可。
- **Q：为什么统计速度和测速软件对不上？**
  A：口径不同（只统计响应体，不含协议开销；HTTPS 解压、缓存命中都会影响数值），
  统计值仅用于额度控制，不作计费依据。
- **Q：切后台为什么自动暂停？**
  A：鸿蒙对普通应用后台活动管控严格，强行保活易被系统冻结且违反平台规范。
- **Q：Ping 为什么和系统 ping 不一样？**
  A：鸿蒙不向普通应用开放 ICMP，工具箱里的 Ping 是 TCP 建连耗时，数值通常略高于 ICMP 往返时延。
- **Q：能压测任意网址吗？**
  A：不能。只允许公开测速节点或你拥有/已获授权的服务器，否则涉嫌违法。

## 参与开发

开发环境、构建调试、排错手册见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)；
后续计划见 [docs/ROADMAP.md](docs/ROADMAP.md)；版本变更见 [CHANGELOG.md](CHANGELOG.md)。
