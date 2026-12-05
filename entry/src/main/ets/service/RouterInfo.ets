/**
 * 路由器深度信息采集
 *
 * RouterMonitor 只做「快采样」：5 个端口握手、延迟/丢包/健康度、事件时间线。
 * 这个服务补上「慢但值钱」的一层——真正去读路由器本身能读到的东西：
 *   1. Wi-Fi 链路：连的是哪个路由器（SSID / BSSID 即路由器 MAC）、频段、信道、
 *      信道宽度、Wi-Fi 标准、协商速率、信号 dBm、加密方式 —— 复用 NetInfo.collect()
 *   2. 网关管理页指纹：GET http://网关/ 读 Server 响应头与页面标题，
 *      按特征猜品牌（TP-Link / 小米 / 华为 / OpenWrt / MikroTik …），
 *      这是应用层能拿到的最接近「路由器型号」的信息
 *   3. 扩展端口指纹：比快采样多探十几个常见路由服务端口，
 *      开放组合能看出这台设备开了哪些服务（UPnP / Telnet / SNMP / NAS …）
 *   4. 链路底层：承载类型、MTU、链路上下行带宽估算、IP/DNS/代理、公网出口
 *
 * 全部按「读得到就显示，读不到给原因」处理，任何一项失败不影响其它项。
 * 不登录、不试口令、不跨网段，只碰本机网关。
 */

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetTools, TcpProbeResult } from './NetTools';
import { LanNet } from './LanScan';
import { NetInfo, SignalSnapshot } from './NetInfo';

/** 网关管理页指纹结果 */
export class RouterIdentity {
  /** 猜出的品牌，空串表示未识别 */
  brand: string = '';
  /** 命中的特征（Server 头 / 页面标题片段） */
  evidence: string = '';
  /** 管理页返回的 HTTP 状态码 */
  code: number = 0;
  /** Server 响应头 */
  server: string = '';
  /** 页面 <title> */
  title: string = '';
  /** 探测结果说明 */
  note: string = '';
  probed: boolean = false;
}

/** 一个深度探测的服务端口 */
export class RouterPortFull {
  port: number = 0;
  name: string = '';
  open: boolean = false;
  ms: number = 0;
  /** 端口所属服务类别，用于 UI 分组着色 */
  kind: string = '';
}

/** 一次深度采集的汇总 */
export class RouterDetail {
  identity: RouterIdentity = new RouterIdentity();
  ports: RouterPortFull[] = [];
  /** 复用 NetInfo 的五层网络快照 */
  snap: SignalSnapshot = new SignalSnapshot();
  collectedAt: number = 0;
}

/** 深度探测的端口表（比快采样广，覆盖路由常见服务） */
const DEEP_PORTS: RouterPortFull[] = [
  mk(21, 'FTP', '文件'),
  mk(22, 'SSH', '管理'),
  mk(23, 'Telnet', '管理'),
  mk(53, 'DNS', '网络'),
  mk(80, 'Web 管理', '管理'),
  mk(123, 'NTP', '网络'),
  mk(139, 'NetBIOS', '共享'),
  mk(443, 'HTTPS 管理', '管理'),
  mk(445, 'SMB 共享', '共享'),
  mk(1900, 'UPnP/SSDP', '发现'),
  mk(3306, 'MySQL', '数据库'),
  mk(3389, '远程桌面', '管理'),
  mk(5000, 'NAS 管理', '存储'),
  mk(5353, 'mDNS', '发现'),
  mk(8080, '备用管理', '管理'),
  mk(8443, 'HTTPS 备用', '管理'),
  mk(8888, '应用管理', '管理'),
  mk(10000, 'Webmin', '管理')
];

function mk(port: number, name: string, kind: string): RouterPortFull {
  const p: RouterPortFull = new RouterPortFull();
  p.port = port;
  p.name = name;
  p.kind = kind;
  return p;
}

/** 一条品牌指纹规则 */
class BrandRule {
  brand: string = '';
  keys: string[] = [];

  constructor(brand: string, keys: string[]) {
    this.brand = brand;
    this.keys = keys;
  }
}

/** Server 头 / 标题 → 品牌的指纹规则（顺序即优先级） */
const BRAND_RULES: BrandRule[] = [
  new BrandRule('TP-LINK', ['tp-link', 'tplink']),
  new BrandRule('小米 / Redmi', ['miwifi', 'xiaomi', 'mi router', '红米']),
  new BrandRule('华为 / 荣耀', ['huawei', 'honor', 'hilink', '华为', '荣耀']),
  new BrandRule('OpenWrt', ['openwrt', 'luci', 'uhttpd']),
  new BrandRule('MikroTik', ['mikrotik', 'routeros']),
  new BrandRule('华硕 ASUS', ['asus', 'rt-ax', 'rt-ac']),
  new BrandRule('D-Link', ['d-link', 'dlink']),
  new BrandRule('腾达 Tenda', ['tenda', '腾达']),
  new BrandRule('水星 MERCURY', ['mercury', '水星']),
  new BrandRule('网件 NETGEAR', ['netgear']),
  new BrandRule('锐捷 Ruijie', ['ruijie', '锐捷']),
  new BrandRule('爱快 iKuai', ['ikuai', '爱快']),
  new BrandRule('群晖 Synology', ['synology', 'diskstation']),
  new BrandRule('UBNT / UniFi', ['unifi', 'ubnt', 'ubiquiti']),
  new BrandRule('中兴 ZTE', ['zte', '中兴'])
];

