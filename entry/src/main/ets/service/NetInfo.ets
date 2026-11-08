/**
 * 网络信号与链路详情采集
 *
 * 一个工具页能拿到的网络信息其实分五层：
 *  1. 连接层（@kit.NetworkKit connection）：承载类型、接口名、MTU、链路带宽估算、
 *     本机 IP / 掩码、网关、DNS、HTTP 代理、同时存在的多条网络
 *  2. 能力层（NetCapabilities.networkCap）：能不能上互联网、是否已验证连通、
 *     是否计费网络、是否走 VPN —— 这几条最能解释「明明连着却上不了网」
 *  3. Wi-Fi 层（@kit.ConnectivityKit wifiManager）：SSID、BSSID、RSSI、
 *     频段/信道/频率、协商速率与最大速率、信道宽度、Wi-Fi 标准、加密方式、
 *     附近热点列表与信道拥挤度
 *  4. 蜂窝层（@kit.TelephonyKit radio）：运营商、制式（5G NR / LTE …）、
 *     信号等级与 dBm、漫游、注册状态、NSA/SA、载波聚合、国家码，双卡分别读取
 *  5. 出口层（IpInfoFetcher）：公网出口 IP、归属地、运营商 —— 走几条 KB 的小请求
 *
 * 所有接口都按「拿得到就显示，拿不到就记一条原因」处理：
 * 权限不足、未插卡、未连 Wi-Fi、机型不支持都可能抛错，
 * 一个字段失败不能拖垮整页，所以每个 block 独立 try/catch。
 */

import { connection } from '@kit.NetworkKit';
import { wifiManager } from '@kit.ConnectivityKit';
import { radio } from '@kit.TelephonyKit';
import { IpInfoFetcher, IpInfo } from './IpInfo';

/** Wi-Fi 连接详情 */
export class WifiDetail {
  ssid: string = '';
  bssid: string = '';
  mac: string = '';
  rssi: number = 0;
  /** 0~4 格 */
  level: number = 0;
  band: string = '';
  channel: number = 0;
  frequency: number = 0;
  linkSpeed: number = 0;
  rxLinkSpeed: number = 0;
  maxTx: number = 0;
  maxRx: number = 0;
  width: string = '';
  standard: string = '';
  security: string = '';
  category: string = '';
  hidden: boolean = false;
}

/** 蜂窝网络详情（一张卡一份） */
export class CellDetail {
  /** 卡槽号，从 0 开始 */
  slot: number = 0;
  /** 是否为主卡（当前上网用的那张） */
  isPrimary: boolean = false;
  operator: string = '';
  shortOperator: string = '';
  plmn: string = '';
  /** 当前制式，如 5G NR / LTE */
  tech: string = '';
  /** 上报的制式（getSignalInformation 的 signalType） */
  signalType: string = '';
  level: number = -1;
  dbm: number = 0;
  roaming: boolean = false;
  regState: string = '';
  nsa: string = '';
  caActive: boolean = false;
  country: string = '';
  /** 同时上报了几种制式的信号（4G/5G 双连接时会出现多条） */
  typesCount: number = 0;
  /** 该卡槽有没有读到任何有效信息 */
  valid: boolean = false;
}

/** 附近 Wi-Fi（扫描需要额外权限，拿不到就为空） */
export class NearbyWifi {
  ssid: string = '';
  bssid: string = '';
  rssi: number = 0;
  level: number = 0;
  band: string = '';
  channel: number = 0;
  frequency: number = 0;
  security: string = '';
}

/** 当前设备上同时存在的网络连接 */
export class NetBrief {
  netId: number = 0;
  type: string = '';
  /** 该网络是否被系统认为可用 */
  validated: boolean = false;
}

/** 一次采集的完整快照 */
export class SignalSnapshot {
  updatedAt: number = 0;
  available: boolean = false;
  /** Wi-Fi / 移动网络 / 以太网 / 其他 / 无网络 */
  bearer: string = '';
  isWifi: boolean = false;
  isCellular: boolean = false;

  // ---- 连接层 ----
  iface: string = '';
  mtu: number = 0;
  upKbps: number = 0;
  downKbps: number = 0;
  ipList: string[] = [];
  gateways: string[] = [];
  dnses: string[] = [];
  /** HTTP 代理，空串表示未配置 */
  proxy: string = '';
  /** 同时存在的网络（Wi-Fi + 移动数据 + VPN 都可能同时在线） */
  nets: NetBrief[] = [];

