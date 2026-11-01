/**
 * 网络测速引擎
 *
 * 三个阶段，顺序执行，全程约 11 秒：
 *  1. 延迟（约 1.2s）：对测速源做 4 次 TCP 建连采样，取平均 RTT 与抖动（相邻差值均值）。
 *     鸿蒙不开放 ICMP，因此与「网络工具」里的 ping 一样用 TCP 握手时延近似。
 *  2. 下载（6s）：6 条并发流同时从同一个源拉大文件，前 1.2s 作为 TCP 慢启动爬坡期不计入成绩，
 *     用「爬坡结束后的字节数 / 实际时长」得到下载速率。多连接是测速工具的通行做法，
 *     单连接容易被服务端单流限速低估真实带宽。
 *  3. 上传（4s）：向 Cloudflare 官方测速上传接口并发 POST 1MB 随机数据，按完成字节数与耗时算速率。
 *     该接口只用于测速、不落盘存储；上行测不出来时结果记为「未测出」，不影响下载结果。
 *
 * 说明：下载测速只读取响应体开头一小段判断是否为网页（风控页 / 错误页），
 * 避免把「返回 200 的几百字节网页」当成极慢网络。
 */

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SpeedPhase, SpeedSnapshot, SpeedSource } from '../model/SpeedTypes';
import { NetTools, TcpProbeResult } from './NetTools';

/** 延迟采样次数 */
const LATENCY_SAMPLES: number = 4;
/** 两次采样间隔（ms） */
const LATENCY_GAP_MS: number = 100;
/** 延迟阶段的展示总时长（ms），仅用于进度条 */
const LATENCY_PHASE_MS: number = 1200;

/** 下载阶段总时长（ms） */
const DOWN_MS: number = 6000;
/** 下载爬坡期（ms），不计入成绩 */
const DOWN_RAMP_MS: number = 1200;
/** 下载并发流数 */
const DOWN_STREAMS: number = 6;
/** 单次请求响应上限 */
const DOWN_BLOCK: number = 32 * 1024 * 1024;
/** 下载阶段总字节上限（防止万兆链路把一次测速跑成几个 GB） */
const DOWN_MAX_BYTES: number = 600 * 1024 * 1024;
/** 单条流连续失败上限 */
const DOWN_FAIL_LIMIT: number = 3;

/** 上传阶段总时长（ms） */
const UP_MS: number = 4000;
/** 上传爬坡期（ms） */
const UP_RAMP_MS: number = 600;
/** 上传并发流数 */
const UP_STREAMS: number = 2;
/** 单次上传体积（字节） */
const UP_CHUNK: number = 1024 * 1024;
/** Cloudflare 官方测速上传接口（仅用于测速，不做其他用途） */
const UP_URL: string = 'https://speed.cloudflare.com/__up';

/** UI 推送间隔（ms） */
const TICK_MS: number = 200;
/** 实时速率统计窗口（ms） */
const LIVE_WINDOW_MS: number = 1000;

/** 延迟采样汇总 */
interface LatStat {
  avg: number;
  jitter: number;
  ok: boolean;
  err: string;
}

let cachedPayload: ArrayBuffer | null = null;

/** 1MB 不可压缩的伪随机负载（只生成一次，上传阶段复用） */
function payloadBuffer(): ArrayBuffer {
  if (cachedPayload === null) {
    const ab: ArrayBuffer = new ArrayBuffer(UP_CHUNK);
    const u8: Uint8Array = new Uint8Array(ab);
    let s: number = 0x9E3779B9;
    for (let i = 0; i < u8.length; i++) {
      // xorshift32：32 位位运算，不涉及浮点，结果稳定且不可压缩
      s ^= s << 13;
      s ^= s >>> 17;
      s ^= s << 5;
      u8[i] = s & 0xFF;
    }
    cachedPayload = ab;
  }
  return cachedPayload;
}

