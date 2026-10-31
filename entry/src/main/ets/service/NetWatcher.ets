/**
 * 网络状态监听（Wi-Fi / 移动数据 / 无网络）
 *
 * 说明：采用 2s 轮询 getDefaultNet + getNetCapabilities 的方式，
 * 相比事件订阅实现更简单、跨版本兼容性更好，功耗开销可忽略。
 * 检测到「移动数据」时通知 UI 提示用户；压测中可配置自动暂停保护。
 */

import { connection } from '@kit.NetworkKit';

export interface NetStatus {
  /** 当前是否有可用网络 */
  available: boolean;
  /** 是否为移动数据（蜂窝网络） */
  cellular: boolean;
  /** 展示文本 */
  label: string;
}

const PROBE_INTERVAL_MS: number = 2000;

export class NetWatcher {
  private timer: number = -1;
  private last: NetStatus = { available: true, cellular: false, label: '检测中' };
  /** 状态变化回调（仅在变化时触发，避免 UI 抖动） */
  onChange: ((s: NetStatus) => void) | null = null;

  start(): void {
    if (this.timer >= 0) {
      return;
    }
    this.probe();
    this.timer = setInterval(() => {
      this.probe();
    }, PROBE_INTERVAL_MS);
  }

  stop(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  current(): NetStatus {
    return this.last;
  }

  private async probe(): Promise<void> {
    let next: NetStatus;
    try {
      const net = await connection.getDefaultNet();
      if (!net || net.netId === 0) {
        next = { available: false, cellular: false, label: '无网络' };
      } else {
        const caps = await connection.getNetCapabilities(net);
        const cellular: boolean = caps.bearerTypes.indexOf(connection.NetBearType.BEARER_CELLULAR) >= 0;
        next = {
          available: true,
          cellular: cellular,
          label: cellular ? '移动数据' : 'Wi-Fi'
        };
      }
    } catch (err) {
      // 探测失败按无网络处理（接口级异常不影响下次轮询）
      next = { available: false, cellular: false, label: '无网络' };
    }
    const prev: NetStatus = this.last;
    if (prev.available !== next.available || prev.cellular !== next.cellular || prev.label !== next.label) {
      this.last = next;
      if (this.onChange !== null) {
        this.onChange(next);
      }
    } else {
      this.last = next;
    }
  }
}
