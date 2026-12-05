/**
 * 局域网资产发现（高级版）
 *
 * 普通应用拿不到 ARP 表、没有 ICMP 权限，所以用「TCP 握手」判活：
 *  1. 三档扫描配置：快速 / 标准 / 深度（端口数与超时不同）
 *  2. 在线设备补采多次 RTT，算抖动
 *  3. 对开放 Web 端口的设备读取 Server 头与 HTML 标题，猜设备/品牌
 *  4. 与上次扫描结果对比，标出新增与消失的设备
 *  5. 支持自定义网段前缀、并发数、单台设备重扫
 *
 * 边界：只扫本机 /24（或用户手填的同格式前缀），不跨网段、不爆破口令。
 */

import { connection, http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetTools, TcpProbeResult } from './NetTools';

/** 扫到的一台设备 */
export class LanHost {
  ip: string = '';
  /** 首次判活的建连耗时（毫秒） */
  ms: number = 0;
  /** 多次 RTT 采样 */
  rtts: number[] = [];
  /** 开放端口 */
  ports: number[] = [];
  /** 设备类型猜测 */
  kind: string = '';
  /** 指纹：HTTP Server 头 */
  server: string = '';
  /** 指纹：页面标题 */
  title: string = '';
  /** 指纹猜出的品牌 */
  brand: string = '';
  /** 本次扫描是否新出现 */
  isNew: boolean = false;
  /** 用户自定义备注名 */
  alias: string = '';
  /** 发现时间 */
  seenAt: number = 0;
}

/** 本机所在网段信息 */
export class LanNet {
  ip: string = '';
  prefix: number = 24;
  /** 网段前缀，如 192.168.1. */
  base: string = '';
  gateway: string = '';
  label: string = '';
}

/** 扫描档位 */
export class LanScanOptions {
  /** 快速 / 标准 / 深度 */
  profile: string = '标准';
  /** 判活端口 */
  quickPorts: number[] = [80, 443, 53];
  /** 在线后补探的服务端口 */
  extraPorts: number[] = [22, 445, 3389, 8080, 554, 9100];
  /** 并发 worker 数 */
  concurrency: number = 32;
  /** 是否读 Web 指纹 */
  fingerprint: boolean = true;
}

/** 端口 → 中文名 */
export function portName(p: number): string {
  switch (p) {
    case 21:
      return 'FTP';
    case 22:
      return 'SSH';
    case 23:
      return 'Telnet';
    case 53:
      return 'DNS';
    case 80:
      return 'HTTP';
    case 123:
      return 'NTP';
    case 139:
      return 'NetBIOS';
    case 443:
      return 'HTTPS';
    case 445:
      return 'SMB';
    case 554:
      return 'RTSP';
    case 1433:
      return 'MSSQL';
    case 1900:
      return 'UPnP';
    case 3306:
      return 'MySQL';
    case 3389:
      return 'RDP';
    case 5000:
      return 'NAS';
    case 5353:
      return 'mDNS';
    case 5432:
      return 'PostgreSQL';
    case 8080:
      return 'HTTP 备用';
    case 8443:
      return 'HTTPS 备用';
    case 8888:
      return '应用管理';
    case 9100:
      return '打印';
    case 10000:
      return 'Webmin';
    default:
      return `${p}`;
  }
}

/** 按档位生成扫描配置 */
export function scanOptions(profile: string, concurrency: number): LanScanOptions {
  const o: LanScanOptions = new LanScanOptions();
  o.profile = profile;
  o.concurrency = concurrency;
  if (profile === '快速') {
    o.quickPorts = [80, 443, 53];
    o.extraPorts = [22, 445, 8080];
  } else if (profile === '深度') {
    o.quickPorts = [80, 443, 53, 22, 445, 8080, 8443, 554, 9100, 1900];
    o.extraPorts = [21, 23, 123, 139, 1433, 3306, 3389, 5000, 5353, 5432, 8888, 10000];
  } else {
    o.quickPorts = [80, 443, 53];
    o.extraPorts = [22, 445, 3389, 8080, 554, 9100];
  }
  return o;
}

/** 品牌指纹规则 */
class BrandRule {
  brand: string = '';
  keys: string[] = [];

  constructor(brand: string, keys: string[]) {
    this.brand = brand;
    this.keys = keys;
  }
}

