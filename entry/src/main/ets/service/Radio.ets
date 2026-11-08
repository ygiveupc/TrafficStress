/**
 * 网络电台
 *
 * 用 AVPlayer 直接拉流播放：支持 HLS（.m3u8）、MP3 / AAC 的渐进式流。
 * 预置几个外网可直连的电台，其余由用户自己贴地址——
 * 电台地址变动频繁，写死一堆大概率变死链，所以「自定义」是主入口。
 *
 * 注意：流媒体持续消耗流量，本工具在页面上有明确提示。
 */

import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** 一个电台条目 */
export class Station {
  name: string = '';
  url: string = '';
  /** 分类标签，如「新闻 · 央广」 */
  tag: string = '';
  /** 是否用户自己添加的（可删除） */
  custom: boolean = false;
}

function mk(name: string, url: string, tag: string): Station {
  const s: Station = new Station();
  s.name = name;
  s.url = url;
  s.tag = tag;
  return s;
}

/**
 * 预置电台（2026-11 实测可直连）
 * 央广系列是 HTTP 流，部分系统版本会拦明文流量，失败时页面会给出提示；
 * 想听别的台就自己贴地址，比死链干净。
 */
export const PRESET_STATIONS: Station[] = [
  mk('中国之声', 'http://ngcdn001.cnr.cn/live/zgzs/index.m3u8', '新闻 · 央广'),
  mk('经济之声', 'http://ngcdn002.cnr.cn/live/jjzs/index.m3u8', '财经 · 央广'),
  mk('Radio Paradise', 'https://stream.radioparadise.com/mp3-128', '音乐 · 国际')
];

/** 播放状态（页面直接拿字符串判色） */
export const R_IDLE: string = 'idle';
export const R_PREPARING: string = 'preparing';
export const R_PLAYING: string = 'playing';
export const R_BUFFERING: string = 'buffering';
export const R_PAUSED: string = 'paused';
export const R_ERROR: string = 'error';

/**
 * AVPlayer 的一层薄封装：只管「放 / 停 / 音量 / 状态上报」。
 * 状态回调统一走 onChange，页面不用关心 AVPlayer 的十个状态。
 */
export class RadioPlayer {
  private player: media.AVPlayer | null = null;
  private volume: number = 0.7;
  private curUrl: string = '';

  /** 状态变化回调：state 取 R_* 常量，detail 给页面显示 */
  onChange: (state: string, detail: string) => void = (state: string, detail: string) => {
  };

  private emit(state: string, detail: string): void {
    this.onChange(state, detail);
  }

  get currentUrl(): string {
    return this.curUrl;
  }

  /** 开始播放（会自动停掉上一路） */
  async play(url: string): Promise<void> {
    await this.release();
    this.curUrl = url;
    this.emit(R_PREPARING, '正在连接电台…');
    try {
      const p: media.AVPlayer = await media.createAVPlayer();
      this.player = p;
      p.on('stateChange', (state: media.AVPlayerState) => {
        this.handleState(state);
      });
      p.on('error', (err: BusinessError) => {
        this.emit(R_ERROR, `播放出错：${err.message !== undefined ? err.message : '未知错误'}`);
        this.release();
      });
      // 赋值 url 会触发 initialized，后续在 stateChange 里推进
      p.url = url;
    } catch (err) {
      const e = err as BusinessError;
      this.emit(R_ERROR, `创建播放器失败：${e.message !== undefined ? e.message : '未知错误'}`);
    }
  }

  private handleState(state: media.AVPlayerState): void {
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    // 类型定义里没有 'buffering'，统一转成字符串比较，顺便避开联合类型的收窄限制
    const s: string = state as string;
    try {
      if (s === 'initialized') {
        p.prepare();
        this.emit(R_PREPARING, '正在准备音频…');
      } else if (s === 'prepared') {
        p.setVolume(this.volume);
        p.play();
        this.emit(R_PREPARING, '正在缓冲…');
      } else if (s === 'playing') {
        this.emit(R_PLAYING, '正在播放');
      } else if (s === 'buffering') {
        this.emit(R_BUFFERING, '缓冲中…');
      } else if (s === 'paused') {
        this.emit(R_PAUSED, '已暂停');
      } else if (s === 'completed') {
        this.emit(R_IDLE, '播放结束');
      } else if (s === 'stopped' || s === 'idle') {
        this.emit(R_IDLE, '已停止');
      }
    } catch (err) {
      const e = err as BusinessError;
      this.emit(R_ERROR, `播放器状态异常：${e.message !== undefined ? e.message : '未知错误'}`);
    }
  }

  async pause(): Promise<void> {
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    try {
      await p.pause();
    } catch (err) {
      const e = err as BusinessError;
      this.emit(R_ERROR, `暂停失败：${e.message !== undefined ? e.message : '未知错误'}`);
    }
  }

  async resume(): Promise<void> {
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    try {
      await p.play();
    } catch (err) {
      const e = err as BusinessError;
      this.emit(R_ERROR, `继续播放失败：${e.message !== undefined ? e.message : '未知错误'}`);
    }
  }

  async stop(): Promise<void> {
    await this.release();
    this.curUrl = '';
    this.emit(R_IDLE, '已停止');
  }

  /** 音量 0~1，暂停中也会记住，下次播放生效 */
  async setVolume(v: number): Promise<void> {
    this.volume = Math.min(1, Math.max(0, v));
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    try {
      await p.setVolume(this.volume);
    } catch (err) {
      // 音量设置失败不影响播放，忽略
    }
  }

  async release(): Promise<void> {
    const p: media.AVPlayer | null = this.player;
    this.player = null;
    if (p === null) {
      return;
    }
    try {
      p.off('stateChange');
      p.off('error');
    } catch (err) {
      // 未注册过回调时忽略
    }
    try {
      await p.release();
    } catch (err) {
      // 已释放时忽略
    }
  }
}
