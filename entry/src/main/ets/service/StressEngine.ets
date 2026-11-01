/**
 * 压测引擎
 *
 * 设计要点：
 * 1. 并发：基于异步 HTTP 请求的并发池（I/O 密集场景单线程事件循环即可打满带宽，
 *    避免真实多线程导致 CPU 过载与发烫；线程数 = 并发请求数，上限 MAX_THREADS=32）。
 * 2. 额度保护：累计字节达到设定额度后自动停止（finish），防止超额消耗套餐流量。
 * 3. 限速：按「额度令牌」思想，用已消耗字节与理论允许字节的差值做节流。
 * 4. 采样：UI 刷新频率可调（100 / 200 / 500ms，默认 200ms），仅控制「推送快照」的频率。
 *    速率一律按「字节到达时间戳」做 1.5s 滑动窗口统计，与刷新频率解耦：
 *    刷新越快只是越跟手，不会出现「0 与实际速度反复横跳」的锯齿。
 * 5. 连接复用：每个并发 worker 复用一个 HttpRequest（keep-alive），
 *    避免小分片高并发时反复 TCP/TLS 握手拖垮吞吐。
 * 6. 统计口径：统计的是 HTTP 响应体字节数（可能经解压），不含协议头/重传开销，
 *    与运营商计费流量存在误差，仅供参考。
 */

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  StressConfig,
  StressState,
  StopReason,
  EngineSnapshot,
  MAX_THREADS,
  MAX_BYTES_PER_REQUEST
} from '../model/StressTypes';

/** 默认 UI 刷新间隔（ms） */
const DEFAULT_REFRESH_MS: number = 200;
/** 可选刷新间隔（ms）：越低越跟手，越高越省电 */
const REFRESH_OPTIONS: number[] = [100, 200, 500];
/**
 * 网速统计窗口（ms）。
 * 关键点：字节数来自 http 的 dataReceive 流式回调（边下边计数），
 * 不是「等整个请求结束才记一笔」，所以窗口内字节分布是连续的，
 * 读数平滑且不会有 0 ↔ 峰值的横跳。
 */
const SPEED_WINDOW_MS: number = 1500;
/** 连续失败 N 次自动熔断 */
const FAIL_CIRCUIT: number = 8;
/**
 * 单次请求的「有效下载」下限（字节）。
 * 镜像站被高频访问后会返回 HTTP 200 + 一个几百字节的风控验证页
 * （例如中科大的 "Verifying your browser"，要求浏览器执行 JS 写 Cookie 才放行），
 * 这种响应状态码是 200、内容却不是文件：若不识别，UI 会把「每次 873 字节」
 * 当成正在正常下载，表现为速度只剩几 KB/s 且成功数还在涨。
 */
const MIN_VALID_BYTES: number = 8 * 1024;
/** 源预检目标字节数：收满即判定可用并掐断连接 */
const PROBE_BYTES: number = 64 * 1024;

/** 判断响应体开头是否为 HTML 页面（验证页 / 错误页 / 目录页的典型特征） */
function looksLikeHtml(head: Uint8Array): boolean {
  let i: number = 0;
  while (i < head.length) {
    const c: number = head[i];
    if (c === 0x20 || c === 0x0A || c === 0x0D || c === 0x09) {
      i++;
      continue;
    }
    break;
  }
  return i < head.length && head[i] === 0x3C; // '<'
}

/** 数组求和（滚动窗口元素很少，直接重算比增量维护更不易出错） */
function sumOf(arr: number[]): number {
  let s: number = 0;
  for (let i = 0; i < arr.length; i++) {
    s += arr[i];
  }
  return s;
}

export class StressEngine {
  private static instance: StressEngine | null = null;

  static shared(): StressEngine {
    if (StressEngine.instance === null) {
      StressEngine.instance = new StressEngine();
    }
    return StressEngine.instance;
  }

