/**
 * 局域网扫描
 *
 * 思路：普通应用拿不到 ARP 表，也没有 ICMP 权限，所以用「TCP 握手」来判断
 * 一个内网地址是否有人——对常见服务端口（80/443）发一次连接请求，
 * 能连上就说明这台设备在线，顺带把其它常见端口也探一遍，用来猜设备类型。
 *
 * 范围：只扫本机所在的那个 /24（255 个地址），不跨网段、不做端口轰炸，
 * 用于看看自家网络里都连了些什么。
 */

import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetTools, TcpProbeResult } from './NetTools';

/** 扫到的一台设备 */
export class LanHost {
  ip: string = '';
  /** 建连耗时（毫秒），越小越近 */
  ms: number = 0;
  /** 探到的开放端口 */
  ports: number[] = [];
  /** 猜测的设备类型 */
  kind: string = '';
}

/** 本机所在网段信息 */
export class LanNet {
  /** 本机 IPv4 */
  ip: string = '';
  prefix: number = 24;
  /** 网段前缀，如 192.168.1. */
  base: string = '';
  gateway: string = '';
  /** 网段描述，如 192.168.1.0/24 */
  label: string = '';
}

/** 先快速探这几个端口判断是否在线（80/443 覆盖大多数设备，53 覆盖纯 DNS/路由器） */
const QUICK_PORTS: number[] = [80, 443, 53];
/** 在线后再补探这些，用于猜类型 */
const EXTRA_PORTS: number[] = [22, 445, 3389, 8080, 53, 554, 9100];
const QUICK_TIMEOUT: number = 350;
const EXTRA_TIMEOUT: number = 250;
const CONCURRENCY: number = 32;

/** 端口 → 中文名，UI 上显示更直观 */
export function portName(p: number): string {
  switch (p) {
    case 80:
      return 'HTTP';
    case 443:
      return 'HTTPS';
    case 22:
      return 'SSH';
    case 445:
      return 'SMB';
    case 3389:
      return 'RDP';
    case 8080:
      return 'HTTP 备用';
    case 53:
      return 'DNS';
    case 554:
      return 'RTSP';
    case 9100:
      return '打印';
    case 8443:
      return 'HTTPS 备用';
    default:
      return `${p}`;
  }
}

function guessKind(ports: number[], isGateway: boolean): string {
  if (ports.indexOf(554) >= 0) {
    return '摄像头 / 监控';
  }
  if (ports.indexOf(9100) >= 0) {
    return '打印机';
  }
  if (isGateway) {
    return '路由器 / 网关';
  }
  if (ports.indexOf(445) >= 0) {
    return 'Windows 电脑';
  }
  if (ports.indexOf(3389) >= 0) {
    return 'Windows 远程桌面';
  }
  if (ports.indexOf(22) >= 0) {
    return 'Linux / 服务器';
  }
  if (ports.indexOf(53) >= 0) {
    return 'DNS / 路由器';
  }
  if (ports.indexOf(80) >= 0 || ports.indexOf(443) >= 0) {
    return '带网页的设备';
  }
  return '在线设备';
}

export class LanScan {
  private static running: boolean = false;

  /** 停止正在进行的扫描 */
  static cancel(): void {
    LanScan.running = false;
  }

  static isRunning(): boolean {
    return LanScan.running;
  }

  /** 读本机所在网段（含网关），读不到返回 null */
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
        // 只认 IPv4：局域网扫描用不到 v6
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
      // 网关：优先默认路由，否则退而取任意带网关的 IPv4 路由。
      // 实测模拟器以太网里 isDefaultRoute=false 但 hasGateway=true，
      // 只认默认路由会读不到网关（真机一般两者都为 true）。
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
        // 最后兜底：同网段 .1（多数家用路由器都在这个地址）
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

  /**
   * 扫本网段的 1~254。
   * @param onFound 每发现一台在线设备回调一次（增量出结果，不用等全扫完）
   * @param onProgress 进度回调（done/total）
   */
  static async scan(net: LanNet,
    onFound: (h: LanHost) => void,
    onProgress: (done: number, total: number) => void): Promise<LanHost[]> {
    LanScan.running = true;
    const total: number = 254;
    const found: LanHost[] = [];
    let next: number = 1;
    let done: number = 0;

    const work = async (): Promise<void> => {
      while (next <= total && LanScan.running) {
        const host: number = next;
        next++;
        const ip: string = `${net.base}${host}`;
        const h: LanHost | null = await LanScan.probeHost(ip, net.gateway);
        done++;
        if (h !== null) {
          found.push(h);
          onFound(h);
        }
        // 每 4 个报一次进度，避免 254 次状态刷新把 UI 刷卡
        if (done % 4 === 0 || done === total) {
          onProgress(done, total);
        }
      }
    };

    const workers: Promise<void>[] = [];
    for (let i = 0; i < CONCURRENCY; i++) {
      workers.push(work());
    }
    await Promise.all(workers);
    LanScan.running = false;
    onProgress(done, total);
    found.sort((a: LanHost, b: LanHost) => {
      return LanScan.ipNum(a.ip) - LanScan.ipNum(b.ip);
    });
    return found;
  }

  private static ipNum(ip: string): number {
    const parts: string[] = ip.split('.');
    if (parts.length < 4) {
      return 0;
    }
    return Number.parseInt(parts[3], 10);
  }

  /** 探一台主机：先 80/443/53 判活，再补探其它端口 */
  private static async probeHost(ip: string, gateway: string): Promise<LanHost | null> {
    const ports: number[] = [];
    let ms: number = 0;
    for (let i = 0; i < QUICK_PORTS.length; i++) {
      const r: TcpProbeResult = await NetTools.tcpProbe(ip, QUICK_PORTS[i], QUICK_TIMEOUT);
      if (r.ok) {
        ports.push(QUICK_PORTS[i]);
        if (ms === 0) {
          ms = r.ms;
        }
      }
    }
    if (ports.length === 0) {
      return null;
    }
    // 已知在线，再把能标识设备的端口补一遍
    for (let i = 0; i < EXTRA_PORTS.length; i++) {
      const r: TcpProbeResult = await NetTools.tcpProbe(ip, EXTRA_PORTS[i], EXTRA_TIMEOUT);
      if (r.ok) {
        ports.push(EXTRA_PORTS[i]);
      }
    }
    ports.sort((a: number, b: number) => a - b);
    const h: LanHost = new LanHost();
    h.ip = ip;
    h.ms = ms;
    h.ports = ports;
    h.kind = guessKind(ports, ip === gateway);
    return h;
  }
}
