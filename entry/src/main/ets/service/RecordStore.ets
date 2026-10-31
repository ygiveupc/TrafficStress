/**
 * 压测记录持久化（基于用户首选项）
 *
 * 仅保存最近 MAX_KEEP 条记录：结束时间、总流量、有效时长、平均/峰值速率、
 * 成功失败数、结束原因与压测源。数据保存在应用沙箱内。
 *
 * 使用前必须先调用 init(context) 注入 UIAbilityContext（页面 aboutToAppear 中执行）。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { StressRecord } from '../model/StressTypes';

const STORE_NAME: string = 'stress_records';
const KEY_LIST: string = 'record_list';
const MAX_KEEP: number = 20;

export class RecordStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    RecordStore.ctx = ctx;
  }

  private static async getStore(): Promise<preferences.Preferences> {
    if (RecordStore.ctx === null) {
      throw new Error('RecordStore 未初始化，请先调用 init(context)');
    }
    return await preferences.getPreferences(RecordStore.ctx, STORE_NAME);
  }

  static async load(): Promise<StressRecord[]> {
    try {
      const store = await RecordStore.getStore();
      const raw: string = (await store.get(KEY_LIST, '')) as string;
      if (raw === '') {
        return [];
      }
      return JSON.parse(raw) as StressRecord[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RecordStore.load failed: ${e.message}`);
      return [];
    }
  }

  static async save(rec: StressRecord): Promise<void> {
    try {
      const store = await RecordStore.getStore();
      const list: StressRecord[] = await RecordStore.load();
      list.unshift(rec);
      const trimmed: StressRecord[] = list.length > MAX_KEEP ? list.slice(0, MAX_KEEP) : list;
      await store.put(KEY_LIST, JSON.stringify(trimmed));
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RecordStore.save failed: ${e.message}`);
    }
  }

  static async clear(): Promise<void> {
    try {
      const store = await RecordStore.getStore();
      await store.put(KEY_LIST, '[]');
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RecordStore.clear failed: ${e.message}`);
    }
  }
}