  private state: StressState = StressState.IDLE;
  private config: StressConfig = {
    quotaBytes: 500 * 1024 * 1024,
    threads: 8,
    speedLimitBps: 0,
    url: '',
    urls: [],
    durationMs: 0
  };

  private totalBytes: number = 0;
  private windowBytes: number = 0;
  private lastTickAt: number = 0;
  private speedBps: number = 0;
  private peakBps: number = 0;

  /** UI 刷新间隔（ms），可在运行中切换 */
  private refreshMs: number = DEFAULT_REFRESH_MS;
  /** 速率滑窗：各帧时间戳与帧内字节数 */
  private sampleAt: number[] = [];
  private sampleBytes: number[] = [];
  /** 速率窗口起点（start / resume 时重置） */
  private windowStartAt: number = 0;
  /** 在途请求：停止/超额时统一销毁，避免「停了还在偷跑流量」 */
  private activeReqs: http.HttpRequest[] = [];
  private okCount: number = 0;
  private failCount: number = 0;
  private failStreak: number = 0;
  private lastError: string = '';

  /** 已累计的有效运行时长（暂停/停止时冻结） */
  private activeMs: number = 0;
  /** 当前 RUNNING 段的开始时间戳 */
  private runStartAt: number = 0;

  /** worker 循环开关（false 时所有请求循环退出） */
  private running: boolean = false;
  private tickId: number = -1;

  /** 多源轮换光标：每发一个请求前移一位 */
  private urlCursor: number = 0;

  /** 时长限制：定时器与剩余时长（暂停时冻结剩余值） */
  private durationTimerId: number = -1;
  private durationRemainMs: number = 0;
  private durationDeadline: number = 0;

  /** UI 回调（快照推送） */
  onSnapshot: ((s: EngineSnapshot) => void) | null = null;
  /** 结束回调（reason 告知 UI 做记录保存与提示） */
  onFinished: ((reason: StopReason) => void) | null = null;

  // ---------------- 状态查询 ----------------

  getState(): StressState {
    return this.state;
  }

  isBusy(): boolean {
    return this.state === StressState.RUNNING || this.state === StressState.PAUSED;
  }

  getConfigQuota(): number {
    return this.config.quotaBytes;
  }

  /** 当前 UI 刷新间隔（ms） */
  getRefreshMs(): number {
    return this.refreshMs;
  }

  /**
   * 设置 UI 刷新间隔：仅接受 100 / 200 / 500ms，其它值就近归一化。
   * 运行中切换会立即生效（重建定时器并清空平滑窗口，避免新旧窗口混算）。
   */
  setRefreshMs(ms: number): void {
    let next: number = REFRESH_OPTIONS[0];
    let best: number = Math.abs(ms - REFRESH_OPTIONS[0]);
    for (let i = 1; i < REFRESH_OPTIONS.length; i++) {
      const d: number = Math.abs(ms - REFRESH_OPTIONS[i]);
      if (d < best) {
        best = d;
        next = REFRESH_OPTIONS[i];
      }
    }
    if (next === this.refreshMs) {
      return;
    }
    this.refreshMs = next;
    this.resetWindow();
    if (this.tickId >= 0) {
      this.stopTick();
      this.startTick();
    }
  }

  private resetWindow(): void {
    this.sampleAt = [];
    this.sampleBytes = [];
    this.windowBytes = 0;
  }

  /**
   * 记录一次字节到达（dataReceive 流式回调里调用）。
   * 边下边计：速率读数平滑，额度也能「刚到就刹车」，不用等整个请求结束。
   */
  private addBytes(n: number): void {
    if (n <= 0 || this.state !== StressState.RUNNING) {
      return;
    }
    this.totalBytes += n;
    this.windowBytes += n;
    if (this.totalBytes >= this.config.quotaBytes) {
      this.finish(StopReason.QUOTA);
    }
  }

