/**
 * 高级网络查询服务
 *
 * 1. DNS over HTTPS：向三家公共 DoH 服务查询多种记录类型，比本机解析多一层交叉验证
 * 2. HTTP 标头检查：读取响应头并做安全头评分
 * 3. IP 档案：公网出口的地理/ASN 信息 + 本机链路隐私提示
 * 4. IPv6 检测：本机 v6 地址 / AAAA 解析 / 严格 IPv6 出口探测
 *
 * 全部走 HTTPS + 应用层 HTTP，不用 raw socket；外部 API 失败时保留可读的错误说明。
 */

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetInfo, SignalSnapshot } from './NetInfo';
import { NetTools, DnsResult } from './NetTools';

// ---------------- DNS over HTTPS ----------------

/** 一个 DoH 服务 */
export class DohServer {
  name: string = '';
  url: string = '';

  constructor(name: string, url: string) {
    this.name = name;
    this.url = url;
  }
}

/** 一条 DNS 记录 */
export class DnsAnswer {
  name: string = '';
  type: number = 0;
  ttl: number = 0;
  data: string = '';
}

/** 单台服务器的查询结果 */
export class DohResult {
  server: string = '';
  ok: boolean = false;
  status: number = 0;
  answers: DnsAnswer[] = [];
  ms: number = 0;
  err: string = '';
}

/** DoH JSON 响应结构（按需声明，避免 any） */
class DohJson {
  Status?: number;
  Answer?: DnsAnswer[];
}

export class DohQuery {
  /** 三家公共 DoH，Google / Cloudflare / 阿里 */
  static servers(): DohServer[] {
    return [
      new DohServer('Google', 'https://dns.google/resolve'),
      new DohServer('Cloudflare', 'https://cloudflare-dns.com/dns-query'),
      new DohServer('阿里 DNS', 'https://dns.alidns.com/resolve')
    ];
  }

  static async query(server: DohServer, name: string, type: string): Promise<DohResult> {
    const out: DohResult = new DohResult();
    out.server = server.name;
    const url: string = `${server.url}?name=${encodeURIComponent(name)}&type=${encodeURIComponent(type)}`;
    const got: HttpText = await AdvancedHttp.getText(url, 8000, {
      'Accept': 'application/dns-json',
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0'
    });
    out.ms = got.ms;
    if (!got.ok) {
      out.err = got.err;
      return out;
    }
    try {
      const json: DohJson = JSON.parse(got.body) as DohJson;
      out.status = json.Status !== undefined ? json.Status : 0;
      if (json.Answer !== undefined) {
        for (let i = 0; i < json.Answer.length; i++) {
          const a: DnsAnswer = json.Answer[i];
          if (a !== undefined && a.data !== undefined && a.data !== '') {
            // JSON 里缺字段时不能把 undefined 带进 UI，这里显式补齐默认值
            const safe: DnsAnswer = new DnsAnswer();
            safe.name = typeof a.name === 'string' ? a.name : name;
            safe.type = typeof a.type === 'number' ? a.type : 0;
            safe.ttl = typeof a.ttl === 'number' ? a.ttl : 0;
            safe.data = a.data;
            out.answers.push(safe);
          }
        }
      }
      out.ok = out.status === 0 && out.answers.length > 0;
      out.err = out.ok ? '' : (out.status === 3 ? '域名不存在 (NXDOMAIN)' : `状态 ${out.status}，无有效记录`);
    } catch (err) {
      const e = err as BusinessError;
      out.err = `解析响应失败：${e.message ?? '格式异常'}`;
    }
    return out;
  }

  /** 本机解析 + 三家 DoH 交叉对比 */
  static async compare(name: string, type: string): Promise<DohResult[]> {
    const servers: DohServer[] = DohQuery.servers();
    const tasks: Promise<DohResult>[] = [];
    for (let i = 0; i < servers.length; i++) {
      tasks.push(DohQuery.query(servers[i], name, type));
    }
    return await Promise.all(tasks);
  }
}

