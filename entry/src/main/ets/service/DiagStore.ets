/**
 * 体检历史持久化（最近 10 次）
 * 使用前先 init(context)。
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DiagHistoryItem } from './DiagEngine';

const STORE_NAME: string = 'diag_history';
const KEY_LIST: string = 'history_list';
const MAX_KEEP: number = 10;

export class DiagStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    DiagStore.ctx = ctx;
  }

  static async load(): Promise<DiagHistoryItem[]> {
    try {
      if (DiagStore.ctx === null) {
        return [];
      }
      const store: preferences.Preferences = await preferences.getPreferences(DiagStore.ctx, STORE_NAME);
      const raw: string = (await store.get(KEY_LIST, '')) as string;
      return raw === '' ? [] : JSON.parse(raw) as DiagHistoryItem[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`DiagStore.load failed: ${e.message}`);
      return [];
    }
  }

  static async save(item: DiagHistoryItem): Promise<void> {
    try {
      if (DiagStore.ctx === null) {
        return;
      }
      const store: preferences.Preferences = await preferences.getPreferences(DiagStore.ctx, STORE_NAME);
      const list: DiagHistoryItem[] = await DiagStore.load();
      list.unshift(item);
      const trimmed: DiagHistoryItem[] = list.length > MAX_KEEP ? list.slice(0, MAX_KEEP) : list;
      await store.put(KEY_LIST, JSON.stringify(trimmed));
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`DiagStore.save failed: ${e.message}`);
    }
  }

  static async clear(): Promise<void> {
    try {
      if (DiagStore.ctx === null) {
        return;
      }
      const store: preferences.Preferences = await preferences.getPreferences(DiagStore.ctx, STORE_NAME);
      await store.put(KEY_LIST, '[]');
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`DiagStore.clear failed: ${e.message}`);
    }
  }
}