  snapshot(): EngineSnapshot {
    return {
      state: this.state,
      totalBytes: this.totalBytes,
      speedBps: this.speedBps,
      peakBps: this.peakBps,
      elapsedMs: this.elapsedMs(),
      okCount: this.okCount,
      failCount: this.failCount,
      lastError: this.lastError,
      quotaBytes: this.config.quotaBytes,
      remainingMs: this.remainingMs()
    };
  }

  /** 剩余运行时长：未启用为 0；RUNNING 按截止时间推算，PAUSED 用冻结值 */
  private remainingMs(): number {
    if (this.config.durationMs <= 0) {
      return 0;
    }
    if (this.state === StressState.RUNNING && this.durationTimerId >= 0) {
      return Math.max(0, this.durationDeadline - Date.now());
    }
    if (this.state === StressState.PAUSED) {
      return this.durationRemainMs;
    }
    return 0;
  }

  private elapsedMs(): number {
    let ms: number = this.activeMs;
    if (this.state === StressState.RUNNING) {
      ms += Date.now() - this.runStartAt;
    }
    return ms;
  }

  // ---------------- 任务控制 ----------------

  start(cfg: StressConfig): void {
    if (this.isBusy()) {
      return;
    }
    this.config = cfg;
    this.totalBytes = 0;
    this.resetWindow();
    this.speedBps = 0;
    this.peakBps = 0;
    this.okCount = 0;
    this.failCount = 0;
    this.failStreak = 0;
    this.lastError = '';
    this.activeMs = 0;
    this.urlCursor = 0;
    // 重置剩余时长：否则上一个任务暂停时冻结的余量会带到新任务，导致新任务提前结束
    this.durationRemainMs = cfg.durationMs;
    this.state = StressState.RUNNING;
    this.runStartAt = Date.now();
    this.lastTickAt = this.runStartAt;
    this.windowStartAt = this.runStartAt;
    this.running = true;
    this.startTick();
    this.armDurationTimer();
    this.spawnWorkers();
    this.emit();
  }

  pause(): void {
    if (this.state !== StressState.RUNNING) {
      return;
    }
    this.activeMs += Date.now() - this.runStartAt;
    this.running = false;
    this.state = StressState.PAUSED;
    this.speedBps = 0;
    this.resetWindow();
    this.stopTick();
    this.freezeDurationTimer();
    this.abortActive();
    this.emit();
  }

  resume(): void {
    if (this.state !== StressState.PAUSED) {
      return;
    }
    this.state = StressState.RUNNING;
    this.runStartAt = Date.now();
    this.lastTickAt = this.runStartAt;
    this.windowStartAt = this.runStartAt;
    this.resetWindow();
    this.running = true;
    this.startTick();
    this.armDurationTimer();
    this.spawnWorkers();
    this.emit();
  }

  stop(reason: StopReason): void {
    if (this.state === StressState.IDLE || this.state === StressState.FINISHED) {
      return;
    }
    this.finish(reason);
  }

  /** 供 EntryAbility.onBackground 直接调用：切后台自动暂停保护 */
  pauseByBackground(): void {
    if (this.state === StressState.RUNNING) {
      this.pause();
    }
  }

  /** 内部统一结束入口 */
  private finish(reason: StopReason): void {
    if (this.state === StressState.IDLE || this.state === StressState.FINISHED) {
      return;
    }
    if (this.state === StressState.RUNNING) {
      this.activeMs += Date.now() - this.runStartAt;
    }
    this.running = false;
    this.state = StressState.FINISHED;
    this.stopTick();
    this.clearDurationTimer();
    this.speedBps = 0;
    this.resetWindow();
    this.abortActive();
    this.emit();
    if (this.onFinished !== null) {
      this.onFinished(reason);
    }
  }