// ---------------- HTTP 文本请求 / 标头检查 ----------------

/** 简单文本响应 */
export class HttpText {
  ok: boolean = false;
  code: number = 0;
  body: string = '';
  ms: number = 0;
  err: string = '';
  headers: HeaderItem[] = [];
}

/** 一个响应头 */
export class HeaderItem {
  name: string = '';
  value: string = '';
}

/** 安全头检查结果 */
export class SecurityHeader {
  name: string = '';
  /** 为什么需要这个头 */
  why: string = '';
  present: boolean = false;
  detail: string = '';
  good: boolean = false;
}

/** 标头检查报告 */
export class HeaderReport {
  url: string = '';
  ok: boolean = false;
  code: number = 0;
  ms: number = 0;
  bytes: number = 0;
  headers: HeaderItem[] = [];
  security: SecurityHeader[] = [];
  score: number = 0;
  err: string = '';
  at: number = 0;
}

class AdvancedHttp {
  /** GET 文本，最多 maxBytes 字节 */
  static async getText(url: string, timeoutMs: number,
    header: Record<string, string>): Promise<HttpText> {
    const out: HttpText = new HttpText();
    const req = http.createHttp();
    const t0: number = Date.now();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        maxLimit: 24 * 1024,
        header: header
      });
      out.code = resp.responseCode as number;
      out.ok = out.code >= 200 && out.code < 400;
      out.body = typeof resp.result === 'string' ? resp.result : '';
      out.err = out.ok ? '' : `HTTP ${out.code}`;
      const hdr: Record<string, string> = resp.header as Record<string, string>;
      if (hdr !== undefined) {
        const keys: string[] = Object.keys(hdr);
        for (let i = 0; i < keys.length; i++) {
          const item: HeaderItem = new HeaderItem();
          item.name = keys[i];
          item.value = hdr[keys[i]];
          out.headers.push(item);
        }
      }
    } catch (err) {
      const e = err as BusinessError;
      out.err = `${e.code ?? 0}: ${e.message ?? '请求失败'}`;
    } finally {
      out.ms = Date.now() - t0;
      try {
        req.destroy();
      } catch (err) {
        // 忽略
      }
    }
    return out;
  }
}

/** 安全头规则 */
class HeaderRule {
  key: string = '';
  label: string = '';
  why: string = '';

  constructor(key: string, label: string, why: string) {
    this.key = key;
    this.label = label;
    this.why = why;
  }
}

const SECURITY_RULES: HeaderRule[] = [
  new HeaderRule('strict-transport-security', 'HSTS', '强制 HTTPS，防降级与中间人'),
  new HeaderRule('content-security-policy', 'CSP', '限制脚本来源，缓解 XSS'),
  new HeaderRule('x-content-type-options', 'X-Content-Type-Options', '禁止 MIME 嗅探'),
  new HeaderRule('x-frame-options', 'X-Frame-Options', '防点击劫持'),
  new HeaderRule('referrer-policy', 'Referrer-Policy', '控制来源信息外泄'),
  new HeaderRule('permissions-policy', 'Permissions-Policy', '限制浏览器能力调用')
];

export class HeaderChecker {
  static async check(rawUrl: string): Promise<HeaderReport> {
    const r: HeaderReport = new HeaderReport();
    r.url = rawUrl;
    r.at = Date.now();
    let url: string = rawUrl.trim();
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      url = `https://${url}`;
      r.url = url;
    }
    const got: HttpText = await AdvancedHttp.getText(url, 8000, {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36',
      'Accept': 'text/html,application/json;q=0.9,*/*;q=0.8'
    });
    r.ok = got.ok;
    r.code = got.code;
    r.ms = got.ms;
    r.bytes = got.body.length;
    r.err = got.err;

    // 响应头取 GET 的结果（HEAD 在部分站点被禁，GET 更通用）
    r.headers = got.headers;