/** 判断响应体开头是否为网页（HTML），用于识别风控验证页 */
function looksLikeHtml(chunk: ArrayBuffer): boolean {
  const head: Uint8Array = new Uint8Array(chunk.slice(0, Math.min(32, chunk.byteLength)));
  let i: number = 0;
  while (i < head.length) {
    const c: number = head[i];
    if (c === 0x20 || c === 0x0A || c === 0x0D || c === 0x09) {
      i++;
      continue;
    }
    break;
  }
  return i < head.length && head[i] === 0x3C;
}

export class SpeedTester {
  private static inst: SpeedTester | null = null;

  static shared(): SpeedTester {
    if (SpeedTester.inst === null) {
      SpeedTester.inst = new SpeedTester();
    }
    return SpeedTester.inst;
  }

  /** 运行令牌：每次开始 / 取消 +1，旧流程看到令牌变化后自行退出 */
  private runId: number = 0;
  private running: boolean = false;

  private phase: SpeedPhase = SpeedPhase.IDLE;
  private phaseStartAt: number = 0;
  private phaseMs: number = 0;

  private liveBps: number = 0;
  private peakBps: number = 0;
  private latencyMs: number = 0;
  private jitterMs: number = 0;
  private bytes: number = 0;
  private err: string = '';

  private downBytes: number = 0;
  private downBytesAtRamp: number = 0;
  private downFail: number = 0;
  private upBytes: number = 0;
  private upBytesAtRamp: number = 0;
  private upFail: number = 0;

  private windowBytes: number = 0;
  private windowStartAt: number = 0;
  private sampleAt: number[] = [];
  private sampleBytes: number[] = [];
  private tickId: number = -1;

  private activeReqs: http.HttpRequest[] = [];

  /** 进度回调（约 200ms 一次） */
  onProgress: ((s: SpeedSnapshot) => void) | null = null;
  /** 完成回调：downBps/upBps 单位为字节/秒，-1 表示未测出 */
  onDone: ((downBps: number, upBps: number, latency: number, jitter: number, bytes: number) => void) | null = null;
  /** 取消回调 */
  onCancel: (() => void) | null = null;

  isRunning(): boolean {
    return this.running;
  }

  /**
   * 开始测速。立即返回，结果通过 onDone 通知。
   * 重复调用会被忽略（同时只允许一个测速任务）。
   */
  run(src: SpeedSource): void {
    if (this.running) {
      return;
    }
    this.running = true;
    this.runId++;
    const id: number = this.runId;
    this.resetAll();
    this.startTick();
    this.emit();
    this.runPhases(src, id).then(() => {
      // 流程正常结束后由 runPhases 内部收尾
    }).catch((e: BusinessError) => {
      if (id !== this.runId) {
        return;
      }
      this.err = `测速异常: ${e.message ?? '未知错误'}`;
      this.finishTest(-1, -1);
    });
  }

  /** 取消测速：销毁在途请求，回到空闲 */
  cancel(): void {
    if (!this.running) {
      return;
    }
    this.running = false;
    this.runId++;
    this.stopTick();
    this.abortActive();
    this.phase = SpeedPhase.IDLE;
    this.liveBps = 0;
    this.windowBytes = 0;
    this.sampleAt = [];
    this.sampleBytes = [];
    this.emit();
    if (this.onCancel !== null) {
      this.onCancel();
    }
  }

  // ---------------- 流程编排 ----------------

  private async runPhases(src: SpeedSource, id: number): Promise<void> {
    // 1. 延迟
    this.beginPhase(SpeedPhase.LATENCY, LATENCY_PHASE_MS);
    const lat: LatStat = await this.measureLatency(src, id);
    if (!this.alive(id)) {
      return;
    }
    this.latencyMs = lat.avg;
    this.jitterMs = lat.jitter;
    if (!lat.ok && lat.err !== '') {
      this.err = `延迟采样失败：${lat.err}`;
    }
    this.emit();

    // 2. 下载
    this.beginPhase(SpeedPhase.DOWNLOAD, DOWN_MS);
    const downBps: number = await this.measureDownload(src.url, id);
    if (!this.alive(id)) {
      return;
    }

    // 3. 上传
    this.beginPhase(SpeedPhase.UPLOAD, UP_MS);
    const upBps: number = await this.measureUpload(id);
    if (!this.alive(id)) {
      return;
    }

    this.finishTest(downBps, upBps);
  }