  // ---- 能力层 ----
  netCaps: string[] = [];

  // ---- 承载层 ----
  wifi: WifiDetail | null = null;
  /** 主卡 */
  cell: CellDetail | null = null;
  /** 所有读到信号的卡槽 */
  cells: CellDetail[] = [];
  scan: NearbyWifi[] = [];
  wifiActive: boolean = false;
  /** 信道拥挤度提示，空串表示无数据或无需提示 */
  channelHint: string = '';

  // ---- 出口层 ----
  pubOk: boolean = false;
  pubIp: string = '';
  pubRegion: string = '';
  pubIsp: string = '';
  pubMs: number = 0;
  pubErr: string = '';

  /** 采集过程中遇到的问题（给用户一个交代，不静默吞掉） */
  issues: string[] = [];
}

// ---------------- 常量映射 ----------------

const BAND_NAMES: string[] = ['', '2.4 GHz', '5 GHz', '6 GHz'];

const SECURITY_NAMES: string[] = [
  '未知', '开放', 'WEP', 'WPA/WPA2-PSK', 'WPA3-SAE', '企业认证 (EAP)',
  'EAP Suite-B', 'OWE', 'WAPI 证书', 'WAPI-PSK'
];

const CATEGORY_NAMES: string[] = ['', '常规', 'Wi-Fi 6', 'Wi-Fi 6+', 'Wi-Fi 7', 'Wi-Fi 7+'];

function standardName(s: number): string {
  switch (s) {
    case 1:
      return '802.11a';
    case 2:
      return '802.11b';
    case 3:
      return '802.11g';
    case 4:
      return 'Wi-Fi 4 (11n)';
    case 5:
      return 'Wi-Fi 5 (11ac)';
    case 6:
      return 'Wi-Fi 6 (11ax)';
    case 7:
      return '802.11ad';
    default:
      return '—';
  }
}

function widthName(w: number): string {
  switch (w) {
    case 0:
      return '20 MHz';
    case 1:
      return '40 MHz';
    case 2:
      return '80 MHz';
    case 3:
      return '160 MHz';
    case 4:
      return '80+80 MHz';
    default:
      return '—';
  }
}

function cellTechName(t: number): string {
  switch (t) {
    case 1:
      return '2G GSM';
    case 2:
      return '2G CDMA';
    case 3:
      return '3G WCDMA';
    case 4:
      return '3G HSPA';
    case 5:
      return '3G HSPA+';
    case 6:
      return '3G TD-SCDMA';
    case 7:
      return '3G EVDO';
    case 8:
      return '3G eHRPD';
    case 9:
      return '4G LTE';
    case 10:
      return '4G LTE-A（载波聚合）';
    case 11:
      return 'IWLAN';
    case 12:
      return '5G NR';
    default:
      return '未知';
  }
}

function signalTypeName(t: number): string {
  switch (t) {
    case 1:
      return 'GSM';
    case 2:
      return 'CDMA';
    case 3:
      return 'WCDMA';
    case 4:
      return 'TD-SCDMA';
    case 5:
      return 'LTE';
    case 6:
      return 'NR';
    default:
      return '未知';
  }
}

function regStateName(s: number): string {
  switch (s) {
    case 0:
      return '无服务';
    case 1:
      return '已注册';
    case 2:
      return '仅限紧急呼叫';
    case 3:
      return '已关机';
    default:
      return '未知';
  }
}

function nsaName(s: number): string {
  switch (s) {
    case 1:
      return '不支持 NSA';
    case 2:
      return '未检测到 NSA';
    case 3:
      return 'NSA 已连接';
    case 4:
      return 'NSA 空闲态检测';
    case 5:
      return '双连接（NSA 5G）';
    case 6:
      return 'SA 已附着（独立组网）';
    default:
      return '—';
  }
}

/** 频率换算信道号 */
function freqToChannel(freq: number): number {
  if (freq >= 2400 && freq < 2500) {
    return Math.round((freq - 2407) / 5);
  }
  if (freq >= 4900 && freq < 5925) {
    return Math.round((freq - 5000) / 5);
  }
  if (freq >= 5925 && freq <= 7125) {
    return Math.round((freq - 5950) / 5);
  }
  return 0;
}

