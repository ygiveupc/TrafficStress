/**
 * 自定义压测源持久化
 *
 * 解决「手动填的自定义地址一关页面就丢」的问题：
 *  - 保存用户添加的自定义源（名称 + 地址），下次打开可直接选用
 *  - 记住上次选中的源与最后输入的内容，重启后回到原来的状态
 *
 * 只存在应用沙箱内，不上传。使用前需 init(context)。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** 一条自定义源 */
export interface CustomSource {
  name: string;
  url: string;
}

const STORE_NAME: string = 'source_prefs';
const KEY_LIST: string = 'custom_list';
const KEY_SELECTED: string = 'selected_name';
const KEY_DRAFT: string = 'draft_url';
/** 自定义源最多保留条数 */
const MAX_CUSTOM: number = 12;

export class SourceStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    SourceStore.ctx = ctx;
  }

  private static async getStore(): Promise<preferences.Preferences> {
    if (SourceStore.ctx === null) {
      throw new Error('SourceStore 未初始化，请先调用 init(context)');
    }
    return await preferences.getPreferences(SourceStore.ctx, STORE_NAME);
  }

  /** 已保存的自定义源列表 */
  static async loadList(): Promise<CustomSource[]> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      const raw: string = (await store.get(KEY_LIST, '')) as string;
      if (raw === '') {
        return [];
      }
      return JSON.parse(raw) as CustomSource[];
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SourceStore.loadList failed: ${e.message}`);
      return [];
    }
  }

  /**
   * 新增一条自定义源。
   * 同名或同地址视为重复，直接覆盖名称，避免列表里堆几十条一样的地址。
   */
  static async add(name: string, url: string): Promise<CustomSource[]> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      const list: CustomSource[] = await SourceStore.loadList();
      const keep: CustomSource[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i].url !== url && list[i].name !== name) {
          keep.push(list[i]);
        }
      }
      keep.unshift({ name: name, url: url } as CustomSource);
      const trimmed: CustomSource[] = keep.length > MAX_CUSTOM ? keep.slice(0, MAX_CUSTOM) : keep;
      await store.put(KEY_LIST, JSON.stringify(trimmed));
      await store.flush();
      return trimmed;
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SourceStore.add failed: ${e.message}`);
      return await SourceStore.loadList();
    }
  }

  static async remove(url: string): Promise<CustomSource[]> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      const list: CustomSource[] = await SourceStore.loadList();
      const keep: CustomSource[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i].url !== url) {
          keep.push(list[i]);
        }
      }
      await store.put(KEY_LIST, JSON.stringify(keep));
      await store.flush();
      return keep;
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SourceStore.remove failed: ${e.message}`);
      return await SourceStore.loadList();
    }
  }

  /** 记住上次选中的源名称（预置源名称固定，自定义源用「自定义地址」） */
  static async loadSelected(): Promise<string> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      return (await store.get(KEY_SELECTED, '')) as string;
    } catch (err) {
      return '';
    }
  }

  static async saveSelected(name: string): Promise<void> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      await store.put(KEY_SELECTED, name);
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SourceStore.saveSelected failed: ${e.message}`);
    }
  }

  /** 上次输入但还没保存的自定义地址（草稿） */
  static async loadDraft(): Promise<string> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      return (await store.get(KEY_DRAFT, '')) as string;
    } catch (err) {
      return '';
    }
  }

  static async saveDraft(text: string): Promise<void> {
    try {
      const store: preferences.Preferences = await SourceStore.getStore();
      await store.put(KEY_DRAFT, text);
      await store.flush();
    } catch (err) {
      const e = err as BusinessError;
      console.error(`SourceStore.saveDraft failed: ${e.message}`);
    }
  }
}