const BRANDS: BrandRule[] = [
  new BrandRule('TP-LINK', ['tp-link', 'tplink']),
  new BrandRule('小米 / Redmi', ['miwifi', 'xiaomi', 'mi router', 'miui']),
  new BrandRule('华为 / 荣耀', ['huawei', 'honor', 'hilink']),
  new BrandRule('OpenWrt', ['openwrt', 'luci', 'uhttpd']),
  new BrandRule('MikroTik', ['mikrotik', 'routeros']),
  new BrandRule('群晖 Synology', ['synology', 'diskstation']),
  new BrandRule('威联通 QNAP', ['qnap']),
  new BrandRule('海康威视', ['hikvision', 'isapi']),
  new BrandRule('大华股份', ['dahua', 'bigdahua']),
  new BrandRule('NETGEAR', ['netgear', 'readyNAS']),
  new BrandRule('华硕 ASUS', ['asus', 'rt-ax', 'rt-ac']),
  new BrandRule('腾达 Tenda', ['tenda']),
  new BrandRule('水星 MERCURY', ['mercury']),
  new BrandRule('爱快 iKuai', ['ikuai']),
  new BrandRule('Samba / Windows', ['samba', 'microsoft-iis', 'windows']),
  new BrandRule('nginx', ['nginx']),
  new BrandRule('Apache', ['apache']),
  new BrandRule('Node.js / Express', ['express', 'node.js'])
];

function guessKind(ports: number[], isGateway: boolean, brand: string): string {
  if (ports.indexOf(554) >= 0) {
    return '摄像头 / 监控';
  }
  if (ports.indexOf(9100) >= 0) {
    return '打印机';
  }
  if (isGateway) {
    return '路由器 / 网关';
  }
  if (brand !== '') {
    return brand;
  }
  if (ports.indexOf(445) >= 0) {
    return 'Windows 电脑 / NAS';
  }
  if (ports.indexOf(3389) >= 0) {
    return '远程桌面主机';
  }
  if (ports.indexOf(22) >= 0) {
    return 'Linux / 服务器';
  }
  if (ports.indexOf(1900) >= 0 || ports.indexOf(5353) >= 0) {
    return 'IoT / 发现服务设备';
  }
  if (ports.indexOf(53) >= 0) {
    return 'DNS / 路由器';
  }
  if (ports.indexOf(80) >= 0 || ports.indexOf(443) >= 0) {
    return '带网页的设备';
  }
  return '在线设备';
}

function brandOf(text: string): string {
  const hay: string = text.toLowerCase();
  for (let i = 0; i < BRANDS.length; i++) {
    for (let j = 0; j < BRANDS[i].keys.length; j++) {
      if (hay.indexOf(BRANDS[i].keys[j]) >= 0) {
        return BRANDS[i].brand;
      }
    }
  }
  return '';
}

function pickTitle(html: string): string {
  const lower: string = html.toLowerCase();
  const s: number = lower.indexOf('<title');
  if (s < 0) {
    return '';
  }
  const gt: number = lower.indexOf('>', s);
  const e: number = lower.indexOf('</title', gt);
  if (gt < 0 || e < 0 || e <= gt + 1) {
    return '';
  }
  const title: string = html.substring(gt + 1, e).trim();
  return title.length > 80 ? title.substring(0, 80) : title;
}

export class LanScan {
  private static running: boolean = false;

  static cancel(): void {
    LanScan.running = false;
  }

  static isRunning(): boolean {
    return LanScan.running;
  }

  /** 读本机所在网段（含网关） */
  static async describe(): Promise<LanNet | null> {
    try {
      const props: connection.ConnectionProperties =
        await connection.getConnectionProperties(await connection.getDefaultNet());
      const net: LanNet = new LanNet();
      let ipv4: string = '';
      let prefix: number = 24;
      for (let i = 0; i < props.linkAddresses.length; i++) {
        const la: connection.LinkAddress = props.linkAddresses[i];
        const addr: string = la.address.address;
        if (addr.indexOf('.') < 0) {
          continue;
        }
        if (la.prefixLength > 0 && la.prefixLength <= 32) {
          ipv4 = addr;
          prefix = la.prefixLength;
          break;
        }
      }
      if (ipv4 === '') {
        return null;
      }
      let gwFound: string = '';
      for (let i = 0; i < props.routes.length; i++) {
        const r: connection.RouteInfo = props.routes[i];
        if (r.gateway === undefined) {
          continue;
        }
        const gw: string = r.gateway.address;
        if (gw.indexOf('.') <= 0) {
          continue;
        }
        if (r.isDefaultRoute) {
          gwFound = gw;
          break;
        }
        if (gwFound === '') {
          gwFound = gw;
        }
      }
      if (gwFound === '') {
        gwFound = ipv4.substring(0, ipv4.lastIndexOf('.') + 1) + '1';
      }
      net.gateway = gwFound;
      const dot: number = ipv4.lastIndexOf('.');
      net.ip = ipv4;
      net.prefix = prefix;
      net.base = ipv4.substring(0, dot + 1);
      net.label = `${net.base}0/${prefix >= 24 ? 24 : prefix}`;
      return net;
    } catch (err) {
      const e = err as BusinessError;
      console.error(`LanScan.describe failed: ${e.message}`);
      return null;
    }
  }