  /** 销毁所有在途请求（停止/暂停/超额时调用） */
  private abortActive(): void {
    const list: http.HttpRequest[] = this.activeReqs;
    this.activeReqs = [];
    for (let i = 0; i < list.length; i++) {
      try {
        list[i].destroy();
      } catch (err) {
        // 已被销毁则忽略
      }
    }
  }

  // ---------------- 并发池 ----------------

  private spawnWorkers(): void {
    const n: number = Math.max(1, Math.min(MAX_THREADS, Math.round(this.config.threads)));
    for (let i = 0; i < n; i++) {
      this.workerLoop().then(() => {
        // worker 退出即静默回收（额度耗尽 / 暂停 / 停止）
      }).catch((err: BusinessError) => {
        // 理论上 workerLoop 内部已捕获请求异常，此处兜底
        this.failCount++;
        this.lastError = `worker 异常: ${err.message}`;
      });
    }
  }

  private async workerLoop(): Promise<void> {
    // 每个 worker 复用同一个 HttpRequest 对象：
    // 复用底层 keep-alive 连接，避免「每次请求新建 + destroy」导致重复 TCP/TLS 握手，
    // 这是小分片高并发时速度上不去的核心原因。
    const req = http.createHttp();
    this.activeReqs.push(req);
    try {
      while (this.running && this.state === StressState.RUNNING) {
        // 额度保护（第一道：请求发起前）
        if (this.totalBytes >= this.config.quotaBytes) {
          this.finish(StopReason.QUOTA);
          return;
        }
        // 连续失败熔断：避免网络断开后空转
        if (this.failStreak >= FAIL_CIRCUIT) {
          this.finish(StopReason.ERROR);
          return;
        }
        // 限速节流：消耗超前于理论允许值时等待
        if (this.config.speedLimitBps > 0) {
          const allowed: number = this.config.speedLimitBps * (this.elapsedMs() / 1000.0);
          if (this.totalBytes >= allowed) {
            await sleep(60);
            continue;
          }
        }
        await this.fetchOnce(req);
      }
    } finally {
      const idx: number = this.activeReqs.indexOf(req);
      if (idx >= 0) {
        this.activeReqs.splice(idx, 1);
      }
      try {
        req.destroy();
      } catch (err) {
        // 已被 abortActive 销毁，忽略
      }
    }
  }

  private async fetchOnce(req: http.HttpRequest): Promise<void> {
    const self: StressEngine = this;
    let streamed: number = 0;
    let ended: boolean = false;
    let endResolve: (() => void) | null = null;
    const endPromise: Promise<void> = new Promise<void>((resolve: () => void) => {
      endResolve = resolve;
    });
    // 记录响应体开头，用于识别「返回网页而非文件」的风控页
    let headBytes: Uint8Array | null = null;
    // 流式计数：数据一到就记账 —— 速率读数才连续，额度也能「刚到就刹车」
    const onData = (chunk: ArrayBuffer): void => {
      const n: number = chunk.byteLength;
      if (headBytes === null && n > 0) {
        headBytes = new Uint8Array(chunk.slice(0, Math.min(32, n)));
      }
      streamed += n;
      self.addBytes(n);
    };
    const onEnd = (): void => {
      ended = true;
      if (endResolve !== null) {
        endResolve();
      }
    };
    try {
      req.on('dataReceive', onData);
      req.on('dataEnd', onEnd);
      const code: number = await req.requestInStream(this.buildUrl(), this.buildOptions());
      if (this.state !== StressState.RUNNING) {
        return;
      }
      // 等数据真正收完（dataEnd），保证同一 worker 不会并发发起多个流
      if (!ended) {
        await Promise.race([endPromise, sleep(30000)]);
      }
      if (this.state !== StressState.RUNNING) {
        return;
      }
      if (code >= 200 && code < 400 && streamed > 0) {
        if (streamed >= MIN_VALID_BYTES) {
          this.okCount++;
          this.failStreak = 0;
        } else {
          // 200 却只拿到几百字节：几乎都是镜像站的风控验证页/错误提示页
          const hb: Uint8Array | null = headBytes;
          const isHtml: boolean = hb !== null && looksLikeHtml(hb);
          this.failCount++;
          this.failStreak++;
          this.lastError = isHtml
            ? `该源返回了网页而非文件（仅 ${streamed} 字节），疑似触发人机校验，请换一个压测源`
            : `响应过小（${streamed} 字节），该源可能已限流，请换一个压测源`;
        }
      } else {
        this.failCount++;
        this.failStreak++;
        this.lastError = `HTTP ${code}，接收 ${streamed} 字节`;
      }
    } catch (err) {
      // 主动停止/暂停导致的销毁不算失败
      if (this.state === StressState.RUNNING) {
        this.failCount++;
        this.failStreak++;
        const e = err as BusinessError;
        this.lastError = `请求异常(${e.code ?? 0}): ${e.message ?? '网络错误'}`;
      }
    } finally {
      try {
        req.off('dataReceive', onData);
        req.off('dataEnd', onEnd);
      } catch (err) {
        // 忽略注销异常
      }
    }
  }

