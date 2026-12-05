/**
 * 局域网扫描的本地记忆：上次在线 IP 列表 + 用户给设备起的别名。
 * 使用前先 init(context)。
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

const STORE_NAME: string = 'lan_scan_store';
const KEY_IPS: string = 'last_ips';
const KEY_ALIASES: string = 'aliases';
const KEY_TIME: string = 'last_time';

export class LanStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    LanStore.ctx = ctx;
  }

  private static async store(): Promise<preferences.Preferences> {
    if (LanStore.ctx === null) {
      throw new Error('LanStore 未初始化');
    }
    return await preferences.getPreferences(LanStore.ctx, STORE_NAME);
  }

  static async lastIps(): Promise<string[]> {
    try {
      const s: preferences.Preferences = await LanStore.store();
      const raw: string = (await s.get(KEY_IPS, '')) as string;
      return raw === '' ? [] : JSON.parse(raw) as string[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`LanStore.lastIps failed: ${e.message}`);
      return [];
    }
  }

  static async lastTime(): Promise<number> {
    try {
      const s: preferences.Preferences = await LanStore.store();
      return (await s.get(KEY_TIME, 0)) as number;
    } catch (err) {
      return 0;
    }
  }

  static async saveIps(ips: string[]): Promise<void> {
    try {
      const s: preferences.Preferences = await LanStore.store();
      await s.put(KEY_IPS, JSON.stringify(ips));
      await s.put(KEY_TIME, Date.now());
      await s.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`LanStore.saveIps failed: ${e.message}`);
    }
  }

  static async aliases(): Promise<Record<string, string>> {
    try {
      const s: preferences.Preferences = await LanStore.store();
      const raw: string = (await s.get(KEY_ALIASES, '')) as string;
      return raw === '' ? {} : JSON.parse(raw) as Record<string, string>;
    } catch (err) {
      return {};
    }
  }

  static async setAlias(ip: string, name: string): Promise<void> {
    try {
      const s: preferences.Preferences = await LanStore.store();
      const map: Record<string, string> = await LanStore.aliases();
      map[ip] = name;
      await s.put(KEY_ALIASES, JSON.stringify(map));
      await s.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`LanStore.setAlias failed: ${e.message}`);
    }
  }
}