    // 评分：6 个安全头，命中 1 个 10 分，基础分 40（能连通）
    let score: number = r.ok ? 40 : 0;
    for (let i = 0; i < SECURITY_RULES.length; i++) {
      const rule: HeaderRule = SECURITY_RULES[i];
      const s: SecurityHeader = new SecurityHeader();
      s.name = rule.label;
      s.why = rule.why;
      for (let j = 0; j < r.headers.length; j++) {
        if (r.headers[j].name.toLowerCase() === rule.key) {
          s.present = true;
          s.detail = r.headers[j].value.length > 70 ? r.headers[j].value.substring(0, 70) + '…' : r.headers[j].value;
          break;
        }
      }
      s.good = s.present;
      r.security.push(s);
      if (s.present) {
        score += 10;
      }
    }
    r.score = score;
    return r;
  }
}

// ---------------- IP 档案 ----------------

/** 公网 IP 查询返回 */
class IpApiJson {
  ip?: string;
  country_name?: string;
  region?: string;
  city?: string;
  org?: string;
  asn?: string;
  timezone?: string;
  error?: boolean;
}

class IpWhoTz {
  id?: string;
}

class IpWhoConn {
  isp?: string;
  asn?: string;
  org?: string;
}

class IpWhoJson {
  success?: boolean;
  ip?: string;
  country?: string;
  region?: string;
  city?: string;
  timezone?: IpWhoTz;
  connection?: IpWhoConn;
}

/** IP 档案报告 */
export class IpProfile {
  publicIp: string = '';
  country: string = '';
  region: string = '';
  city: string = '';
  isp: string = '';
  asn: string = '';
  timezone: string = '';
  source: string = '';
  localIps: string[] = [];
  dnses: string[] = [];
  proxy: string = '';
  bearer: string = '';
  notes: string[] = [];
  privacyScore: number = 0;
  at: number = 0;
}

export class IpProfiler {
  static async collect(): Promise<IpProfile> {
    const p: IpProfile = new IpProfile();
    p.at = Date.now();
    // 本机链路：本地地址 / DNS / 代理
    try {
      const snap: SignalSnapshot = await NetInfo.collect(false);
      p.localIps = snap.ipList.slice();
      p.dnses = snap.dnses.slice();
      p.proxy = snap.proxy;
      p.bearer = snap.bearer;
      if (snap.proxy !== '') {
        p.notes.push('检测到 HTTP 代理：公网站点看到的是代理出口，而非本机直连出口。');
      }
      if (p.dnses.length > 0) {
        p.notes.push(`系统 DNS：${p.dnses.slice(0, 3).join(' / ')}。想看它实际解析到哪里，可去「DNS 查询」交叉比对。`);
      }
    } catch (err) {
      p.notes.push('本机链路信息读取失败，仅显示公网侧结果。');
    }

    // 公网侧：ipapi.co → ipwho.is 兜底
    const a: HttpText = await AdvancedHttp.getText('https://ipapi.co/json/', 7000, {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0'
    });
    if (a.ok && a.body.indexOf('"ip"') >= 0 && a.body.indexOf('"error":true') < 0) {
      try {
        const j: IpApiJson = JSON.parse(a.body) as IpApiJson;
        p.publicIp = j.ip ?? '';
        p.country = j.country_name ?? '';
        p.region = j.region ?? '';
        p.city = j.city ?? '';
        p.isp = j.org ?? '';
        p.asn = j.asn ?? '';
        p.timezone = j.timezone ?? '';
        p.source = 'ipapi.co';
      } catch (err) {
        // 落到下一个源
      }
    }
    if (p.publicIp === '') {
      const b: HttpText = await AdvancedHttp.getText('https://ipwho.is/', 7000, {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0'
      });
      if (b.ok) {
        try {
          const j: IpWhoJson = JSON.parse(b.body) as IpWhoJson;
          if (j.success !== false) {
            p.publicIp = j.ip ?? '';
            p.country = j.country ?? '';
            p.region = j.region ?? '';
            p.city = j.city ?? '';
            p.timezone = j.timezone !== undefined ? (j.timezone.id ?? '') : '';
            p.isp = j.connection !== undefined ? (j.connection.isp ?? '') : '';
            p.asn = j.connection !== undefined ? (j.connection.asn ?? '') : '';
            p.source = 'ipwho.is';
          }
        } catch (err) {
          // 忽略
        }
      }
    }
    if (p.publicIp === '') {
      p.notes.push('公网 IP 查询失败：外部服务暂时不可达，或当前网络拦截了该请求。本机信息仍可见。');
    } else {
      if (p.publicIp.indexOf(':') >= 0) {
        p.notes.push('公网出口是 IPv6 地址，说明运营商已提供 IPv6。');
      }
      p.notes.push('公网地理库按 IP 段推断，城市级精度有限，不代表精确位置。');
    }

    // 隐私分：基础 100，代理/公网暴露扣，DNS 少扣
    let score: number = p.publicIp === '' ? 60 : 85;
    if (p.proxy !== '') {
      score -= 25;
    }
    if (p.dnses.length === 0) {
      score -= 10;
    }
    p.privacyScore = score < 0 ? 0 : score;
    return p;
  }
}