  /** 收尾：停止采样、推送完成态、回调结果 */
  private finishTest(downBps: number, upBps: number): void {
    this.running = false;
    this.stopTick();
    this.abortActive();
    this.phase = SpeedPhase.DONE;
    this.liveBps = 0;
    this.windowBytes = 0;
    this.emit();
    if (this.onDone !== null) {
      this.onDone(
        Math.round(downBps),
        upBps < 0 ? -1 : Math.round(upBps),
        this.latencyMs,
        this.jitterMs,
        this.bytes
      );
    }
  }

  private async measureLatency(src: SpeedSource, id: number): Promise<LatStat> {
    if (src.host === '') {
      return { avg: 0, jitter: 0, ok: false, err: '无法从地址解析主机名' };
    }
    const list: number[] = [];
    let lastErr: string = '';
    for (let i = 0; i < LATENCY_SAMPLES; i++) {
      if (!this.alive(id)) {
        break;
      }
      const r: TcpProbeResult = await NetTools.tcpProbe(src.host, src.port, 4000);
      if (r.ok) {
        list.push(r.ms);
      } else {
        lastErr = r.err;
      }
      if (i < LATENCY_SAMPLES - 1) {
        await sleep(LATENCY_GAP_MS);
      }
    }
    if (list.length === 0) {
      return { avg: 0, jitter: 0, ok: false, err: lastErr };
    }
    let sum: number = 0;
    for (let i = 0; i < list.length; i++) {
      sum += list[i];
    }
    let jsum: number = 0;
    for (let i = 1; i < list.length; i++) {
      jsum += Math.abs(list[i] - list[i - 1]);
    }
    return {
      avg: Math.round(sum / list.length),
      jitter: list.length > 1 ? Math.round(jsum / (list.length - 1)) : 0,
      ok: true,
      err: ''
    };
  }

  /**
   * 下载测速：多流并发拉取，返回「爬坡结束后的平均字节/秒」。
   * 结果按实际耗时归一化，所以即使中途触达字节上限或源提前结束，数值也不会失真。
   */
  private async measureDownload(url: string, id: number): Promise<number> {
    const start: number = Date.now();
    const deadline: number = start + DOWN_MS;
    this.downBytes = 0;
    this.downFail = 0;

    const workers: Promise<void>[] = [];
    for (let i = 0; i < DOWN_STREAMS; i++) {
      workers.push(this.downWorker(url, deadline, id));
    }

    // 等待爬坡期结束，记录此时的字节数作为测速起点
    await sleep(Math.max(0, start + DOWN_RAMP_MS - Date.now()));
    const rampAt: number = Date.now();
    this.downBytesAtRamp = this.downBytes;

    await sleep(Math.max(0, deadline - Date.now()));
    // 掐断在途请求，再取终点字节数
    this.abortActive();
    try {
      await Promise.all(workers);
    } catch (e) {
      // 单条流异常已在 worker 内部处理，这里只做兜底
    }
    const span: number = Math.max(500, Date.now() - rampAt);
    const bytes: number = Math.max(0, this.downBytes - this.downBytesAtRamp);

    if (bytes < 1024 && this.downFail > 0) {
      this.err = '下载测速未取到数据，测速源可能不可用或已限流';
    }
    return bytes * 1000 / span;
  }

