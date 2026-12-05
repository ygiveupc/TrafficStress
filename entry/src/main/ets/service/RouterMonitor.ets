/**
 * 路由器状态监控
 *
 * 普通应用拿不到路由器后台（CPU / 内存 / 在线终端数要登录管理页才有），
 * 但「网关」这个网络出口本身是能观测的。本工具做四件事：
 *   1. 从系统网络接口读出网关 IP、本机 IP、DNS
 *   2. 对网关的常见服务端口做 TCP 握手，判断在线/离线、管理页是否可达
 *   3. 用建连耗时近似往返时延，连续采样算抖动、丢包、健康度
 *   4. 状态变化写入本地事件时间线
 *
 * 边界：不登录路由器、不试口令、不跨网段，只探本机所在的网关。
 *  latency 是 TCP 握手耗时，不是 ICMP ping（鸿蒙不开放 raw socket）。
 */

import { preferences } from '@kit.ArkData';
import { connection } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetTools, TcpProbeResult } from './NetTools';
import { LanNet } from './LanScan';

/** 一个被探测的网关服务端口 */
export class RouterPortDef {
  port: number = 0;
  name: string = '';

  constructor(port: number, name: string) {
    this.port = port;
    this.name = name;
  }
}

/** 端口探测结果（UI 上做成一排状态灯） */
export class RouterPortState {
  port: number = 0;
  name: string = '';
  open: boolean = false;
  ms: number = 0;
}

/** 一次采样的完整快照（含基于历史的统计） */
export class RouterStatus {
  gateway: string = '';
  localIp: string = '';
  subnet: string = '';
  /** 在线 / 离线 / 未识别网关 */
  state: string = '未识别网关';
  online: boolean = false;
  /** 本次建连耗时（毫秒），近似 RTT */
  latency: number = 0;
  /** 与上一次采样的差值 */
  jitter: number = 0;
  /** 采样失败率（%） */
  loss: number = 0;
  avgMs: number = 0;
  minMs: number = 0;
  maxMs: number = 0;
  samples: number = 0;
  /** Web 管理页（80 / 443 / 8080）是否可达 */
  webAdmin: boolean = false;
  ports: RouterPortState[] = [];
  dns: string[] = [];
  /** 0~100 健康度 */
  score: number = 0;
  /** 极佳 / 良好 / 一般 / 较差 / 离线 */
  level: string = '离线';
  checkedAt: number = 0;
}

/** 状态变化事件（本地时间线） */
export class RouterEvent {
  at: number = 0;
  /** offline / online / slow / normal / start / stop */
  kind: string = '';
  text: string = '';
}

/** 网关上常见的服务端口 */
const CHECKS: RouterPortDef[] = [
  new RouterPortDef(80, 'Web 管理'),
  new RouterPortDef(443, 'HTTPS'),
  new RouterPortDef(53, 'DNS'),
  new RouterPortDef(8080, '备用管理'),
  new RouterPortDef(22, 'SSH')
];
const PROBE_TIMEOUT: number = 600;

export class RouterMonitor {
  /**
   * 采样一次。
   * @param net    本机网段（含网关）
   * @param history 历史延迟序列：成功为毫秒数，失败为 -1（含本次）
   */
  static async probe(net: LanNet, history: number[]): Promise<RouterStatus> {
    const s: RouterStatus = new RouterStatus();
    s.gateway = net.gateway;
    s.localIp = net.ip;
    s.subnet = net.label;
    s.checkedAt = Date.now();
    s.dns = await RouterMonitor.readDns();

    if (net.gateway === '') {
      s.state = '未识别网关';
      s.level = '离线';
      return s;
    }

    // 并发探五个端口，谁先通用谁的最短耗时当作 RTT
    const tasks: Promise<RouterPortState>[] = [];
    for (let i = 0; i < CHECKS.length; i++) {
      tasks.push(RouterMonitor.probeOne(net.gateway, CHECKS[i]));
    }
    const results: RouterPortState[] = await Promise.all(tasks);
    s.ports = results;

    let best: number = 0;
    for (let i = 0; i < results.length; i++) {
      const p: RouterPortState = results[i];
      if (p.open) {
        if (best === 0 || p.ms < best) {
          best = p.ms;
        }
        if (p.port === 80 || p.port === 443 || p.port === 8080) {
          s.webAdmin = true;
        }
      }
    }
    s.online = best > 0;
    s.latency = best;
    s.state = s.online ? '在线' : '不可达';

    // 历史统计（把本次也放进去，页面传进来的是「截至上一次」的序列）
    const series: number[] = history.slice();
    series.push(s.online ? s.latency : -1);
    s.samples = series.length;
    let ok: number = 0;
    let sum: number = 0;
    let min: number = 0;
    let max: number = 0;
    for (let i = 0; i < series.length; i++) {
      const v: number = series[i];
      if (v >= 0) {
        ok++;
        sum += v;
        if (min === 0 || v < min) {
          min = v;
        }
        if (v > max) {
          max = v;
        }
      }
    }
    s.loss = series.length > 0 ? Math.round((series.length - ok) * 100 / series.length) : 0;
    s.avgMs = ok > 0 ? Math.round(sum / ok) : 0;
    s.minMs = min;
    s.maxMs = max;
    if (series.length >= 2 && s.latency > 0) {
      const prev: number = series[series.length - 2];
      if (prev >= 0) {
        s.jitter = Math.abs(s.latency - prev);
      }
    }

    s.score = RouterMonitor.calcScore(s);
    s.level = RouterMonitor.levelOf(s.score, s.online);
    return s;
  }