/** 信号质量描述（dBm 越接近 0 越好） */
export function qualityByDbm(dbm: number, isWifi: boolean): string {
  if (isWifi) {
    if (dbm >= -50) {
      return '极佳';
    }
    if (dbm >= -60) {
      return '良好';
    }
    if (dbm >= -70) {
      return '一般';
    }
    if (dbm >= -80) {
      return '较弱';
    }
    return '很弱';
  }
  if (dbm >= -85) {
    return '极佳';
  }
  if (dbm >= -95) {
    return '良好';
  }
  if (dbm >= -105) {
    return '一般';
  }
  if (dbm >= -115) {
    return '较弱';
  }
  return '很弱';
}

/** 采集器：轮询时快照是新建的，慢层结果（附近 Wi-Fi / 出口 IP）需要缓存沿用，否则每 2.5 秒被清成「未查询」 */
export class NetInfo {
  /** 上次扫描到的附近热点（只在 withScan 时更新） */
  private static slowScan: NearbyWifi[] = [];
  /** 上次的信道拥挤度提示 */
  private static slowHint: string = '';
  /** 上次的出口查询结果 */
  private static slowPubOk: boolean = false;
  private static slowPubIp: string = '';
  private static slowPubRegion: string = '';
  private static slowPubIsp: string = '';
  private static slowPubMs: number = 0;
  private static slowPubErr: string = '';

