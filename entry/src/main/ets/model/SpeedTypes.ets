/**
 * 网络测速 - 数据模型与展示工具
 *
 * 与「流量压测」的区别：
 *  - 压测：以消耗流量为目的，按额度长时间跑，看的是吞吐是否稳定。
 *  - 测速：以测出链路能力为目的，短时间（约 11 秒）分三段采样，
 *    输出下载 / 上传 / 延迟 / 抖动，对齐常见宽带测速工具的口径。
 *
 * 口径说明：速率单位统一用 Mbps（兆比特每秒，10^6 bit），
 * 这是运营商与测速工具的标准单位；同时给出 MB/s（1024 进制）便于和压测页对照。
 */

/** 测速阶段 */
export enum SpeedPhase {
  /** 空闲 */
  IDLE = 0,
  /** 测延迟（TCP 建连 RTT） */
  LATENCY = 1,
  /** 测下载 */
  DOWNLOAD = 2,
  /** 测上传 */
  UPLOAD = 3,
  /** 完成 */
  DONE = 4
}

/** 测速源 */
export interface SpeedSource {
  /** 展示名 */
  name: string;
  /** 下载地址 */
  url: string;
  /** 从 url 解析出的主机名（用于延迟采样） */
  host: string;
  /** 端口（443 / 80） */
  port: number;
  /** 备注 */
  note: string;
}

/** 实时进度快照（约 200ms 推送一次） */
export interface SpeedSnapshot {
  phase: SpeedPhase;
  /** 当前阶段实时速率（字节/秒） */
  liveBps: number;
  /** 本次测速峰值（字节/秒） */
  peakBps: number;
  /** 延迟（毫秒），未测出为 0 */
  latencyMs: number;
  /** 抖动（毫秒） */
  jitterMs: number;
  /** 当前阶段进度 1~99 */
  progress: number;
  /** 本次测速累计收发字节 */
  bytes: number;
  /** 错误或提示信息 */
  err: string;
}

/** 一次测速结果 */
export interface SpeedResult {
  /** 结束时间戳 */
  ts: number;
  /** 下载速率（Mbps），-1 表示未测出 */
  downMbps: number;
  /** 上传速率（Mbps），-1 表示未测出 */
  upMbps: number;
  /** 延迟（毫秒） */
  latencyMs: number;
  /** 抖动（毫秒） */
  jitterMs: number;
  /** 累计消耗字节 */
  bytes: number;
  /** 测速源名称 */
  sourceName: string;
  /** 测速源地址 */
  sourceUrl: string;
}

/** 字节/秒 → Mbps */
export function bpsToMbps(bps: number): number {
  return bps * 8 / 1000000;
}

/** Mbps 展示：小于 100 保留 1 位小数，否则取整 */
export function fmtMbps(v: number): string {
  if (v < 0) {
    return '—';
  }
  if (v >= 100) {
    return `${Math.round(v)}`;
  }
  return v.toFixed(1);
}

/** Mbps → MB/s（1024 进制，与压测页口径一致） */
export function mbpsToMBs(v: number): number {
  return v * 1000000 / 8 / 1048576;
}

/** 阶段文案 */
export function phaseText(p: SpeedPhase): string {
  switch (p) {
    case SpeedPhase.LATENCY:
      return '测量延迟';
    case SpeedPhase.DOWNLOAD:
      return '下载测速中';
    case SpeedPhase.UPLOAD:
      return '上传测速中';
    case SpeedPhase.DONE:
      return '测速完成';
    default:
      return '准备就绪';
  }
}

/** 按下载速率折算宽带档位 */
export function gradeText(downMbps: number): string {
  if (downMbps < 0) {
    return '未测出';
  }
  if (downMbps >= 500) {
    return '500M 及以上宽带水平';
  }
  if (downMbps >= 200) {
    return '200M ~ 300M 宽带水平';
  }
  if (downMbps >= 90) {
    return '100M 宽带水平';
  }
  if (downMbps >= 40) {
    return '50M 宽带水平';
  }
  if (downMbps >= 18) {
    return '20M 宽带水平';
  }
  if (downMbps >= 8) {
    return '10M 宽带水平';
  }
  return '低于 10M，网络较差';
}

/** 依据延迟与抖动给出体验建议 */
export function gradeAdvice(latencyMs: number, jitterMs: number): string {
  if (latencyMs <= 0) {
    return '延迟未能测出，可能是目标端口被拦截，可换一个测速源再试。';
  }
  if (latencyMs <= 20 && jitterMs <= 5) {
    return '延迟低、抖动小，游戏、视频会议、4K 串流都很稳。';
  }
  if (latencyMs <= 50) {
    return '延迟正常，日常网页、视频与在线办公无感。';
  }
  if (latencyMs <= 100) {
    return '延迟偏高，实时对战类游戏可能有感知，建议检查信号或换源。';
  }
  return '延迟较高，建议靠近路由器、切换频段或换一个测速源复测。';
}

/**
 * 从 URL 解析主机名与端口。
 * 只支持 http/https（与压测源保持一致），解析失败时返回空 host。
 */
export function parseSpeedSource(name: string, url: string, note: string): SpeedSource {
  const isHttps: boolean = url.indexOf('https://') === 0;
  let rest: string = url;
  if (url.indexOf('https://') === 0) {
    rest = url.substring(8);
  } else if (url.indexOf('http://') === 0) {
    rest = url.substring(7);
  }
  const slash: number = rest.indexOf('/');
  let hostPort: string = slash >= 0 ? rest.substring(0, slash) : rest;
  let port: number = isHttps ? 443 : 80;
  const colon: number = hostPort.indexOf(':');
  if (colon >= 0) {
    const p: number = parseInt(hostPort.substring(colon + 1));
    if (!isNaN(p) && p > 0) {
      port = p;
    }
    hostPort = hostPort.substring(0, colon);
  }
  return {
    name: name,
    url: url,
    host: hostPort,
    port: port,
    note: note
  };
}

/** 测速结果单行摘要（用于复制 / 分享） */
export function resultSummary(r: SpeedResult): string {
  const up: string = r.upMbps < 0 ? '未测出' : `${fmtMbps(r.upMbps)} Mbps`;
  return `下载 ${fmtMbps(r.downMbps)} Mbps / 上传 ${up} / 延迟 ${r.latencyMs} ms / ` +
    `抖动 ${r.jitterMs} ms / ${gradeText(r.downMbps)}`;
}