  private async downWorker(url: string, deadline: number, id: number): Promise<void> {
    const req: http.HttpRequest = http.createHttp();
    this.activeReqs.push(req);
    let fail: number = 0;
    let firstChunk: boolean = true;
    const onData = (chunk: ArrayBuffer): void => {
      if (firstChunk) {
        firstChunk = false;
        // 只检查第一条流的开头：返回网页说明是风控页 / 错误页，不是文件
        if (chunk.byteLength >= 128 && looksLikeHtml(chunk)) {
          this.err = '测速源返回了网页而非文件，疑似触发人机校验，请换一个测速源';
        }
      }
      this.countDown(chunk.byteLength);
    };
    try {
      while (this.alive(id) && Date.now() < deadline && this.downBytes < DOWN_MAX_BYTES) {
        try {
          req.on('dataReceive', onData);
          await req.requestInStream(url, this.downOptions());
          fail = 0;
        } catch (e) {
          if (!this.alive(id)) {
            break;
          }
          fail++;
          this.downFail++;
          if (fail >= DOWN_FAIL_LIMIT) {
            break;
          }
          await sleep(80);
        } finally {
          try {
            req.off('dataReceive', onData);
          } catch (e2) {
            // 注销失败忽略
          }
        }
      }
    } finally {
      const idx: number = this.activeReqs.indexOf(req);
      if (idx >= 0) {
        this.activeReqs.splice(idx, 1);
      }
      try {
        req.destroy();
      } catch (e) {
        // 已被 abortActive 销毁
      }
    }
  }

  /**
   * 上传测速：并发向 Cloudflare 官方测速上传接口 POST 随机数据。
   * 鸿蒙的 http 没有上传进度回调，只能按「每次请求完成」记账，
   * 因此用 1MB 分块 + 2 条并发把误差摊平。测不出时返回 -1。
   */
  private async measureUpload(id: number): Promise<number> {
    const start: number = Date.now();
    const deadline: number = start + UP_MS;
    this.upBytes = 0;
    this.upFail = 0;
    const payload: ArrayBuffer = payloadBuffer();

    const workers: Promise<void>[] = [];
    for (let i = 0; i < UP_STREAMS; i++) {
      workers.push(this.upWorker(payload, deadline, id));
    }

    await sleep(Math.max(0, start + UP_RAMP_MS - Date.now()));
    const rampAt: number = Date.now();
    this.upBytesAtRamp = this.upBytes;

    await sleep(Math.max(0, deadline - Date.now()));
    this.abortActive();
    try {
      await Promise.all(workers);
    } catch (e) {
      // 忽略：worker 内部已处理
    }
    const span: number = Math.max(500, Date.now() - rampAt);
    const bytes: number = Math.max(0, this.upBytes - this.upBytesAtRamp);
    if (bytes === 0) {
      return -1;
    }
    return bytes * 1000 / span;
  }

  private async upWorker(payload: ArrayBuffer, deadline: number, id: number): Promise<void> {
    const req: http.HttpRequest = http.createHttp();
    this.activeReqs.push(req);
    try {
      while (this.alive(id) && Date.now() < deadline) {
        try {
          const resp: http.HttpResponse = await req.request(UP_URL, this.upOptions(payload));
          const code: number = resp.responseCode as number;
          if (code >= 200 && code < 300) {
            this.countUp(payload.byteLength);
            this.upFail = 0;
          } else {
            this.upFail++;
            break;
          }
        } catch (e) {
          if (!this.alive(id)) {
            break;
          }
          this.upFail++;
          const be = e as BusinessError;
          this.err = `上传接口不可达（${be.code ?? 0}），上传速率未测出`;
          break;
        }
      }
    } finally {
      const idx: number = this.activeReqs.indexOf(req);
      if (idx >= 0) {
        this.activeReqs.splice(idx, 1);
      }
      try {
        req.destroy();
      } catch (e) {
        // 忽略
      }
    }
  }

  // ---------------- 字节统计 ----------------

  private countDown(n: number): void {
    this.downBytes += n;
    this.bytes += n;
    this.windowBytes += n;
  }

  private countUp(n: number): void {
    this.upBytes += n;
    this.bytes += n;
    this.windowBytes += n;
  }

  // ---------------- 请求参数 ----------------

  private headers(): Record<string, string> {
    return {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache'
    };
  }

  private downOptions(): http.HttpRequestOptions {
    return {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      usingCache: false,
      connectTimeout: 8000,
      readTimeout: 30000,
      maxLimit: DOWN_BLOCK,
      header: this.headers()
    };
  }

