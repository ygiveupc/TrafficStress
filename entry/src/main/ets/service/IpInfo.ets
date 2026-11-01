/**
 * 公网 IP 与归属地查询
 *
 * 只发一次几 KB 的小请求，用来回答「我现在从哪个出口上网、是哪家运营商」。
 * 对压测很有用：同一条 Wi-Fi 下切到移动数据后出口 IP 与运营商都会变，
 * 能直接看出流量到底走了哪条线路。
 *
 * 接口策略（依次降级）：
 *  1. https://myip.ipip.net/json —— 返回 IP + [国家, 省, 市, 区县, 运营商]，国内可直连
 *  2. https://ip.3322.net —— 仅返回纯文本 IP，作为兜底（无归属地）
 *
 * 说明：三个接口都只拿到「对端看到的公网出口 IP」，不涉及设备信息，结果也不落盘。
 */

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** IP 查询结果 */
export interface IpInfo {
  ok: boolean;
  /** 公网 IP */
  ip: string;
  /** 归属地，如「中国 陕西 西安」 */
  region: string;
  /** 运营商，如「中国移动」 */
  isp: string;
  /** 耗时（毫秒） */
  ms: number;
  /** 失败原因 */
  err: string;
  /** 查询来源（用于排查哪个接口生效） */
  from: string;
}

/** ipip.net 的 JSON 结构 */
interface IpIpPayload {
  ret: string;
  data: IpIpData;
}

interface IpIpData {
  ip: string;
  location: string[];
}

function requestOptions(timeoutMs: number): http.HttpRequestOptions {
  return {
    method: http.RequestMethod.GET,
    expectDataType: http.HttpDataType.STRING,
    usingCache: false,
    connectTimeout: timeoutMs,
    readTimeout: timeoutMs,
    maxLimit: 64 * 1024,
    header: {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36'
    }
  };
}

export class IpInfoFetcher {
  /** 查询当前公网 IP；失败时 ok=false 并带上原因，不抛异常 */
  static async fetch(timeoutMs: number = 6000): Promise<IpInfo> {
    const first: IpInfo = await IpInfoFetcher.byIpip(timeoutMs);
    if (first.ok) {
      return first;
    }
    const second: IpInfo = await IpInfoFetcher.by3322(timeoutMs);
    if (second.ok) {
      return second;
    }
    return {
      ok: false,
      ip: '',
      region: '',
      isp: '',
      ms: second.ms,
      err: second.err !== '' ? second.err : first.err,
      from: ''
    };
  }

  private static async byIpip(timeoutMs: number): Promise<IpInfo> {
    const req = http.createHttp();
    const t0: number = Date.now();
    try {
      const resp: http.HttpResponse = await req.request('https://myip.ipip.net/json', requestOptions(timeoutMs));
      const ms: number = Date.now() - t0;
      if (resp.responseCode !== 200) {
        return IpInfoFetcher.fail(`HTTP ${resp.responseCode}`, ms);
      }
      const text: string = resp.result as string;
      const payload: IpIpPayload = JSON.parse(text) as IpIpPayload;
      if (payload.ret !== 'ok' || payload.data === undefined || payload.data.ip === undefined) {
        return IpInfoFetcher.fail('接口返回格式异常', ms);
      }
      const loc: string[] = payload.data.location ?? [];
      const parts: string[] = [];
      for (let i = 0; i < loc.length && i < 4; i++) {
        if (loc[i] !== undefined && loc[i] !== '') {
          parts.push(loc[i]);
        }
      }
      const isp: string = loc.length > 4 && loc[4] !== undefined ? loc[4] : '';
      return {
        ok: true,
        ip: payload.data.ip,
        region: parts.join(' '),
        isp: isp,
        ms: ms,
        err: '',
        from: 'ipip.net'
      };
    } catch (err) {
      const e = err as BusinessError;
      return IpInfoFetcher.fail(`${e.code ?? 0}: ${e.message ?? '查询失败'}`, Date.now() - t0);
    } finally {
      try {
        req.destroy();
      } catch (err) {
        // 忽略销毁异常
      }
    }
  }

  private static async by3322(timeoutMs: number): Promise<IpInfo> {
    const req = http.createHttp();
    const t0: number = Date.now();
    try {
      const resp: http.HttpResponse = await req.request('https://ip.3322.net', requestOptions(timeoutMs));
      const ms: number = Date.now() - t0;
      if (resp.responseCode !== 200) {
        return IpInfoFetcher.fail(`HTTP ${resp.responseCode}`, ms);
      }
      const ip: string = (resp.result as string).trim();
      if (ip === '' || ip.indexOf('.') < 0) {
        return IpInfoFetcher.fail('未取到有效 IP', ms);
      }
      return { ok: true, ip: ip, region: '', isp: '', ms: ms, err: '', from: '3322.net' };
    } catch (err) {
      const e = err as BusinessError;
      return IpInfoFetcher.fail(`${e.code ?? 0}: ${e.message ?? '查询失败'}`, Date.now() - t0);
    } finally {
      try {
        req.destroy();
      } catch (err) {
        // 忽略销毁异常
      }
    }
  }

  private static fail(err: string, ms: number): IpInfo {
    return { ok: false, ip: '', region: '', isp: '', ms: ms, err: err, from: '' };
  }
}