export class RouterInfo {
  /**
   * 深度采集一次。慢（管理页 + 18 端口），只在进页面 / 手动刷新时调，不进轮询。
   * @param withPublic 是否查公网出口（会走一次小 HTTP 请求）
   */
  static async collect(net: LanNet, withPublic: boolean = true): Promise<RouterDetail> {
    const d: RouterDetail = new RouterDetail();
    d.collectedAt = Date.now();

    // 1. 五层网络快照（Wi-Fi 链路 / 承载 / MTU / 带宽 / DNS / 出口）
    try {
      d.snap = await NetInfo.collect(withPublic);
    } catch (err) {
      const e = err as BusinessError;
      d.snap.issues.push(`网络详情读取失败：${e.message ?? '未知错误'}`);
    }

    if (net.gateway === '') {
      d.identity.note = '没读到网关，无法探测管理页。';
      return d;
    }

    // 2. 扩展端口指纹 + 3. 管理页指纹（分别 await，避免联合类型数组推不出来）
    d.ports = await RouterInfo.probePorts(net.gateway);
    d.identity = await RouterInfo.probeIdentity(net.gateway);
    return d;
  }

  /** 并发探 18 个端口 */
  private static async probePorts(gateway: string): Promise<RouterPortFull[]> {
    const tasks: Promise<RouterPortFull>[] = [];
    for (let i = 0; i < DEEP_PORTS.length; i++) {
      tasks.push(RouterInfo.probeOne(gateway, DEEP_PORTS[i]));
    }
    return await Promise.all(tasks);
  }

  private static async probeOne(gateway: string, def: RouterPortFull): Promise<RouterPortFull> {
    const out: RouterPortFull = mk(def.port, def.name, def.kind);
    const r: TcpProbeResult = await NetTools.tcpProbe(gateway, def.port, 500);
    out.open = r.ok;
    out.ms = r.ok ? r.ms : 0;
    return out;
  }

  /**
   * GET 网关管理页，读 Server 头与页面标题猜品牌。
   * 只读首页几 KB，不提交任何表单、不试登录。
   */
  private static async probeIdentity(gateway: string): Promise<RouterIdentity> {
    const id: RouterIdentity = new RouterIdentity();
    id.probed = true;
    const req = http.createHttp();
    const t0: number = Date.now();
    try {
      const resp: http.HttpResponse = await req.request(`http://${gateway}/`, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        connectTimeout: 1200,
        readTimeout: 1500,
        maxLimit: 32 * 1024,
        header: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36'
        }
      });
      id.code = resp.responseCode as number;
      const hdr: Record<string, string> = resp.header as Record<string, string>;
      if (hdr !== undefined) {
        const serverRaw: string | undefined = hdr['server'];
        if (serverRaw !== undefined) {
          id.server = serverRaw;
        }
      }
      const body: string = typeof resp.result === 'string' ? resp.result : '';
      id.title = RouterInfo.pickTitle(body);
      const hay: string = `${id.server} ${id.title}`.toLowerCase();
      for (let i = 0; i < BRAND_RULES.length; i++) {
        const rule = BRAND_RULES[i];
        for (let j = 0; j < rule.keys.length; j++) {
          if (hay.indexOf(rule.keys[j]) >= 0) {
            id.brand = rule.brand;
            id.evidence = rule.keys[j];
            break;
          }
        }
        if (id.brand !== '') {
          break;
        }
      }
      if (id.brand === '') {
        id.note = id.title !== ''
          ? '页面未含可识别的品牌特征'
          : (id.code > 0 ? '管理页返回了内容但没有标题' : '管理页未响应');
      } else {
        id.note = `命中特征「${id.evidence}」· ${Date.now() - t0} ms`;
      }
    } catch (err) {
      const e = err as BusinessError;
      id.note = `管理页不可读（${e.code ?? 0}）：可能是 HTTPS 管理、需登录，或网关不提供网页`;
    } finally {
      try {
        req.destroy();
      } catch (err) {
        // 忽略销毁异常
      }
    }
    return id;
  }

  /** 从 HTML 里抠出 <title>，去掉首尾空白 */
  private static pickTitle(html: string): string {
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
}