  /**
   * @param withScan 是否顺带扫附近 Wi-Fi、查公网出口（都较慢，只在下拉/点刷新/首次进入时做）
   */
  static async collect(withScan: boolean): Promise<SignalSnapshot> {
    const snap: SignalSnapshot = new SignalSnapshot();
    snap.updatedAt = Date.now();

    // 轮询（withScan=false）时先把慢层缓存铺进去，避免显示被清空
    if (!withScan) {
      snap.scan = NetInfo.slowScan;
      snap.channelHint = NetInfo.slowHint;
      snap.pubOk = NetInfo.slowPubOk;
      snap.pubIp = NetInfo.slowPubIp;
      snap.pubRegion = NetInfo.slowPubRegion;
      snap.pubIsp = NetInfo.slowPubIsp;
      snap.pubMs = NetInfo.slowPubMs;
      snap.pubErr = NetInfo.slowPubErr;
    }

    let netId: number = 0;
    try {
      const net: connection.NetHandle = await connection.getDefaultNet();
      netId = net.netId;
    } catch (err) {
      snap.issues.push('读取默认网络失败，可能未联网或权限不足');
    }

    // ---- 同时存在的网络（默认网络之外，可能还有 Wi-Fi + 移动数据并存） ----
    try {
      const all: connection.NetHandle[] = await connection.getAllNets();
      const list: NetBrief[] = [];
      for (let i = 0; i < all.length; i++) {
        const n: NetBrief = new NetBrief();
        n.netId = all[i].netId;
        try {
          const c: connection.NetCapabilities = await connection.getNetCapabilities(all[i]);
          if (c.bearerTypes.indexOf(connection.NetBearType.BEARER_WIFI) >= 0) {
            n.type = 'Wi-Fi';
          } else if (c.bearerTypes.indexOf(connection.NetBearType.BEARER_CELLULAR) >= 0) {
            n.type = '移动网络';
          } else if (c.bearerTypes.indexOf(connection.NetBearType.BEARER_ETHERNET) >= 0) {
            n.type = '以太网';
          } else if (c.bearerTypes.indexOf(connection.NetBearType.BEARER_VPN) >= 0) {
            n.type = 'VPN';
          } else {
            n.type = '其他';
          }
          const caps: Array<connection.NetCap> | undefined = c.networkCap;
          n.validated = caps !== undefined && caps.indexOf(connection.NetCap.NET_CAPABILITY_VALIDATED) >= 0;
        } catch (e) {
          n.type = '未知';
        }
        list.push(n);
      }
      snap.nets = list;
    } catch (err) {
      // 拿不到全部网络不影响主流程
    }

    if (netId === 0) {
      snap.available = false;
      snap.bearer = '无网络';
      // 即使没联网，蜂窝信号和附近 Wi-Fi 仍然值得看一眼（比如刚断网、找信号）
      await NetInfo.fillCells(snap);
      if (withScan) {
        await NetInfo.fillScan(snap);
      }
      return snap;
    }

    snap.available = true;

    try {
      const caps: connection.NetCapabilities = await connection.getNetCapabilities(
        await connection.getDefaultNet());
      snap.isWifi = caps.bearerTypes.indexOf(connection.NetBearType.BEARER_WIFI) >= 0;
      snap.isCellular = caps.bearerTypes.indexOf(connection.NetBearType.BEARER_CELLULAR) >= 0;
      if (snap.isWifi) {
        snap.bearer = 'Wi-Fi';
      } else if (snap.isCellular) {
        snap.bearer = '移动网络';
      } else if (caps.bearerTypes.indexOf(connection.NetBearType.BEARER_ETHERNET) >= 0) {
        snap.bearer = '以太网';
      } else if (caps.bearerTypes.indexOf(connection.NetBearType.BEARER_VPN) >= 0) {
        snap.bearer = 'VPN';
      } else {
        snap.bearer = '其他承载';
      }
      // 这两个字段是可选值，部分机型不返回
      snap.upKbps = caps.linkUpBandwidthKbps !== undefined ? caps.linkUpBandwidthKbps : 0;
      snap.downKbps = caps.linkDownBandwidthKbps !== undefined ? caps.linkDownBandwidthKbps : 0;

      // 能力标签
      const capList: Array<connection.NetCap> | undefined = caps.networkCap;
      if (capList !== undefined) {
        if (capList.indexOf(connection.NetCap.NET_CAPABILITY_INTERNET) >= 0) {
          snap.netCaps.push('可访问互联网');
        }
        if (capList.indexOf(connection.NetCap.NET_CAPABILITY_VALIDATED) >= 0) {
          snap.netCaps.push('已验证连通');
        }
        if (capList.indexOf(connection.NetCap.NET_CAPABILITY_NOT_METERED) >= 0) {
          snap.netCaps.push('不计费网络');
        } else {
          snap.netCaps.push('计费网络');
        }
        if (capList.indexOf(connection.NetCap.NET_CAPABILITY_NOT_VPN) >= 0) {
          snap.netCaps.push('非 VPN 直连');
        } else {
          snap.netCaps.push('经 VPN');
        }
        if (capList.indexOf(connection.NetCap.NET_CAPABILITY_MMS) >= 0) {
          snap.netCaps.push('支持 MMS');
        }
      }
    } catch (err) {
      snap.issues.push('读取网络能力失败');
    }

    // ---- 连接层：接口 / MTU / IP / 网关 / DNS ----
    try {
      const props: connection.ConnectionProperties = await connection.getConnectionProperties(
        await connection.getDefaultNet());
      snap.iface = props.interfaceName;
      snap.mtu = props.mtu;
      const ips: string[] = [];
      for (let i = 0; i < props.linkAddresses.length; i++) {
        const la: connection.LinkAddress = props.linkAddresses[i];
        const addr: string = la.address.address;
        // IPv6 链路本地地址对普通用户没意义，过滤掉减少噪音
        if (addr.indexOf('fe80') === 0 || addr === '::1') {
          continue;
        }
        ips.push(la.prefixLength > 0 ? `${addr}/${la.prefixLength}` : addr);
      }
      snap.ipList = ips;

      const gws: string[] = [];
      for (let i = 0; i < props.routes.length; i++) {
        const r: connection.RouteInfo = props.routes[i];
        if (r.isDefaultRoute && r.hasGateway && r.gateway !== undefined) {
          const gw: string = r.gateway.address;
          if (gw !== '' && gws.indexOf(gw) < 0) {
            gws.push(gw);
          }
        }
      }
      snap.gateways = gws;

      const dns: string[] = [];
      for (let i = 0; i < props.dnses.length; i++) {
        const d: string = props.dnses[i].address;
        if (d !== '' && dns.indexOf(d) < 0) {
          dns.push(d);
        }
      }
      snap.dnses = dns;
    } catch (err) {
      snap.issues.push('读取链路属性失败');
    }

    // ---- HTTP 代理 ----
    try {
      const px: connection.HttpProxy = await connection.getDefaultHttpProxy();
      if (px.host !== undefined && px.host !== '') {
        snap.proxy = `${px.host}:${px.port}`;
      }
    } catch (err) {
      // 部分版本不支持该接口，忽略
    }

    // ---- 承载层详情 ----
    if (snap.isWifi) {
      await NetInfo.fillWifi(snap);
      if (withScan) {
        await NetInfo.fillScan(snap);
      }
    } else if (snap.isCellular) {
      await NetInfo.fillCells(snap);
      if (withScan) {
        await NetInfo.fillScan(snap);
      }
    }

    // ---- 出口层：公网 IP ----
    if (withScan) {
      await NetInfo.fillPublic(snap);
    }

    // withScan 时把慢层结果存入缓存，供后续轮询沿用
    if (withScan) {
      NetInfo.slowScan = snap.scan;
      NetInfo.slowHint = snap.channelHint;
      NetInfo.slowPubOk = snap.pubOk;
      NetInfo.slowPubIp = snap.pubIp;
      NetInfo.slowPubRegion = snap.pubRegion;
      NetInfo.slowPubIsp = snap.pubIsp;
      NetInfo.slowPubMs = snap.pubMs;
      NetInfo.slowPubErr = snap.pubErr;
    }

    return snap;
  }