// ---------------- IPv6 检测 ----------------

/** IPv6 检测报告 */
export class Ipv6Report {
  localV6: string[] = [];
  aaaa: string[] = [];
  publicV6: string = '';
  reachable: boolean = false;
  detail: string = '';
  checks: string[] = [];
  at: number = 0;
}

export class Ipv6Checker {
  static async check(): Promise<Ipv6Report> {
    const r: Ipv6Report = new Ipv6Report();
    r.at = Date.now();

    // 1. 本机 IPv6 地址
    try {
      const snap: SignalSnapshot = await NetInfo.collect(false);
      for (let i = 0; i < snap.ipList.length; i++) {
        if (snap.ipList[i].indexOf(':') >= 0) {
          r.localV6.push(snap.ipList[i]);
        }
      }
    } catch (err) {
      // 忽略
    }
    r.checks.push(`本机 IPv6 地址：${r.localV6.length > 0 ? r.localV6.join(' / ') : '未分配到'}`);

    // 2. AAAA 解析（有 v6 地址不代表能走 v6）
    const dns: DnsResult = await NetTools.resolve('www.google.com');
    for (let i = 0; i < dns.addresses.length; i++) {
      if (dns.addresses[i].indexOf(':') >= 0) {
        r.aaaa.push(dns.addresses[i]);
      }
    }
    r.checks.push(`AAAA 解析：${r.aaaa.length > 0 ? r.aaaa.slice(0, 2).join(' / ') : '未返回 IPv6 记录'}`);

    // 3. 严格 IPv6 出口探测：这台主机只有 AAAA 记录
    const got: HttpText = await AdvancedHttp.getText('https://ipv6.ipify.org?format=json', 7000, {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0'
    });
    if (got.ok && got.body.indexOf('"ip"') >= 0) {
      try {
        const j: IpApiJson = JSON.parse(got.body) as IpApiJson;
        r.publicV6 = j.ip ?? '';
      } catch (err) {
        // 忽略
      }
    }
    r.reachable = r.publicV6.indexOf(':') >= 0;
    r.checks.push(`IPv6 出口探测：${r.reachable ? r.publicV6 : '未通过（该站点只有 IPv6 记录，连不上说明暂无 IPv6 出口）'}`);

    // 4. 结论
    if (r.reachable) {
      r.detail = 'IPv6 端到端可用：本机有 v6 地址，且能通过 IPv6 访问公网。';
    } else if (r.localV6.length > 0) {
      r.detail = '本机有 IPv6 地址，但没有 IPv6 公网出口——常见于运营商只分配内网 v6 或路由器未开 IPv6 转发。';
    } else {
      r.detail = '当前网络未启用 IPv6。可检查路由器 IPv6 开关，或联系运营商确认。';
    }
    return r;
  }
}
