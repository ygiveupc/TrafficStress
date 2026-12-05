/**
 * 网络深度诊断引擎
 *
 * 六阶段体检：本机链路 → DNS → TCP 时延/抖动 → 多站点 HTTP → 网关 → 目标端口组。
 * 每阶段独立计分（合计 100），失败项给出可操作的建议；任何一阶段异常不影响其它阶段。
 *
 * 约束：普通鸿蒙应用没有 ICMP/raw socket 权限，因此「时延」一律是 TCP 建连耗时。
 */

import { NetTools, TcpProbeResult, DnsResult, HttpProbeResult } from './NetTools';
import { NetInfo, SignalSnapshot } from './NetInfo';
import { LanScan, LanNet } from './LanScan';

/** 单项检查 */
export class DiagCheck {
  id: string = '';
  title: string = '';
  /** 运行中 / 通过 / 警告 / 失败 */
  status: string = '待检测';
  detail: string = '';
  score: number = 0;
  maxScore: number = 0;
  ms: number = 0;
}

/** 一次完整体检报告 */
export class DiagReport {
  startedAt: number = 0;
  finishedAt: number = 0;
  target: string = '';
  checks: DiagCheck[] = [];
  /** 时延采样（ms），用于画柱状走势 */
  samples: number[] = [];
  score: number = 0;
  verdict: string = '';
  suggestions: string[] = [];
  running: boolean = false;
}

/** 体检历史摘要（存首选项） */
export class DiagHistoryItem {
  at: number = 0;
  score: number = 0;
  verdict: string = '';
  target: string = '';
}

const DNS_NAMES: string[] = ['mirrors.cernet.edu.cn', 'www.baidu.com', 'example.com'];
const HTTP_URLS: string[] = [
  'https://mirrors.cernet.edu.cn/',
  'https://www.baidu.com/',
  'https://1.1.1.1/cdn-cgi/trace'
];
const PING_COUNT: number = 6;
const PING_PORT: number = 443;
const PORT_GROUP: number[] = [22, 80, 443, 8080, 8443];

function check(id: string, title: string, maxScore: number): DiagCheck {
  const c: DiagCheck = new DiagCheck();
  c.id = id;
  c.title = title;
  c.maxScore = maxScore;
  c.status = '待检测';
  return c;
}

function avg(list: number[]): number {
  if (list.length === 0) {
    return 0;
  }
  let sum: number = 0;
  for (let i = 0; i < list.length; i++) {
    sum += list[i];
  }
  return Math.round(sum / list.length);
}

export class DiagEngine {
  /** 深拷贝一份，保证 @State 能感知到阶段变化 */
  static copy(r: DiagReport): DiagReport {
    const out: DiagReport = new DiagReport();
    out.startedAt = r.startedAt;
    out.finishedAt = r.finishedAt;
    out.target = r.target;
    out.score = r.score;
    out.verdict = r.verdict;
    out.running = r.running;
    out.suggestions = r.suggestions.slice();
    out.samples = r.samples.slice();
    for (let i = 0; i < r.checks.length; i++) {
      const c: DiagCheck = new DiagCheck();
      c.id = r.checks[i].id;
      c.title = r.checks[i].title;
      c.status = r.checks[i].status;
      c.detail = r.checks[i].detail;
      c.score = r.checks[i].score;
      c.maxScore = r.checks[i].maxScore;
      c.ms = r.checks[i].ms;
      out.checks.push(c);
    }
    return out;
  }

