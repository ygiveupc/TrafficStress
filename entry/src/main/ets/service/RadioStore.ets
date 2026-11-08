/**
 * 电台设置的持久化：用户自定义电台 + 音量
 *
 * 和压测记录一样走用户首选项，数据留在应用沙箱内。
 * 使用前先在页面 aboutToAppear 里 init(context)。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Station } from './Radio';

const STORE_NAME: string = 'radio_settings';
const KEY_CUSTOM: string = 'custom_stations';
const KEY_VOLUME: string = 'volume';

export class RadioStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    RadioStore.ctx = ctx;
  }

  private static async getStore(): Promise<preferences.Preferences> {
    if (RadioStore.ctx === null) {
      throw new Error('RadioStore 未初始化，请先调用 init(context)');
    }
    return await preferences.getPreferences(RadioStore.ctx, STORE_NAME);
  }

  static async loadCustom(): Promise<Station[]> {
    try {
      const store: preferences.Preferences = await RadioStore.getStore();
      const raw: string = (await store.get(KEY_CUSTOM, '')) as string;
      if (raw === '') {
        return [];
      }
      const list: Station[] = JSON.parse(raw) as Station[];
      for (let i = 0; i < list.length; i++) {
        list[i].custom = true;
      }
      return list;
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RadioStore.loadCustom failed: ${e.message}`);
      return [];
    }
  }

  static async saveCustom(list: Station[]): Promise<void> {
    try {
      const store: preferences.Preferences = await RadioStore.getStore();
      await store.put(KEY_CUSTOM, JSON.stringify(list));
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`RadioStore.saveCustom failed: ${e.message}`);
    }
  }

  static async loadVolume(): Promise<number> {
    try {
      const store: preferences.Preferences = await RadioStore.getStore();
      const v: number = (await store.get(KEY_VOLUME, 0.7)) as number;
      return Math.min(1, Math.max(0, v));
    } catch (err) {
      return 0.7;
    }
  }

  static async saveVolume(v: number): Promise<void> {
    try {
      const store: preferences.Preferences = await RadioStore.getStore();
      await store.put(KEY_VOLUME, v);
      await store.flush();
    } catch (err) {
      // 音量存不下不影响播放
    }
  }
}
