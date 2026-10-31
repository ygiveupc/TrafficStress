/**
 * 流量压测 - 数据模型与格式化工具
 */

/** 压测任务状态 */
export enum StressState {
  /** 空闲 */
  IDLE = 0,
  /** 运行中 */
  RUNNING = 1,
  /** 已暂停 */
  PAUSED = 2,
  /** 已结束（达到额度 / 手动停止 / 异常） */
  FINISHED = 3
}

/** 结束原因 */
export enum StopReason {
  NONE = 0,
  /** 用户手动停止 */
  USER = 1,
  /** 达到设定流量额度（自动保护停止） */
  QUOTA = 2,
  /** 网络不可用 */
  NETWORK = 3,
  /** 应用切后台（系统策略，自动暂停保护） */
  BACKGROUND = 4,
  /** 连续异常 */
  ERROR = 5,
  /** 达到设定运行时长（自动停止） */
  DURATION = 6
}

/** 压测配置 */
export interface StressConfig {
  /** 目标消耗流量（字节） */
  quotaBytes: number;
  /** 并发请求数（1 ~ 32） */
  threads: number;
  /** 限速（字节/秒），0 表示不限速 */
  speedLimitBps: number;
  /** 主压测源地址（单源模式即唯一请求地址；记录展示用） */
  url: string;
  /**
   * 多源轮换列表：长度 > 1 时，每个请求在列表间轮换发起，
   * 分摊单站点压力、避免触发镜像站风控；为空或长度 1 时仅请求 url。
   */
  urls: string[];
  /** 最长运行时长（毫秒），0 表示不限时长，仅按流量额度停止 */
  durationMs: number;
}

/** 引擎快照：每 500ms 推送一次给 UI */
export interface EngineSnapshot {
  state: StressState;
  /** 累计已消耗流量（字节，应用内部统计） */
  totalBytes: number;
  /** 实时网速（字节/秒） */
  speedBps: number;
  /** 本次峰值网速（字节/秒） */
  peakBps: number;
  /** 有效运行时长（毫秒，暂停时冻结） */
  elapsedMs: number;
  /** 成功请求数 */
  okCount: number;
  /** 失败请求数 */
  failCount: number;
  /** 最近一次错误描述 */
  lastError: string;
  /** 当前配置的额度（字节） */
  quotaBytes: number;
  /** 剩余运行时长（毫秒），未启用时长限制时为 0 */
  remainingMs: number;
}

/** 一条压测记录 */
export interface StressRecord {
  /** 结束时间戳（毫秒） */
  ts: number;
  /** 总流量（字节） */
  bytes: number;
  /** 有效时长（毫秒） */
  durationMs: number;
  /** 平均速率（字节/秒） */
  avgBps: number;
  /** 峰值速率（字节/秒） */
  peakBps: number;
  okCount: number;
  failCount: number;
  reason: StopReason;
  /** 压测源地址 */
  url: string;
}

/** 系统并发上限保护：防止线程爆炸、CPU 过载、发烫 */
export const MAX_THREADS: number = 32;
/**
 * 单次请求响应体上限（字节）。
 * 不能用小分片：4MB 分片时 TCP 还处在慢启动爬坡阶段请求就结束了，
 * 实测同一源 4MB 分片只有 8MB/s，而连续下载可达 68MB/s。
 * 取 16MB 让每个连接有机会跑到线速；额度精度不受影响，
 * 因为计数是 dataReceive 流式累加，达到额度立即掐断连接。
 */
export const MAX_BYTES_PER_REQUEST: number = 16 * 1024 * 1024;

/** 字节数格式化（自动 B/KB/MB/GB） */
export function formatBytes(bytes: number): string {
  if (bytes < 1024) {
    return `${Math.round(bytes)} B`;
  }
  const kb: number = bytes / 1024;
  if (kb < 1024) {
    return `${kb.toFixed(1)} KB`;
  }
  const mb: number = kb / 1024;
  if (mb < 1024) {
    return `${mb.toFixed(2)} MB`;
  }
  return `${(mb / 1024).toFixed(2)} GB`;
}

/** 速率格式化（自动 B/s ~ MB/s，低于 1MB/s 时用 KB/s 更直观） */
export function formatSpeed(bps: number): string {
  if (bps < 1024) {
    return `${Math.round(bps)} B/s`;
  }
  const kbps: number = bps / 1024;
  if (kbps < 1024) {
    return `${kbps.toFixed(0)} KB/s`;
  }
  return `${(kbps / 1024).toFixed(2)} MB/s`;
}

/** 时长格式化（mm:ss / hh:mm:ss） */
export function formatDuration(ms: number): string {
  const totalSec: number = Math.floor(ms / 1000);
  const h: number = Math.floor(totalSec / 3600);
  const m: number = Math.floor((totalSec % 3600) / 60);
  const s: number = totalSec % 60;
  const mm: string = m < 10 ? `0${m}` : `${m}`;
  const ss: string = s < 10 ? `0${s}` : `${s}`;
  if (h > 0) {
    const hh: string = h < 10 ? `0${h}` : `${h}`;
    return `${hh}:${mm}:${ss}`;
  }
  return `${mm}:${ss}`;
}

/** 记录时间格式化（MM-dd HH:mm） */
export function formatRecordTime(ts: number): string {
  const d: Date = new Date(ts);
  const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
  return `${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function stopReasonText(reason: StopReason): string {
  switch (reason) {
    case StopReason.USER:
      return '手动停止';
    case StopReason.QUOTA:
      return '已达到设定额度，自动停止';
    case StopReason.NETWORK:
      return '网络不可用，已停止';
    case StopReason.BACKGROUND:
      return '切到后台，已自动暂停';
    case StopReason.ERROR:
      return '连续请求失败，已停止';
    case StopReason.DURATION:
      return '已达到设定时长，自动停止';
    default:
      return '正常结束';
  }
}