  private static async probeOne(gateway: string, def: RouterPortDef): Promise<RouterPortState> {
    const out: RouterPortState = new RouterPortState();
    out.port = def.port;
    out.name = def.name;
    const r: TcpProbeResult = await NetTools.tcpProbe(gateway, def.port, PROBE_TIMEOUT);
    out.open = r.ok;
    out.ms = r.ok ? r.ms : 0;
    return out;
  }

  private static async readDns(): Promise<string[]> {
    const list: string[] = [];
    try {
      const props: connection.ConnectionProperties =
        await connection.getConnectionProperties(await connection.getDefaultNet());
      for (let i = 0; i < props.dnses.length; i++) {
        const d: string = props.dnses[i].address;
        // 有些网络会返回一个 '*' 占位项，过滤掉无效值
        if (d !== '' && d !== '*' && list.indexOf(d) < 0) {
          list.push(d);
        }
      }
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RouterMonitor.readDns failed: ${e.message}`);
    }
    return list;
  }

  private static calcScore(s: RouterStatus): number {
    if (!s.online) {
      return 0;
    }
    let score: number = 40;
    if (s.latency <= 10) {
      score += 30;
    } else if (s.latency <= 30) {
      score += 25;
    } else if (s.latency <= 80) {
      score += 15;
    } else if (s.latency <= 150) {
      score += 8;
    }
    if (s.loss === 0) {
      score += 20;
    } else if (s.loss < 5) {
      score += 14;
    } else if (s.loss < 20) {
      score += 6;
    }
    if (s.webAdmin) {
      score += 10;
    }
    return Math.min(100, score);
  }

  private static levelOf(score: number, online: boolean): string {
    if (!online) {
      return '离线';
    }
    if (score >= 90) {
      return '极佳';
    }
    if (score >= 75) {
      return '良好';
    }
    if (score >= 50) {
      return '一般';
    }
    return '较差';
  }
}

/** 事件与历史延迟的本地持久化 */
const STORE_NAME: string = 'router_monitor';
const KEY_EVENTS: string = 'events';
const KEY_HISTORY: string = 'history';
const MAX_EVENTS: number = 40;

export class RouterStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    RouterStore.ctx = ctx;
  }

  private static async getStore(): Promise<preferences.Preferences> {
    if (RouterStore.ctx === null) {
      throw new Error('RouterStore 未初始化');
    }
    return await preferences.getPreferences(RouterStore.ctx, STORE_NAME);
  }

  static async loadEvents(): Promise<RouterEvent[]> {
    try {
      const store: preferences.Preferences = await RouterStore.getStore();
      const raw: string = (await store.get(KEY_EVENTS, '')) as string;
      return raw === '' ? [] : JSON.parse(raw) as RouterEvent[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RouterStore.loadEvents failed: ${e.message}`);
      return [];
    }
  }

  static async addEvent(kind: string, text: string): Promise<void> {
    try {
      const store: preferences.Preferences = await RouterStore.getStore();
      const list: RouterEvent[] = await RouterStore.loadEvents();
      const ev: RouterEvent = new RouterEvent();
      ev.at = Date.now();
      ev.kind = kind;
      ev.text = text;
      list.unshift(ev);
      const trimmed: RouterEvent[] = list.length > MAX_EVENTS ? list.slice(0, MAX_EVENTS) : list;
      await store.put(KEY_EVENTS, JSON.stringify(trimmed));
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RouterStore.addEvent failed: ${e.message}`);
    }
  }

  static async clearEvents(): Promise<void> {
    try {
      const store: preferences.Preferences = await RouterStore.getStore();
      await store.put(KEY_EVENTS, '[]');
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RouterStore.clearEvents failed: ${e.message}`);
    }
  }

  static async loadHistory(): Promise<number[]> {
    try {
      const store: preferences.Preferences = await RouterStore.getStore();
      const raw: string = (await store.get(KEY_HISTORY, '')) as string;
      return raw === '' ? [] : JSON.parse(raw) as number[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RouterStore.loadHistory failed: ${e.message}`);
      return [];
    }
  }

  static async saveHistory(values: number[]): Promise<void> {
    try {
      const store: preferences.Preferences = await RouterStore.getStore();
      await store.put(KEY_HISTORY, JSON.stringify(values));
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RouterStore.saveHistory failed: ${e.message}`);
    }
  }
}
