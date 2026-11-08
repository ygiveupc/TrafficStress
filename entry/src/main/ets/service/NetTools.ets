/**
 * 网络诊断工具集
 *
 * 说明：鸿蒙应用层没有 ICMP 权限（raw socket 不开放给普通应用），
 * 因此「Ping」用 TCP 握手耗时来近似网络往返时延（业界常见做法），
 * 只能反映到目标端口是否可达与建连延迟，不等同于系统 ping 的 ICMP 结果。
 */

import { socket, connection, http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** TCP 连接探测结果 */
export interface TcpProbeResult {
  ok: boolean;
  /** 建连耗时（毫秒） */
  ms: number;
  /** 失败原因，成功时为空 */
  err: string;
}

/** DNS 解析结果 */
export interface DnsResult {
  ok: boolean;
  addresses: string[];
  ms: number;
  err: string;
}

/** HTTP 探测结果 */
export interface HttpProbeResult {
  ok: boolean;
  code: number;
  /** 总耗时（毫秒） */
  ms: number;
  /** 响应体字节数 */
  bytes: number;
  err: string;
}

export class NetTools {
  /**
   * TCP 建连探测（telnet 等价能力）。
   * 能连上说明：DNS 正常、路由可达、目标端口开放、未被防火墙拦截。
   *
   * 实测坑（API 26 模拟器）：connect 带 timeout 参数会在握手进行中直接抛
   * 2301115 (EINPROGRESS)，所以这里不带 timeout，而是自己拿 connect 的
   * Promise 和一个延时 Promise 竞速，超时就按失败处理并关闭 socket。
   */
  static async tcpProbe(host: string, port: number, timeoutMs: number = 5000): Promise<TcpProbeResult> {
    const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
    const t0: number = Date.now();
    try {
      // 部分版本要求 connect 前先 bind（0.0.0.0:0 由系统随机分配）
      await tcp.bind({ address: '0.0.0.0', port: 0, family: 1 } as socket.NetAddress);
      const options: socket.TCPConnectOptions = {
        address: {
          address: host,
          port: port,
          family: 1
        }
      };
      const conn: Promise<void> = tcp.connect(options);
      await Promise.race([
        conn,
        delay(timeoutMs).then((): void => {
          throw new Error(`超时（${timeoutMs}ms 内未完成握手）`);
        })
      ]);
      return { ok: true, ms: Date.now() - t0, err: '' };
    } catch (err) {
      const e = err as BusinessError;
      const msg: string = e.message !== undefined && e.message !== '' ? e.message : '连接失败';
      return { ok: false, ms: Date.now() - t0, err: `${e.code ?? 0}: ${msg}` };
    } finally {
      try {
        tcp.close();
      } catch (err) {
        // 连接未建立成功时 close 可能抛异常，忽略
      }
    }
  }

  /** DNS 域名解析（返回 A/AAAA 记录地址列表） */
  static async resolve(host: string): Promise<DnsResult> {
    const t0: number = Date.now();
    try {
      const addrs: connection.NetAddress[] = await connection.getAddressesByName(host);
      const list: string[] = [];
      for (let i = 0; i < addrs.length; i++) {
        list.push(addrs[i].address);
      }
      return { ok: list.length > 0, addresses: list, ms: Date.now() - t0, err: list.length === 0 ? '未解析到地址' : '' };
    } catch (err) {
      const e = err as BusinessError;
      return { ok: false, addresses: [], ms: Date.now() - t0, err: `${e.code ?? 0}: ${e.message ?? '解析失败'}` };
    }
  }

  /** HTTP 探测：状态码、总耗时、响应体大小（用于判断站点可用性与首屏延迟） */
  static async httpProbe(url: string, timeoutMs: number = 10000): Promise<HttpProbeResult> {
    const req = http.createHttp();
    const t0: number = Date.now();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        maxLimit: 2 * 1024 * 1024,
        header: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36'
        }
      };
      const resp = await req.request(url, options);
      const code: number = resp.responseCode as number;
      const body = resp.result;
      const bytes: number = body instanceof ArrayBuffer ? body.byteLength : 0;
      const ok: boolean = code >= 200 && code < 400;
      return { ok: ok, code: code, ms: Date.now() - t0, bytes: bytes, err: ok ? '' : `HTTP ${code}` };
    } catch (err) {
      const e = err as BusinessError;
      return { ok: false, code: 0, ms: Date.now() - t0, bytes: 0, err: `${e.code ?? 0}: ${e.message ?? '请求失败'}` };
    } finally {
      try {
        req.destroy();
      } catch (err) {
        // 忽略
      }
    }
  }
}

/** 通用延时 */
export function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}