  /** 请求头：部分镜像站 WAF 会拦截无 UA / 异常 UA 的客户端（HTTP 418），带常规浏览器 UA 可正常通过 */
  private buildHeaders(): Record<string, string> {
    return {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache'
    };
  }

  private buildOptions(): http.HttpRequestOptions {
    return {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      usingCache: false,
      connectTimeout: 10000,
      readTimeout: 30000,
      maxLimit: MAX_BYTES_PER_REQUEST,
      header: this.buildHeaders()
    };
  }

  /**
   * 本次请求的目标地址。
   * 多源模式按光标轮换；单源固定。
   * 不再追加随机 query 参数：镜像站的风控会把「同一文件被大量不同 URL 高频拉取」
   * 判为异常流量并回以验证页；而大文件本身不存在被 CDN 整体缓存的可能，
   * 随机参数换不来真实流量，只会增加被拦截的概率。
   */
  private buildUrl(): string {
    return this.nextUrl();
  }

  // ---------------- 时长限制与源预检 ----------------

  /** 启动/恢复时长定时器（durationMs=0 时不启用；剩余时长由 start/freeze 维护） */
  private armDurationTimer(): void {
    if (this.config.durationMs <= 0 || this.durationRemainMs <= 0) {
      return;
    }
    this.clearDurationTimer();
    this.durationDeadline = Date.now() + this.durationRemainMs;
    const remain: number = this.durationRemainMs;
    this.durationTimerId = setTimeout(() => {
      this.durationTimerId = -1;
      if (this.state === StressState.RUNNING) {
        this.finish(StopReason.DURATION);
      }
    }, remain);
  }

  /** 暂停时冻结剩余时长，恢复后继续倒计时 */
  private freezeDurationTimer(): void {
    if (this.durationTimerId >= 0) {
      this.durationRemainMs = Math.max(0, this.durationDeadline - Date.now());
      this.clearDurationTimer();
    }
  }

  private clearDurationTimer(): void {
    if (this.durationTimerId >= 0) {
      clearTimeout(this.durationTimerId);
      this.durationTimerId = -1;
    }
  }

  /**
   * 取下一个请求地址：多源模式下按光标轮换，把请求压力分摊到多个站点，
   * 避免同一镜像站被高频访问触发风控（实测中科大因此返回验证页）。
   */
  private nextUrl(): string {
    const urls: string[] = this.config.urls;
    if (urls.length === 0) {
      return this.config.url;
    }
    if (urls.length === 1) {
      return urls[0];
    }
    const u: string = urls[this.urlCursor % urls.length];
    this.urlCursor++;
    return u;
  }