  /** Wi-Fi：已连接热点详情 */
  private static async fillWifi(snap: SignalSnapshot): Promise<void> {
    const w: WifiDetail = new WifiDetail();
    try {
      snap.wifiActive = wifiManager.isWifiActive();
    } catch (err) {
      snap.wifiActive = false;
    }
    try {
      const info: wifiManager.WifiLinkedInfo = await wifiManager.getLinkedInfo();
      w.ssid = info.ssid;
      w.bssid = info.bssid;
      w.mac = info.macAddress !== undefined ? info.macAddress : '';
      w.rssi = info.rssi;
      w.frequency = info.frequency;
      w.channel = freqToChannel(info.frequency);
      w.band = info.band >= 1 && info.band <= 3 ? BAND_NAMES[info.band] : '—';
      w.linkSpeed = info.linkSpeed;
      w.rxLinkSpeed = info.rxLinkSpeed;
      w.maxTx = info.maxSupportedTxLinkSpeed;
      w.maxRx = info.maxSupportedRxLinkSpeed;
      w.width = widthName(info.channelWidth);
      w.standard = standardName(info.wifiStandard);
      w.category = info.supportedWifiCategory >= 1 && info.supportedWifiCategory <= 5
        ? CATEGORY_NAMES[info.supportedWifiCategory] : '';
      w.hidden = info.isHidden;
      try {
        w.level = wifiManager.getSignalLevel(info.rssi, info.band);
      } catch (e) {
        w.level = 0;
      }
      snap.wifi = w;
    } catch (err) {
      snap.issues.push('读取 Wi-Fi 详情失败（可能未授予 Wi-Fi 信息权限）');
    }
  }

  /** 附近热点（按信号强度排序，去重后取前 10），并给出信道拥挤度 */
  private static async fillScan(snap: SignalSnapshot): Promise<void> {
    try {
      // getScanInfoList 是同步接口，返回系统缓存的扫描结果
      const list: wifiManager.WifiScanInfo[] = wifiManager.getScanInfoList();
      if (list === undefined || list.length === 0) {
        snap.issues.push('附近 Wi-Fi 列表为空（系统缓存未就绪或无扫描权限）');
        return;
      }
      const seen: string[] = [];
      const out: NearbyWifi[] = [];
      let sameChannel: number = 0;
      let band24: number = 0;
      let band5: number = 0;
      const myChannel: number = snap.wifi !== null ? snap.wifi.channel : -1;
      for (let i = 0; i < list.length; i++) {
        const s: wifiManager.WifiScanInfo = list[i];
        const ch: number = freqToChannel(s.frequency);
        if (s.band === 1) {
          band24++;
        } else if (s.band === 2) {
          band5++;
        }
        if (myChannel > 0 && ch === myChannel) {
          sameChannel++;
        }
        // 同一 SSID 可能有多台 AP，只保留最强的一条，避免列表刷屏
        if (s.ssid === '' || seen.indexOf(s.ssid) >= 0) {
          continue;
        }
        seen.push(s.ssid);
        const n: NearbyWifi = new NearbyWifi();
        n.ssid = s.ssid;
        n.bssid = s.bssid;
        n.rssi = s.rssi;
        n.frequency = s.frequency;
        n.channel = ch;
        n.band = s.band >= 1 && s.band <= 3 ? BAND_NAMES[s.band] : '—';
        n.security = s.securityType >= 0 && s.securityType < SECURITY_NAMES.length
          ? SECURITY_NAMES[s.securityType] : '未知';
        try {
          n.level = wifiManager.getSignalLevel(s.rssi, s.band);
        } catch (e) {
          n.level = 0;
        }
        out.push(n);
      }
      out.sort((a: NearbyWifi, b: NearbyWifi) => b.rssi - a.rssi);
      snap.scan = out.slice(0, 10);

      // 信道拥挤度：同信道 AP 越多，干扰越大
      const bandText: string = `周边 ${band24} 个 2.4G / ${band5} 个 5G`;
      if (myChannel > 0) {
        snap.channelHint = `${bandText}；当前信道 ${myChannel} 另有 ${Math.max(0, sameChannel - 1)} 个热点` +
          (sameChannel > 3 ? '（较拥挤，建议换信道）' : '');
      } else {
        snap.channelHint = bandText;
      }
    } catch (err) {
      snap.issues.push('扫描附近 Wi-Fi 失败（系统限制普通应用读取扫描列表）');
    }
  }