  /** 扫 1~254（网段取 LanNet.base）。 */
  static async scan(net: LanNet, opts: LanScanOptions, previous: string[],
    onFound: (h: LanHost) => void,
    onProgress: (done: number, total: number) => void): Promise<LanHost[]> {
    LanScan.running = true;
    const base: string = net.base;
    const total: number = 254;
    const found: LanHost[] = [];
    let next: number = 1;
    let done: number = 0;

    const work = async (): Promise<void> => {
      while (next <= total && LanScan.running) {
        const host: number = next;
        next++;
        const ip: string = `${base}${host}`;
        const h: LanHost | null = await LanScan.probeHost(ip, net.gateway, opts);
        done++;
        if (h !== null) {
          h.isNew = previous.indexOf(ip) < 0;
          found.push(h);
          onFound(h);
        }
        if (done % 4 === 0 || done === total) {
          onProgress(done, total);
        }
      }
    };

    const workers: Promise<void>[] = [];
    for (let i = 0; i < opts.concurrency; i++) {
      workers.push(work());
    }
    await Promise.all(workers);
    LanScan.running = false;
    onProgress(done, total);
    found.sort((a: LanHost, b: LanHost) => LanScan.ipNum(a.ip) - LanScan.ipNum(b.ip));
    return found;
  }

  /** 单独重扫一台（比全量快，用于设备详情里的复测） */
  static async reprobe(ip: string, gateway: string, opts: LanScanOptions): Promise<LanHost | null> {
    return await LanScan.probeHost(ip, gateway, opts);
  }

  private static ipNum(ip: string): number {
    const parts: string[] = ip.split('.');
    if (parts.length < 4) {
      return 0;
    }
    return Number.parseInt(parts[3], 10);
  }

  /** 判活 → 补端口 → 多次 RTT → HTTP 指纹 */
  private static async probeHost(ip: string, gateway: string, opts: LanScanOptions): Promise<LanHost | null> {
    const timeout: number = opts.profile === '深度' ? 450 : 350;
    const ports: number[] = [];
    let firstMs: number = 0;
    for (let i = 0; i < opts.quickPorts.length; i++) {
      const r: TcpProbeResult = await NetTools.tcpProbe(ip, opts.quickPorts[i], timeout);
      if (r.ok) {
        ports.push(opts.quickPorts[i]);
        if (firstMs === 0) {
          firstMs = r.ms;
        }
      }
    }
    if (ports.length === 0) {
      return null;
    }
    for (let i = 0; i < opts.extraPorts.length; i++) {
      const r: TcpProbeResult = await NetTools.tcpProbe(ip, opts.extraPorts[i], 250);
      if (r.ok) {
        ports.push(opts.extraPorts[i]);
      }
    }
    ports.sort((a: number, b: number) => a - b);

    // 用最快的端口做 3 次 RTT 采样
    const rtts: number[] = [firstMs];
    for (let i = 0; i < 2; i++) {
      const r: TcpProbeResult = await NetTools.tcpProbe(ip, ports[0], 500);
      if (r.ok) {
        rtts.push(r.ms);
      }
    }

    let server: string = '';
    let title: string = '';
    if (opts.fingerprint) {
      const webPorts: number[] = [80, 8080, 443, 8443, 5000, 8888, 10000];
      for (let i = 0; i < webPorts.length; i++) {
        if (ports.indexOf(webPorts[i]) < 0) {
          continue;
        }
        const fp: string[] = await LanScan.httpFingerprint(ip, webPorts[i]);
        server = fp[0];
        title = fp[1];
        if (server !== '' || title !== '') {
          break;
        }
      }
    }

    const brand: string = brandOf(`${server} ${title}`);
    const h: LanHost = new LanHost();
    h.ip = ip;
    h.ms = firstMs;
    h.rtts = rtts;
    h.ports = ports;
    h.server = server;
    h.title = title;
    h.brand = brand;
    h.kind = guessKind(ports, ip === gateway, brand);
    h.seenAt = Date.now();
    return h;
  }

  /** 读一台设备的 Web 指纹：Server 头 + <title>，只取首页几 KB */
  private static async httpFingerprint(ip: string, port: number): Promise<string[]> {
    const req = http.createHttp();
    const scheme: string = (port === 443 || port === 8443) ? 'https' : 'http';
    try {
      const resp: http.HttpResponse = await req.request(`${scheme}://${ip}:${port}/`, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        connectTimeout: 800,
        readTimeout: 1000,
        maxLimit: 16 * 1024,
        header: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0'
        }
      });
      const hdr: Record<string, string> = resp.header as Record<string, string>;
      let server: string = '';
      if (hdr !== undefined) {
        const v: string | undefined = hdr['server'];
        if (v !== undefined) {
          server = v;
        }
      }
      const body: string = typeof resp.result === 'string' ? resp.result : '';
      return [server, pickTitle(body)];
    } catch (err) {
      return ['', ''];
    } finally {
      try {
        req.destroy();
      } catch (err) {
        // 忽略
      }
    }
  }
}