  /**
   * 源预检：正式压测前用一次小请求验证源可用。
   * 返回 '' 表示可用；否则返回人话原因（连接失败 / 风控验证页 / 限流）。
   * 预检不计入压测统计，也不写入任何记录。
   *
   * 实现说明（重要）：不能用 request() + maxLimit 限制 64KB —— 响应体超过上限时
   * HTTP 栈会抛 2300023（Failed to write the received data），所有正常大文件源都会
   * 被误判不可用。这里改用 requestInStream 流式接收，收满 PROBE_BYTES 就 destroy 掐断，
   * destroy 引发的异常按「已收满 = 可用」处理。
   */
  async probe(url: string): Promise<string> {
    const req = http.createHttp();
    let received: number = 0;
    let head: Uint8Array | null = null;
    let stopped: boolean = false;
    let lastErr: BusinessError | null = null;
    try {
      const onData = (chunk: ArrayBuffer): void => {
        const n: number = chunk.byteLength;
        if (head === null && n > 0) {
          head = new Uint8Array(chunk.slice(0, Math.min(32, n)));
        }
        received += n;
        if (received >= PROBE_BYTES && !stopped) {
          stopped = true;
          try {
            req.destroy();
          } catch (err) {
            // 掐断时 destroy 自身可能报错，忽略
          }
        }
      };
      req.on('dataReceive', onData);
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        usingCache: false,
        connectTimeout: 8000,
        readTimeout: 8000,
        header: this.buildHeaders()
      };
      await req.requestInStream(url, options);
    } catch (err) {
      // 收满目标字节数后主动 destroy 也会走到这里，属于预期内的「成功」
      lastErr = err as BusinessError;
    } finally {
      try {
        req.off('dataReceive');
        req.destroy();
      } catch (err) {
        // 忽略销毁异常
      }
    }
    if (received >= PROBE_BYTES) {
      return '';
    }
    if (head !== null && looksLikeHtml(head)) {
      return '返回网页而非文件，疑似被人机校验拦截';
    }
    if (received > 0) {
      return `响应过小（仅 ${received} 字节），源可能已限流`;
    }
    const e: BusinessError | null = lastErr;
    return `连接失败(${e?.code ?? 0}): ${e?.message ?? '网络错误'}`;
  }

  // ---------------- 采样与推送 ----------------

  private startTick(): void {
    if (this.tickId >= 0) {
      return;
    }
    this.tickId = setInterval(() => {
      this.tick();
    }, this.refreshMs);
  }

  private stopTick(): void {
    if (this.tickId >= 0) {
      clearInterval(this.tickId);
      this.tickId = -1;
    }
  }

  /**
   * 每 refreshMs 触发一次：滑动窗口算速率 + 推送快照。
   * 速率与刷新频率解耦，所以切到 100ms 只是「更跟手」，不会让读数更抖。
   */
  private tick(): void {
    const now: number = Date.now();
    this.lastTickAt = now;

    this.sampleAt.push(now);
    this.sampleBytes.push(this.windowBytes);
    this.windowBytes = 0;

    // 丢弃 SPEED_WINDOW_MS 之前的帧
    const cutoff: number = now - SPEED_WINDOW_MS;
    let drop: number = 0;
    while (drop < this.sampleAt.length && this.sampleAt[drop] < cutoff) {
      drop++;
    }
    if (drop > 0) {
      this.sampleAt = this.sampleAt.slice(drop);
      this.sampleBytes = this.sampleBytes.slice(drop);
    }

    // 分母用「实际已覆盖时长」，避免刚开始不足 1 个窗口时速率被严重低估
    const span: number = Math.max(200, Math.min(SPEED_WINDOW_MS, now - this.windowStartAt));
    this.speedBps = Math.round(sumOf(this.sampleBytes) * 1000 / span);
    if (this.speedBps > this.peakBps) {
      this.peakBps = this.speedBps;
    }
    this.emit();
  }

  private emit(): void {
    if (this.onSnapshot !== null) {
      this.onSnapshot(this.snapshot());
    }
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}