  /** 蜂窝：逐卡槽读取，主卡单独标记 */
  private static async fillCells(snap: SignalSnapshot): Promise<void> {
    let primary: number = 0;
    try {
      primary = await radio.getPrimarySlotId();
    } catch (err) {
      primary = 0;
    }
    const out: CellDetail[] = [];
    for (let slot = 0; slot < 2; slot++) {
      const c: CellDetail = new CellDetail();
      c.slot = slot;
      c.isPrimary = slot === primary;

      try {
        const info: radio.SignalInformation[] = await radio.getSignalInformation(slot);
        c.typesCount = info.length;
        if (info.length > 0) {
          // 4G/5G 双连接会返回多条，取信号最强（dBm 最大）的那条作为主显
          let best: radio.SignalInformation = info[0];
          for (let i = 1; i < info.length; i++) {
            if (info[i].dBm > best.dBm) {
              best = info[i];
            }
          }
          c.dbm = best.dBm;
          c.level = best.signalLevel;
          c.signalType = signalTypeName(best.signalType);
          c.valid = true;
        }
      } catch (err) {
        // 未插卡的槽位会抛错，属正常情况，不记 issue
      }

      try {
        const st: radio.NetworkState = await radio.getNetworkState(slot);
        c.operator = st.longOperatorName;
        c.shortOperator = st.shortOperatorName;
        c.plmn = st.plmnNumeric;
        c.roaming = st.isRoaming;
        c.regState = regStateName(st.regState);
        c.nsa = nsaName(st.nsaState);
        c.caActive = st.isCaActive;
        c.tech = cellTechName(st.cfgTech);
        if (c.tech === '未知' && c.signalType !== '') {
          c.tech = c.signalType;
        }
        if (c.operator !== '' || c.regState !== '') {
          c.valid = true;
        }
      } catch (err) {
        // 同上
      }

      if (c.valid) {
        try {
          c.country = await radio.getISOCountryCodeForNetwork(slot);
        } catch (err) {
          c.country = '';
        }
        out.push(c);
      }
    }

    if (out.length === 0) {
      snap.issues.push('读取蜂窝信号失败（可能未插卡或权限不足）');
      return;
    }
    snap.cells = out;
    // 主卡优先作为页面主显
    for (let i = 0; i < out.length; i++) {
      if (out[i].isPrimary) {
        snap.cell = out[i];
        break;
      }
    }
    if (snap.cell === null) {
      snap.cell = out[0];
    }
  }

  /** 出口层：公网 IP / 归属地 / 运营商 */
  private static async fillPublic(snap: SignalSnapshot): Promise<void> {
    const info: IpInfo = await IpInfoFetcher.fetch(5000);
    snap.pubOk = info.ok;
    snap.pubIp = info.ip;
    snap.pubRegion = info.region;
    snap.pubIsp = info.isp;
    snap.pubMs = info.ms;
    snap.pubErr = info.err;
  }
}