  private upOptions(payload: ArrayBuffer): http.HttpRequestOptions {
    return {
      method: http.RequestMethod.POST,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
      connectTimeout: 8000,
      readTimeout: 15000,
      extraData: payload,
      header: {
        'User-Agent': 'TrafficStress/1.3 speedtest',
        'Content-Type': 'application/octet-stream',
        'Content-Length': `${payload.byteLength}`
      }
    };
  }

  // ---------------- 采样与推送 ----------------

  private beginPhase(p: SpeedPhase, ms: number): void {
    this.phase = p;
    this.phaseStartAt = Date.now();
    this.phaseMs = ms;
    this.windowStartAt = Date.now();
    this.windowBytes = 0;
    this.sampleAt = [];
    this.sampleBytes = [];
    this.liveBps = 0;
    this.emit();
  }

  private alive(id: number): boolean {
    return this.running && id === this.runId;
  }

  private abortActive(): void {
    const list: http.HttpRequest[] = this.activeReqs;
    this.activeReqs = [];
    for (let i = 0; i < list.length; i++) {
      try {
        list[i].destroy();
      } catch (e) {
        // 已销毁则忽略
      }
    }
  }

  private resetAll(): void {
    this.phase = SpeedPhase.IDLE;
    this.phaseStartAt = 0;
    this.phaseMs = 0;
    this.liveBps = 0;
    this.peakBps = 0;
    this.latencyMs = 0;
    this.jitterMs = 0;
    this.bytes = 0;
    this.err = '';
    this.downBytes = 0;
    this.downBytesAtRamp = 0;
    this.downFail = 0;
    this.upBytes = 0;
    this.upBytesAtRamp = 0;
    this.upFail = 0;
    this.windowBytes = 0;
    this.windowStartAt = Date.now();
    this.sampleAt = [];
    this.sampleBytes = [];
  }

  private startTick(): void {
    if (this.tickId >= 0) {
      return;
    }
    this.tickId = setInterval(() => {
      this.tick();
    }, TICK_MS);
  }

  private stopTick(): void {
    if (this.tickId >= 0) {
      clearInterval(this.tickId);
      this.tickId = -1;
    }
  }

  private tick(): void {
    const now: number = Date.now();
    this.sampleAt.push(now);
    this.sampleBytes.push(this.windowBytes);
    this.windowBytes = 0;

    const cutoff: number = now - LIVE_WINDOW_MS;
    let drop: number = 0;
    while (drop < this.sampleAt.length && this.sampleAt[drop] < cutoff) {
      drop++;
    }
    if (drop > 0) {
      this.sampleAt = this.sampleAt.slice(drop);
      this.sampleBytes = this.sampleBytes.slice(drop);
    }

    let sum: number = 0;
    for (let i = 0; i < this.sampleBytes.length; i++) {
      sum += this.sampleBytes[i];
    }
    const span: number = Math.max(200, Math.min(LIVE_WINDOW_MS, now - this.windowStartAt));
    this.liveBps = Math.round(sum * 1000 / span);
    if (this.liveBps > this.peakBps) {
      this.peakBps = this.liveBps;
    }
    this.emit();
  }

  private snapshot(): SpeedSnapshot {
    let pct: number = 0;
    if (this.phase !== SpeedPhase.IDLE && this.phase !== SpeedPhase.DONE) {
      const raw: number = (Date.now() - this.phaseStartAt) * 100 / Math.max(1, this.phaseMs);
      pct = Math.min(99, Math.max(1, Math.round(raw)));
    } else if (this.phase === SpeedPhase.DONE) {
      pct = 100;
    }
    return {
      phase: this.phase,
      liveBps: this.liveBps,
      peakBps: this.peakBps,
      latencyMs: this.latencyMs,
      jitterMs: this.jitterMs,
      progress: pct,
      bytes: this.bytes,
      err: this.err
    };
  }

  private emit(): void {
    if (this.onProgress !== null) {
      this.onProgress(this.snapshot());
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
