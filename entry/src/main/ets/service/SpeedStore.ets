/**
 * 测速记录持久化（基于用户首选项，独立于压测记录）
 *
 * 只保留最近 MAX_KEEP 条，数据在应用沙箱内，不上传。
 * 使用前必须先调用 init(context) 注入 UIAbilityContext（测速页 aboutToAppear 中执行）。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SpeedResult } from '../model/SpeedTypes';

const STORE_NAME: string = 'speed_records';
const KEY_LIST: string = 'speed_list';
const MAX_KEEP: number = 20;

export class SpeedStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    SpeedStore.ctx = ctx;
  }

  private static async getStore(): Promise<preferences.Preferences> {
    if (SpeedStore.ctx === null) {
      throw new Error('SpeedStore 未初始化，请先调用 init(context)');
    }
    return await preferences.getPreferences(SpeedStore.ctx, STORE_NAME);
  }

  static async load(): Promise<SpeedResult[]> {
    try {
      const store: preferences.Preferences = await SpeedStore.getStore();
      const raw: string = (await store.get(KEY_LIST, '')) as string;
      if (raw === '') {
        return [];
      }
      return JSON.parse(raw) as SpeedResult[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SpeedStore.load failed: ${e.message}`);
      return [];
    }
  }

  static async save(r: SpeedResult): Promise<void> {
    try {
      const store: preferences.Preferences = await SpeedStore.getStore();
      const list: SpeedResult[] = await SpeedStore.load();
      list.unshift(r);
      const trimmed: SpeedResult[] = list.length > MAX_KEEP ? list.slice(0, MAX_KEEP) : list;
      await store.put(KEY_LIST, JSON.stringify(trimmed));
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SpeedStore.save failed: ${e.message}`);
    }
  }

  static async clear(): Promise<void> {
    try {
      const store: preferences.Preferences = await SpeedStore.getStore();
      await store.put(KEY_LIST, '[]');
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SpeedStore.clear failed: ${e.message}`);
    }
  }
}
