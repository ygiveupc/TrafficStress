# 架构说明

## 技术栈

| 项 | 选型 |
| --- | --- |
| 语言 | ArkTS（TypeScript 超集，纯原生，无 Android 兼容层） |
| UI 框架 | ArkUI 声明式 UI |
| 最低兼容 | HarmonyOS 5.0（API 12），已在 HarmonyOS 7.0（API 26）实机验证 |
| 构建 | hvigor + DevEco Studio |
| 三方依赖 | **无**，全部使用系统 Kit |

## 目录结构

```
TrafficStress/
├── AppScope/                    应用级配置与图标
├── entry/src/main/
│   ├── ets/
│   │   ├── entryability/        UIAbility 生命周期（切后台自动暂停）
│   │   ├── model/
│   │   │   ├── StressTypes.ets  数据模型、枚举、格式化工具、常量
│   │   │   └── Theme.ets        主题色（主页与工具页共用）
│   │   ├── pages/
│   │   │   ├── Index.ets        主页面（参数 / 监控 / 记录 / 控制）
│   │   │   └── Tools.ets        网络工具箱
│   │   └── service/
│   │       ├── StressEngine.ets 压测引擎（并发池、采样、额度、多源、预检）
│   │       ├── NetWatcher.ets   网络状态监听
│   │       ├── NetTools.ets     网络诊断（TCP 探测 / DNS / HTTP）
│   │       └── RecordStore.ets  压测记录持久化
│   └── resources/               字符串、颜色、页面路由、图标
├── docs/                        架构、路线图、开发指南
├── scripts/                     一键构建 / 安装脚本
└── tools/                       图标生成脚本
```

## 模块职责

### StressEngine（核心）

单例，全局唯一压测状态机。对外只暴露 `start / pause / resume / stop / probe / snapshot`。

内部结构：

```
start(cfg)
  ├── startTick()        每 refreshMs 推送一次快照给 UI
  ├── armDurationTimer() 到点自动停止（可选）
  └── spawnWorkers()     N 个异步 worker，每个复用一个 HttpRequest
        └── workerLoop()
              ├── 额度检查 → 达到即 finish(QUOTA)
              ├── 失败熔断检查 → 连续 8 次失败 finish(ERROR)
              ├── 限速节流（可选）
              └── fetchOnce()
                    ├── requestInStream()  流式下载
                    ├── on('dataReceive')  逐块计数 → addBytes()
                    └── on('dataEnd')      请求收尾
```

**状态机**：

```
IDLE ──start──► RUNNING ──pause──► PAUSED ──resume──► RUNNING
                  │                   │
                  └──── stop/finish ──┴──► FINISHED
```

`finish(reason)` 是唯一结束入口，负责：停定时器、销毁在途请求、推送最终快照、触发 `onFinished`。

### 采样与速率计算

不是"每帧字节数 ÷ 帧时长"，而是：

1. `dataReceive` 每次回调把字节数累加到当前帧的 `windowBytes`
2. 每 `refreshMs` 触发一次 `tick()`：把 `windowBytes` 推入滑动窗口，清零
3. 速率 = 窗口内字节总和 ÷ 窗口实际覆盖时长（上限 1.5 秒）

这样做的原因：一个 16MB 请求要跨很多帧才返回，如果用单帧算速率，会出现"有的帧 0 字节、
有的帧满格"的锯齿；滑动窗口既保证刷新跟手，又让读数平滑。

### 统计口径

统计的是 **HTTP 响应体字节数**（可能含解压后的体积），不含 TCP/IP 头和重传开销，
与运营商计费流量存在差异。UI 已明确标注"仅供参考，不作为计费依据"。

## 关键设计决策

### 为什么用 `requestInStream` 而不是 `request`

`request()` 是一次性返回完整响应体的，`dataReceive` 回调在 `request()` 模式下不生效，
导致只能等整个请求结束才能记一笔流量。`requestInStream()` 才是真流式，能逐块回调，
好处有两个：速率读数连续、额度刹车精准（到点立即掐断）。

### 为什么单次请求是 16MB

4MB 分片时，TCP 还处在慢启动爬坡阶段请求就结束了，永远跑不到线速。
实测同一源（CERNET → 西安交大）：

| 方式 | 速度 |
| --- | --- |
| 单连接持续下载 | 68.5 MB/s |
| 4MB 分片 × 8 并发 | 19.8 MB/s |
| 4MB 分片 × 4 并发 | 27.8 MB/s |

额度精度不受影响，因为计数是流式累加的，不等请求结束。

### 为什么会有"源预检"

镜像站（尤其教育网镜像）在检测到高频抓取后会返回 HTTP 200 + 一个几百字节的反爬验证页，
要求浏览器执行 JS 写 Cookie 才放行。App 的 HTTP 请求不会执行 JS，于是永远拿到这个页面。
状态码是 200，如果只看状态码就会误判为"下载成功"。

两道防线：

1. **预检**：开始前用 64KB 小请求验证，拿到 HTML 或过小响应直接拦下，不消耗额度
2. **运行时识别**：单次请求不足 8KB 且响应体以 `<` 开头 → 判定为验证页，计失败并累计熔断

### 为什么 Ping 是 TCP 探测

鸿蒙不向普通应用开放 ICMP（raw socket 需要系统权限），所以"Ping"用 TCP 三次握手耗时
来近似网络往返时延。能连上说明 DNS、路由、端口、防火墙都正常，但数值通常比 ICMP 略高。
UI 已说明口径差异。

### 为什么切后台就暂停

鸿蒙对后台应用管控严格，长时间后台网络任务需要额外申请并容易被系统回收。
本应用定位是前台自测工具，切后台立即暂停既符合系统规范，也避免用户在不知情时持续消耗流量。

## 扩展点

| 需求 | 建议改动位置 |
| --- | --- |
| 新增压测源 | `pages/Index.ets` 的 `SOURCES` 数组 |
| 新增诊断工具 | `service/NetTools.ets` 加方法，`pages/Tools.ets` 加卡片 |
| 新增结束原因 | `model/StressTypes.ets` 的 `StopReason` + `stopReasonText` |
| 调整并发上限 | `model/StressTypes.ets` 的 `MAX_THREADS` |
| 调整单请求体积 | `model/StressTypes.ets` 的 `MAX_BYTES_PER_REQUEST` |
| 改主题色 / 支持深色模式 | `model/Theme.ets` |
| 记录导出为文件 | `service/RecordStore.ets` + `pages/Index.ets` 的记录详情 |
