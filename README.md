# 万维工坊（HarmonyOS NEXT / 鸿蒙原生）

一款适配鸿蒙（HarmonyOS NEXT）的**原生手机端网络工具箱**——「万维工坊」，坊里收着
**流量压测 / 网络测速 / 网络深度诊断 / 网络信号 / 网络电台 / 局域网资产发现 / 路由器监控 / DNS 查询 / HTTP 标头检查 / IP 档案 / IPv6 检测** 十一个小工具。
纯 ArkTS + ArkUI 开发，不含任何 Android 兼容层，采用 Stage 模型、API 12 起步的通用写法，
已在 **HarmonyOS 7.0（API 26）真机实测通过**。

当前版本：**2.0.0**

> ⚠️ **合规与风险声明（务必阅读）**
> - 本工具仅供**自有网络、自有设备**做性能与流量测试，**严禁对任何未授权的第三方服务器压测**，恶意压测涉嫌违法（DDoS），责任由使用者自行承担。
> - **局域网扫描仅限自己或已获授权的网络**，不跨网段、不端口轰炸、不做口令尝试。
> - 该类工具**无法通过华为应用市场审核上架**，仅支持签名后本地 HAP 安装或私有分发。
> - APP 内流量统计为**应用内部请求统计值，仅供参考**，与运营商计费流量存在误差（不含协议头、重传开销，响应体可能被解压），**不能作为计费依据**。
> - 网络电台是持续拉流，**按流量计费**，建议在 Wi-Fi 下收听；只播放公开音频流，不提供 FM 发射（硬件/系统无此能力）。

## 功能清单

| 模块 | 能力 |
| --- | --- |
| 参数自定义 | 目标流量额度（MB，快捷档 100MB/500MB/1GB/2GB）、并发数（1~32）、可选限速（100KB/s~20MB/s）、压测源（预置 + 多源轮换 + 自定义）、最长运行时长（不限 / 1 / 5 / 15 / 30 分钟） |
| 任务控制 | 开始（流量风险确认 + **源预检**）/ 暂停（冻结计数）/ 继续（累计续跑）/ 停止（确认弹窗） |
| 数据监控 | 实时网速（默认 **200ms** 刷新，可切 100/200/500ms）、累计流量、额度进度、距自动停止倒计时、有效时长、峰值速率、成功/失败数、速率柱状图 |
| 运行保护 | 额度达到**自动停止**；时长到点**自动停止**；连续 8 次失败**熔断**；Wi-Fi ↔ 移动数据切换提示（可自动暂停）；**切后台自动暂停**；网络异常不闪退 |
| 网络测速 | 三段式测速（延迟 / 下载 / 上传），6 并发下载、爬坡期不计入，输出 Mbps 与宽带档位评级 |
| 网络深度诊断 | 六阶段一键体检：本机链路（IP/网关/DNS/MTU）、三域名 DNS 并发解析、6 次 TCP 握手（最小/均值/最大/抖动/丢包 + 柱状采样）、三站点 HTTPS 可达、网关探活、目标端口组；综合评分 + 可操作建议 + 最近 10 次历史 |
| 网络信号 | Wi-Fi / 移动网络的信号强度与链路详情：信号格 + dBm 质量 + 走势、接口/带宽/MTU/IP/网关/DNS/代理、网络能力、Wi-Fi 详情（频段/信道/速率/标准）、蜂窝双卡、附近热点 Top10 + 信道拥挤度、公网出口 IP/归属地/运营商；2.5 秒轮询 |
| 网络电台 | AVPlayer 拉流播放 HLS（.m3u8）/ MP3 / AAC；预置央广中国之声、经济之声与 Radio Paradise，可自定义增删电台、记忆音量；离开页面自动停止 |
| 局域网资产发现 | 扫本机 /24（254 地址）：快速/标准/深度三档端口策略、16/32/64 并发可选、可手填网段；TCP 握手判活 + 多次 RTT 抖动 + Web 指纹（Server 头/标题猜品牌）+ 开放端口服务名；与上次扫描对比新增/消失设备、设备分布图、自定义备注、报告导出 |
| 路由器监控 | 盯住网关：健康度环形仪表与呼吸灯、TCP 握手延迟实时柱状走势、延迟/抖动/丢包统计、掉线/恢复事件时间线；并深度读取路由器——管理页指纹猜品牌（Server 头/标题）、Wi-Fi 链路（SSID / 路由器 MAC / 信道 / 频段 / 协商速率 / 信号 dBm）、18 个服务端口指纹、公网出口 IP 与运营商；2/3/5 秒采样可切，可手动刷新，数据本地留存 |
| DNS 查询 | DNS over HTTPS 向 Google / Cloudflare / 阿里三家并发查询，支持 A / AAAA / CNAME / MX / TXT / NS，展示解析 IP、TTL 与耗时，交叉验证本机 DNS |
| HTTP 标头检查 | 读取站点响应头明细，对 HSTS / CSP / X-Content-Type-Options / X-Frame-Options / Referrer-Policy / Permissions-Policy 六项安全头打分，给出状态码/耗时/正文大小 |
| IP 档案 | 公网出口 IP、国家/省/市、运营商与 ASN、时区；本机地址/DNS/代理；隐私提示与隐私分；双数据源自动兜底 |
| IPv6 检测 | 本机 IPv6 地址、AAAA 解析、严格 IPv6 出口探测三段式检测，给出端到端结论与排障建议 |
| 记录 | 本地持久化；点击查看完整详情，一键复制导出 |
| 网络信息 | 当前出口 IP、归属地、运营商，网络切换自动刷新 |
| 界面 | 鸿蒙原生浅色风格，卡片式布局，底部三页签：首页概览 + 4 个快捷入口，工具箱是 11 宫格（每个工具独立页面），「我的」页是应用中心（工具清单 + 压测/测速记录分段），**零三方依赖** |