  /** 跑一轮完整体检，每完成一步回调一次 */
  static async run(target: string, onUpdate: (r: DiagReport) => void): Promise<DiagReport> {
    const r: DiagReport = new DiagReport();
    r.startedAt = Date.now();
    r.target = target;
    r.running = true;
    r.checks = [
      check('link', '本机链路', 15),
      check('dns', 'DNS 解析', 15),
      check('rtt', 'TCP 时延 / 抖动', 25),
      check('http', '多站点 HTTP 可达', 20),
      check('gw', '网关可达', 10),
      check('port', '目标端口组', 15)
    ];
    onUpdate(DiagEngine.copy(r));

    // 1. 本机链路
    const cLink: DiagCheck = r.checks[0];
    cLink.status = '检测中';
    onUpdate(DiagEngine.copy(r));
    try {
      const snap: SignalSnapshot = await NetInfo.collect(false);
      if (!snap.available) {
        cLink.status = '失败';
        cLink.detail = '系统报告当前无可用网络';
      } else {
        const ip: string = snap.ipList.length > 0 ? snap.ipList[0] : '未读到 IP';
        cLink.detail = `${snap.bearer} · ${ip} · DNS ${snap.dnses.length} 个 · MTU ${snap.mtu}`;
        cLink.score = snap.dnses.length > 0 ? 15 : 11;
        cLink.status = snap.dnses.length > 0 ? '通过' : '警告';
        if (snap.proxy !== '') {
          cLink.detail += ` · 代理 ${snap.proxy}`;
        }
        if (snap.dnses.length === 0) {
          r.suggestions.push('系统未报告 DNS 服务器，域名解析可能依赖隐式配置，建议检查网络设置。');
        }
      }
    } catch (err) {
      cLink.status = '失败';
      cLink.detail = '读取链路信息失败';
    }
    onUpdate(DiagEngine.copy(r));

    // 2. DNS：三个域名并发解析，比对耗时与成功率
    const cDns: DiagCheck = r.checks[1];
    cDns.status = '检测中';
    onUpdate(DiagEngine.copy(r));
    const dnsTasks: Promise<DnsResult>[] = [];
    for (let i = 0; i < DNS_NAMES.length; i++) {
      dnsTasks.push(NetTools.resolve(DNS_NAMES[i]));
    }
    const dnsResults: DnsResult[] = await Promise.all(dnsTasks);
    let dnsOk: number = 0;
    let dnsMs: number = 0;
    const dnsDetail: string[] = [];
    for (let i = 0; i < dnsResults.length; i++) {
      if (dnsResults[i].ok) {
        dnsOk++;
        dnsMs += dnsResults[i].ms;
      }
      dnsDetail.push(`${DNS_NAMES[i]} ${dnsResults[i].ok ? dnsResults[i].ms + 'ms' : '失败'}`);
    }
    cDns.ms = dnsOk > 0 ? Math.round(dnsMs / dnsOk) : 0;
    cDns.status = dnsOk === DNS_NAMES.length ? '通过' : (dnsOk > 0 ? '警告' : '失败');
    cDns.score = dnsOk * 5;
    cDns.detail = dnsDetail.join(' · ');
    if (dnsOk < DNS_NAMES.length) {
      r.suggestions.push('部分域名解析失败，可换用公共 DNS（如 223.5.5.5 / 119.29.29.29）或在「DNS 查询」里对比解析结果。');
    }
    onUpdate(DiagEngine.copy(r));

    // 3. TCP 时延：多次采样，算最小/均值/抖动/丢包
    const cRtt: DiagCheck = r.checks[2];
    cRtt.status = '检测中';
    onUpdate(DiagEngine.copy(r));
    const okMs: number[] = [];
    let failed: number = 0;
    for (let i = 0; i < PING_COUNT; i++) {
      const p: TcpProbeResult = await NetTools.tcpProbe(target, PING_PORT, 4000);
      if (p.ok) {
        okMs.push(p.ms);
      } else {
        failed++;
      }
      r.samples = okMs.slice();
      onUpdate(DiagEngine.copy(r));
      if (i < PING_COUNT - 1) {
        await new Promise<void>((resolve: () => void) => setTimeout(resolve, 150));
      }
    }
    const loss: number = Math.round(failed * 100 / PING_COUNT);
    if (okMs.length === 0) {
      cRtt.status = '失败';
      cRtt.detail = `${target}:${PING_PORT} 全部握手失败`;
      r.suggestions.push(`到 ${target}:${PING_PORT} 的 TCP 握手全部失败：可能是目标不可达、端口关闭或本地防火墙拦截。`);
    } else {
      const mean: number = avg(okMs);
      let minMs: number = okMs[0];
      let maxMs: number = okMs[0];
      let jitterSum: number = 0;
      for (let i = 0; i < okMs.length; i++) {
        if (okMs[i] < minMs) {
          minMs = okMs[i];
        }
        if (okMs[i] > maxMs) {
          maxMs = okMs[i];
        }
        if (i > 0) {
          jitterSum += Math.abs(okMs[i] - okMs[i - 1]);
        }
      }
      const jitter: number = okMs.length > 1 ? Math.round(jitterSum / (okMs.length - 1)) : 0;
      cRtt.ms = mean;
      cRtt.detail = `最小 ${minMs} / 平均 ${mean} / 最大 ${maxMs} ms · 抖动 ${jitter}ms · 丢包 ${loss}%`;
      // 时延 25 分：成功率先扣，再按平均耗时给分
      let pts: number = Math.round((okMs.length / PING_COUNT) * 15);
      if (mean <= 80) {
        pts += 10;
      } else if (mean <= 200) {
        pts += 7;
      } else if (mean <= 500) {
        pts += 4;
      }
      cRtt.score = pts;
      cRtt.status = loss === 0 && mean <= 200 ? '通过' : '警告';
      if (loss > 0) {
        r.suggestions.push(`TCP 握手丢包 ${loss}%：持续丢包通常意味着链路拥塞或无线信号不稳，建议靠近路由器或换有线复测。`);
      }
      if (jitter > 80) {
        r.suggestions.push(`抖动 ${jitter}ms 偏大：对游戏/语音影响明显，建议排查后台下载和 Wi-Fi 干扰。`);
      }
    }
    onUpdate(DiagEngine.copy(r));

    // 4. HTTP：三个站点并发
    const cHttp: DiagCheck = r.checks[3];
    cHttp.status = '检测中';
    onUpdate(DiagEngine.copy(r));
    const httpTasks: Promise<HttpProbeResult>[] = [];
    for (let i = 0; i < HTTP_URLS.length; i++) {
      httpTasks.push(NetTools.httpProbe(HTTP_URLS[i], 8000));
    }
    const httpResults: HttpProbeResult[] = await Promise.all(httpTasks);
    let httpOk: number = 0;
    const httpDetail: string[] = [];
    for (let i = 0; i < httpResults.length; i++) {
      if (httpResults[i].ok) {
        httpOk++;
      }
      const short: string = HTTP_URLS[i].replace('https://', '').split('/')[0];
      httpDetail.push(`${short} ${httpResults[i].ok ? httpResults[i].code + '/' + httpResults[i].ms + 'ms' : '失败'}`);
    }
    cHttp.score = httpOk * 7;
    cHttp.status = httpOk === 3 ? '通过' : (httpOk > 0 ? '警告' : '失败');
    cHttp.detail = httpDetail.join(' · ');
    if (httpOk === 0) {
      r.suggestions.push('所有 HTTPS 站点都不可达，但 TCP/DNS 若正常，重点排查系统代理、证书时间或运营商拦截。');
    }
    onUpdate(DiagEngine.copy(r));

    // 5. 网关探活
    const cGw: DiagCheck = r.checks[4];
    cGw.status = '检测中';
    onUpdate(DiagEngine.copy(r));
    const net: LanNet | null = await LanScan.describe();
    if (net === null || net.gateway === '') {
      cGw.status = '警告';
      cGw.detail = '没读到网关地址（移动数据或网络未就绪时常见）';
      cGw.score = 5;
    } else {
      const gw: TcpProbeResult = await NetTools.tcpProbe(net.gateway, 80, 1500);
      const gw2: TcpProbeResult = await NetTools.tcpProbe(net.gateway, 443, 1500);
      const reachable: boolean = gw.ok || gw2.ok;
      cGw.status = reachable ? '通过' : '警告';
      cGw.score = reachable ? 10 : 4;
      cGw.ms = gw.ok ? gw.ms : gw2.ms;
      cGw.detail = `${net.gateway} · ${reachable ? '可达' : '80/443 均未响应（可能有管理隔离）'}`;
      if (!reachable) {
        r.suggestions.push('网关 80/443 未响应不一定是故障：很多路由器仅开放管理页的特定端口。可在「路由器监控」里看详细端口。');
      }
    }
    onUpdate(DiagEngine.copy(r));

    // 6. 目标端口组
    const cPort: DiagCheck = r.checks[5];
    cPort.status = '检测中';
    onUpdate(DiagEngine.copy(r));
    const portTasks: Promise<TcpProbeResult>[] = [];
    for (let i = 0; i < PORT_GROUP.length; i++) {
      portTasks.push(NetTools.tcpProbe(target, PORT_GROUP[i], 2500));
    }
    const portResults: TcpProbeResult[] = await Promise.all(portTasks);
    const openPorts: number[] = [];
    for (let i = 0; i < portResults.length; i++) {
      if (portResults[i].ok) {
        openPorts.push(PORT_GROUP[i]);
      }
    }
    cPort.score = openPorts.length === 0 ? 8 : (openPorts.length >= 2 ? 15 : 11);
    cPort.status = openPorts.length > 0 ? '通过' : '警告';
    cPort.detail = openPorts.length > 0
      ? `开放 ${openPorts.join(' / ')}`
      : '常用端口均未开放（仅表示这些端口不可达）';
    onUpdate(DiagEngine.copy(r));

    // 汇总
    let total: number = 0;
    for (let i = 0; i < r.checks.length; i++) {
      total += r.checks[i].score;
    }
    r.score = total;
    r.verdict = total >= 85 ? '网络状态优秀' : (total >= 65 ? '基本正常，有优化空间' : (total >= 40 ? '存在明显异常' : '网络严重异常'));
    if (r.suggestions.length === 0) {
      r.suggestions.push('各项检查均正常，暂无需要调整的地方。');
    }
    r.running = false;
    r.finishedAt = Date.now();
    onUpdate(DiagEngine.copy(r));
    return r;
  }
}