## 工程结构

```
TrafficStress/
├── AppScope/                          # 应用级配置（bundleName、图标、应用名）
├── entry/src/main/
│   ├── module.json5                   # 权限：INTERNET、GET_NETWORK_INFO、GET_WIFI_INFO
│   └── ets/
│       ├── entryability/EntryAbility.ets   # 生命周期：onBackground 自动暂停
│       ├── pages/
│       │   ├── Main.ets               # 三页签容器（首页/工具箱/我的）
│       │   ├── Home.ets              # 首页概览 + 快捷入口 + 最近记录
│       │   ├── Toolbox.ets           # 工具箱 11 宫格（读 model/Tools.ets）
│       │   ├── Mine.ets              # 应用中心（工具清单 + 记录分段）
│       │   ├── Index.ets             # 流量压测（参数/监控/记录/控制条）
│       │   ├── SpeedTest.ets         # 网络测速（指针仪表盘）
│       │   ├── DiagCenter.ets        # 深度诊断视图（六阶段评分）
│       │   ├── Advanced.ets          # DNS/标头/IP/IPv6 四个新工具视图
│       │   ├── Signal.ets            # 网络信号视图
│       │   ├── Radio.ets             # 网络电台视图
│       │   ├── Lan.ets               # 局域网资产发现视图
│       │   └── Router.ets            # 路由器监控视图（深色仪表 Hero）
│       ├── components/                # 复用组件（信号格/信息行/仪表盘/记录卡等）
│       ├── model/
│       │   ├── Tools.ets             # 统一工具清单（名称/路由/图标/配色，一处维护）
│       │   ├── StressTypes.ets       # 枚举、配置/快照/记录模型、格式化工具
│       │   └── Theme.ets             # 主题色（全局共用）
│       └── service/
│           ├── StressEngine.ets      # 压测引擎（并发池/额度/限速/熔断/多源/预检）
│           ├── SpeedTester.ets       # 测速引擎
│           ├── NetWatcher.ets        # Wi-Fi/移动数据切换监听
│           ├── NetTools.ets          # 网络诊断（TCP 探测/DNS/HTTP）
│           ├── NetInfo.ets           # 五层网络信息采集（连接/能力/Wi-Fi/蜂窝/出口）
│           ├── IpInfo.ets            # 公网出口 IP 与归属地查询
│           ├── Radio.ets             # AVPlayer 电台播放封装
│           ├── RadioStore.ets        # 自定义电台与音量持久化
│           ├── DiagEngine.ets        # 六阶段体检引擎（评分/抖动/丢包/建议）
│           ├── DiagStore.ets         # 体检历史持久化
│           ├── AdvancedNet.ets       # DoH 查询/标头检查/IP 档案/IPv6 检测
│           ├── LanScan.ets           # 资产发现（三档配置/RTT/指纹/变化对比）
│           ├── LanStore.ets          # 扫描记忆与设备别名持久化
│           ├── RouterMonitor.ets     # 网关快采样：探测/延迟统计/健康度/事件持久化
│           ├── RouterInfo.ets        # 路由器深度信息：管理页指纹/Wi-Fi 链路/扩展端口/公网出口
│           ├── RecordStore.ets       # 压测记录持久化
│           └── SpeedStore.ets        # 测速记录持久化
├── docs/
│   ├── ARCHITECTURE.md                # 架构与关键设计决策
│   ├── DEVELOPMENT.md                 # 开发环境、构建、调试、排错
│   └── ROADMAP.md                     # 路线图与技术债
├── scripts/
│   ├── build.ps1                      # 一键构建（含签名）
│   ├── install.ps1                    # 一键安装/启动/看日志
│   └── run-emulator.ps1               # 一键启动模拟器
├── CHANGELOG.md
├── build-profile.example.json5        # 无签名信息的配置模板
├── tools/gen_icon.py / make_icon.py   # 图标生成脚本（纯 Python，可复现）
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
- **Q：为什么局域网扫描一台都没扫到？**
  A：判活靠 TCP 握手（80/443/53），设备在线但没开这些端口就扫不到；访客 Wi-Fi 的**网络隔离**、设备休眠也会导致 0 台。模拟器走 NAT 虚拟网段通常也是 0 台，属正常。
- **Q：电台为什么连不上 / 一直在「连接中」？**
  A：央广是 http 明文 HLS 流，个别系统版本会拦；也可能电台换地址或停播。换一个台，或在「自定义电台」里贴一个以 https:// 开头的音频流地址。
- **Q：能把手机音频用 FM 发射出去吗？**
  A：不能。手机没有 FM 发射硬件，HarmonyOS SDK 也没有任何 FM 发射 API，应用层做不到。要收音机收听请买蓝牙 FM 发射器；本工具只做网络电台**播放**。
- **Q：路由器监控能看到路由器的 CPU / 内存 / 在线设备数吗？**
  A：不能。这些要登录路由器后台或设备支持 SNMP 才有。本工具能读的是：网关在不在线、TCP 握手延迟、管理页品牌指纹（Server 头/标题），以及你连着的 Wi-Fi 链路（路由器 MAC / 信道 / 速率 / 信号）、18 个服务端口、公网出口与运营商。延迟不是 ICMP ping（鸿蒙不开放 raw socket）。HTTPS 管理或需登录的路由器读不到品牌，属正常。模拟器走 NAT 虚拟网段时 Wi-Fi 链路为空、网关行为与真机不同，真机连 Wi-Fi 后即可看到真实数据。
- **Q：能压测任意网址吗？**
  A：不能。只允许公开测速节点或你拥有/已获授权的服务器，否则涉嫌违法。

## 参与开发

开发环境、构建调试、排错手册见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)；
后续计划见 [docs/ROADMAP.md](docs/ROADMAP.md)；版本变更见 [CHANGELOG.md](CHANGELOG.md)。
