/**
 * 流量压测 - 主页面
 *
 * 鸿蒙原生 ArkUI 实现：
 *  - 参数区：目标流量额度 / 并发线程数 / 限速 / 压测源（含多源轮换）/ 最长运行时长 / 网络保护开关
 *  - 监控区：实时网速（默认 200ms 刷新，可调 100/200/500ms）、累计流量、进度、时长、峰值、成功率、速率曲线
 *  - 控制区：开始（含风险确认 + 源预检）/ 暂停 / 继续 / 停止
 *  - 合规区：统计口径声明、耗电发热提示、使用限制声明、压测记录（可查看详情并复制导出）
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { StressEngine } from '../service/StressEngine';
import { NetWatcher, NetStatus } from '../service/NetWatcher';
import { RecordStore } from '../service/RecordStore';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_WARN_BG, C_DANGER, C_OK }
  from '../model/Theme';
import {
  StressState,
  StopReason,
  StressConfig,
  EngineSnapshot,
  StressRecord,
  MAX_THREADS,
  formatBytes,
  formatSpeed,
  formatDuration,
  formatRecordTime,
  stopReasonText
} from '../model/StressTypes';

// ---------------- 预置压测源（均为公开、允许下载测速的静态资源/公共镜像） ----------------

class SourceOption {
  name: string = '';
  url: string = '';
  note: string = '';
}

/** 源预检结果 */
interface ProbeItem {
  url: string;
  /** 空字符串表示通过，否则为失败原因 */
  err: string;
}

function makeSource(name: string, url: string, note: string): SourceOption {
  const s: SourceOption = new SourceOption();
  s.name = name;
  s.url = url;
  s.note = note;
  return s;
}

/** ISO 大文件路径（各镜像通用，跟随 ubuntu-releases 最新点版本） */
const ISO_PATH: string = '/ubuntu-releases/26.04.1/ubuntu-26.04.1-live-server-amd64.iso';

const SOURCES: SourceOption[] = [
  makeSource('CERNET 镜像（国内 · 推荐）',
    `https://mirrors.cernet.edu.cn${ISO_PATH}`,
    '教育网统一入口，自动就近调度；实测 60MB/s+'),
  makeSource('多源混合（自动轮换 · 防限流）', '',
    '在下面所有预置源之间轮换请求，分摊单站压力'),
  makeSource('Cloudflare 测速节点',
    'https://speed.cloudflare.com/__down?bytes=16777216',
    '官方测速接口，国内线路较慢'),
  makeSource('网易镜像（国内）',
    `https://mirrors.163.com${ISO_PATH}`,
    '公共镜像站大文件，速度中等'),
  makeSource('自定义地址（仅限自有/授权服务器）',
    '',
    '仅允许自有或已授权服务器')
];

/** 最长运行时长选项（秒），0 表示不限 */
const DURATION_OPTIONS: number[] = [0, 60, 300, 900, 1800];
const DURATION_LABELS: string[] = ['不限时长', '1 分钟', '5 分钟', '15 分钟', '30 分钟'];

const HISTORY_MAX: number = 40;
/** UI 刷新间隔可选项（ms） */
const REFRESH_OPTIONS: number[] = [100, 200, 500];

// 颜色常量统一在 model/Theme.ets 维护，与工具页共用

@Styles
function cardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

@Entry
@Component
struct Index {
  // -------- 参数区状态 --------
  @State quotaText: string = '500';
  @State threads: number = 8;
  @State limitEnabled: boolean = false;
  @State limitKBps: number = 2048;
  @State sourceIndex: number = 0;
  @State customUrl: string = '';
  @State durationIndex: number = 0;
  @State pauseOnCellular: boolean = true;
  @State keepRecord: boolean = true;
  /** 源预检进行中（防止重复点击开始） */
  @State probing: boolean = false;

  // -------- 监控区状态 --------
  @State state: StressState = StressState.IDLE;
  @State totalBytes: number = 0;
  @State speedBps: number = 0;
  @State peakBps: number = 0;
  @State elapsedMs: number = 0;
  @State okCount: number = 0;
  @State failCount: number = 0;
  @State lastError: string = '';
  @State quotaBytes: number = 500 * 1024 * 1024;
  @State history: number[] = [];
  @State refreshMs: number = 200;
  /** 距自动停止的剩余时长（毫秒），0 表示未启用时长限制 */
  @State remainingMs: number = 0;

  // -------- 网络 / 记录 --------
  @State netLabel: string = '检测中';
  @State netCellular: boolean = false;
  @State records: StressRecord[] = [];

  private engine: StressEngine = StressEngine.shared();
  private watcher: NetWatcher = new NetWatcher();

  aboutToAppear(): void {
    RecordStore.init(getContext(this) as common.UIAbilityContext);
    this.engine.onSnapshot = (s: EngineSnapshot) => {
      this.applySnapshot(s);
    };
    this.engine.onFinished = (r: StopReason) => {
      this.handleFinished(r);
    };
    this.watcher.onChange = (s: NetStatus) => {
      this.handleNetChange(s);
    };
    this.watcher.start();
    this.refreshMs = this.engine.getRefreshMs();
    this.reloadRecords();
    this.applySnapshot(this.engine.snapshot());
  }

  /** 切换刷新频率：立即生效，运行中也可切 */
  private setRefresh(ms: number): void {
    if (this.refreshMs === ms) {
      return;
    }
    this.refreshMs = ms;
    this.engine.setRefreshMs(ms);
    this.history = [];
  }

  // ================= 数据逻辑 =================

  private applySnapshot(s: EngineSnapshot): void {
    this.state = s.state;
    this.totalBytes = s.totalBytes;
    this.speedBps = s.speedBps;
    this.peakBps = s.peakBps;
    this.elapsedMs = s.elapsedMs;
    this.okCount = s.okCount;
    this.failCount = s.failCount;
    this.lastError = s.lastError;
    this.quotaBytes = s.quotaBytes;
    this.remainingMs = s.remainingMs;
    const h: number[] = this.history.slice();
    h.push(s.speedBps);
    if (h.length > HISTORY_MAX) {
      h.shift();
    }
    this.history = h;
  }

  private async handleFinished(reason: StopReason): Promise<void> {
    console.info(`[stress] finished reason=${reason} bytes=${this.totalBytes} duration=${this.elapsedMs} ok=${this.okCount} fail=${this.failCount}`);
    // 先落盘再做提示：提示接口异常不应影响记录保存
    if (this.keepRecord && this.totalBytes > 0) {
      const rec: StressRecord = {
        ts: Date.now(),
        bytes: this.totalBytes,
        durationMs: this.elapsedMs,
        avgBps: this.elapsedMs > 0 ? Math.round(this.totalBytes * 1000 / this.elapsedMs) : 0,
        peakBps: this.peakBps,
        okCount: this.okCount,
        failCount: this.failCount,
        reason: reason,
        url: this.currentUrl()
      };
      await RecordStore.save(rec);
      this.reloadRecords();
    }
    try {
      promptAction.showToast({ message: stopReasonText(reason), duration: 2500 });
    } catch (err) {
      console.error(`[stress] toast failed: ${(err as BusinessError).message}`);
    }
  }

  private handleNetChange(s: NetStatus): void {
    this.netLabel = s.label;
    this.netCellular = s.cellular;
    if (!s.available) {
      promptAction.showToast({ message: '网络已断开：请求将失败，连续异常后任务会自动停止', duration: 3000 });
      return;
    }
    if (s.cellular && this.state === StressState.RUNNING && this.pauseOnCellular) {
      this.engine.pause();
      promptAction.showToast({ message: '已切换到移动数据，为保护套餐流量已自动暂停，可手动继续', duration: 3500 });
    } else if (s.cellular && this.state === StressState.RUNNING) {
      promptAction.showToast({ message: '已切换到移动数据，压测正在消耗套餐流量', duration: 3000 });
    }
  }

  private reloadRecords(): void {
    RecordStore.load().then((list: StressRecord[]) => {
      this.records = list;
    });
  }

  /** 当前选中的源配置项 */
  private currentSource(): SourceOption | undefined {
    return SOURCES[this.sourceIndex];
  }

  /** 是否多源轮换模式 */
  private isMultiSource(): boolean {
    const s: SourceOption | undefined = this.currentSource();
    return s !== undefined && s.url === '' && this.sourceIndex !== SOURCES.length - 1;
  }

  /** 本次任务要请求的地址列表（多源模式返回全部预置源） */
  private currentUrls(): string[] {
    if (this.isMultiSource()) {
      const list: string[] = [];
      for (let i = 0; i < SOURCES.length - 1; i++) {
        const u: string = SOURCES[i].url;
        if (u !== '') {
          list.push(u);
        }
      }
      return list;
    }
    const s: SourceOption | undefined = this.currentSource();
    if (s === undefined || s.url === '') {
      const c: string = this.customUrl.trim();
      return c === '' ? [] : [c];
    }
    return [s.url];
  }

  /** 记录展示用的源描述 */
  private currentUrl(): string {
    const urls: string[] = this.currentUrls();
    if (urls.length > 1) {
      return `多源混合（${urls.length} 个源）`;
    }
    return urls.length > 0 ? urls[0] : '';
  }

  private currentSourceName(): string {
    const s: SourceOption | undefined = this.currentSource();
    return s === undefined ? '' : s.name;
  }

  private currentSourceNote(): string {
    const s: SourceOption | undefined = this.currentSource();
    return s === undefined ? '' : s.note;
  }

  /** 记录详情文本（用于弹窗展示与复制导出） */
  private recordDetailText(r: StressRecord): string {
    const lines: string[] = [];
    lines.push('【流量压测记录】');
    lines.push(`时间：${formatRecordTime(r.ts)}`);
    lines.push(`总流量：${formatBytes(r.bytes)}`);
    lines.push(`有效时长：${formatDuration(r.durationMs)}`);
    lines.push(`平均速率：${formatSpeed(r.avgBps)}`);
    lines.push(`峰值速率：${formatSpeed(r.peakBps)}`);
    lines.push(`成功 / 失败：${r.okCount} / ${r.failCount}`);
    lines.push(`结束原因：${stopReasonText(r.reason)}`);
    lines.push(`压测源：${r.url}`);
    return lines.join('\n');
  }

  private copyText(text: string): void {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      promptAction.showToast({ message: '已复制到剪贴板', duration: 1500 });
    }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `复制失败：${err.message}`, duration: 2000 });
    });
  }

  private showRecordDetail(r: StressRecord): void {
    const text: string = this.recordDetailText(r);
    AlertDialog.show({
      title: '压测记录详情',
      message: text,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '关闭',
        action: () => {
        }
      },
      secondaryButton: {
        value: '复制详情',
        fontColor: C_PRIMARY,
        action: () => {
          this.copyText(text);
        }
      }
    });
  }

  private quotaPct(): number {
    if (this.quotaBytes <= 0) {
      return 0;
    }
    return Math.min(100, Math.round(this.totalBytes * 100 / this.quotaBytes));
  }

  private barHeight(v: number): number {
    const maxV: number = Math.max(this.peakBps, 64 * 1024);
    const h: number = v * 52 / maxV;
    return Math.max(4, Math.min(52, h));
  }

  private stateText(): string {
    switch (this.state) {
      case StressState.RUNNING:
        return '运行中';
      case StressState.PAUSED:
        return '已暂停';
      case StressState.FINISHED:
        return '已结束';
      default:
        return '待开始';
    }
  }

  private stateColor(): string {
    switch (this.state) {
      case StressState.RUNNING:
        return C_PRIMARY;
      case StressState.PAUSED:
        return C_WARN;
      default:
        return C_TEXT2;
    }
  }

  private stateBg(): string {
    switch (this.state) {
      case StressState.RUNNING:
        return C_PRIMARY_BG;
      case StressState.PAUSED:
        return C_WARN_BG;
      default:
        return '#14000000';
    }
  }

  // ================= 任务控制 =================

  private requestStart(): void {
    const urls: string[] = this.currentUrls();
    if (urls.length === 0) {
      promptAction.showToast({ message: '请选择压测源或填写自定义地址', duration: 2500 });
      return;
    }
    for (let i = 0; i < urls.length; i++) {
      const u: string = urls[i];
      if (u.indexOf('http://') !== 0 && u.indexOf('https://') !== 0) {
        promptAction.showToast({ message: '请填写有效的 http/https 压测源地址', duration: 2500 });
        return;
      }
    }
    const quotaMB: number = parseFloat(this.quotaText);
    if (isNaN(quotaMB) || quotaMB <= 0) {
      promptAction.showToast({ message: '请设置有效的目标流量额度（MB）', duration: 2500 });
      return;
    }
    if (!this.netLabel.startsWith('Wi-Fi') && !this.netLabel.startsWith('移动')) {
      promptAction.showToast({ message: '当前无可用网络，无法开始压测', duration: 2500 });
      return;
    }
    const netTip: string = this.netCellular
      ? `\n· 当前为移动数据，将消耗套餐流量`
      : `\n· 当前为 Wi-Fi，请注意热点套餐同样计费`;
    const srcTip: string = urls.length > 1 ? `\n· 多源混合：将轮换请求 ${urls.length} 个源` : '';
    AlertDialog.show({
      title: '开始压测前请确认',
      message: `本次压测最多消耗 ${quotaMB} MB 流量，超额将产生费用。\n${netTip}${srcTip}\n· 请仅对公开测速节点或自有服务器压测\n· 压测会增加功耗与发热\n\n确认开始吗？`,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认开始',
        fontColor: C_DANGER,
        action: () => {
          this.doStart();
        }
      }
    });
  }

  /**
   * 确认后先做源预检：用 64KB 小请求验证源真的能返回文件。
   * 这样可以在消耗额度之前就发现「源被风控 / 已限流」，而不是跑起来才发现只有几 KB。
   */
  private doStart(): void {
    if (this.probing) {
      return;
    }
    const urls: string[] = this.currentUrls();
    this.probing = true;
    promptAction.showToast({ message: urls.length > 1 ? `正在预检 ${urls.length} 个压测源…` : '正在预检压测源…', duration: 2000 });
    const tasks: Promise<ProbeItem>[] = [];
    for (let i = 0; i < urls.length; i++) {
      const u: string = urls[i];
      tasks.push(this.engine.probe(u).then((err: string): ProbeItem => {
        const item: ProbeItem = { url: u, err: err };
        return item;
      }));
    }
    Promise.all(tasks).then((results: ProbeItem[]) => {
      this.probing = false;
      const good: string[] = [];
      let firstErr: string = '';
      for (let i = 0; i < results.length; i++) {
        if (results[i].err === '') {
          good.push(results[i].url);
        } else if (firstErr === '') {
          firstErr = results[i].err;
        }
      }
      if (good.length === 0) {
        AlertDialog.show({
          title: '压测源不可用',
          message: `预检未通过：${firstErr}\n\n该源可能已被限流、需要人机校验或网络不可达，请更换压测源后再试。`,
          autoCancel: true,
          alignment: DialogAlignment.Center,
          confirm: {
            value: '知道了',
            action: () => {
            }
          }
        });
        return;
      }
      if (good.length < results.length) {
        promptAction.showToast({
          message: `${results.length - good.length} 个源不可用已跳过，使用其余 ${good.length} 个`,
          duration: 3000
        });
      }
      this.startEngine(good);
    }).catch((err: BusinessError) => {
      this.probing = false;
      promptAction.showToast({ message: `源预检异常：${err.message}`, duration: 2500 });
    });
  }

  private startEngine(urls: string[]): void {
    const cfg: StressConfig = {
      quotaBytes: Math.round(parseFloat(this.quotaText) * 1024 * 1024),
      threads: this.threads,
      speedLimitBps: this.limitEnabled ? Math.round(this.limitKBps * 1024) : 0,
      url: urls.length === 1 ? urls[0] : `多源混合（${urls.length} 个源）`,
      urls: urls,
      durationMs: DURATION_OPTIONS[this.durationIndex] * 1000
    };
    this.history = [];
    this.engine.start(cfg);
    promptAction.showToast({ message: '压测已开始', duration: 1500 });
  }

  private requestStop(): void {
    AlertDialog.show({
      title: '停止压测',
      message: '确认停止当前压测任务吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '继续压测',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认停止',
        fontColor: C_DANGER,
        action: () => {
          this.engine.stop(StopReason.USER);
        }
      }
    });
  }

  // ================= UI =================

  build() {
    Column() {
      // 顶部标题栏
      Row() {
        Column() {
          Text('流量压测')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text(`状态：${this.stateText()} · 网络：${this.netLabel}`)
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 8 }) {
          Text('网络工具')
            .fontSize(12)
            .fontColor(C_PRIMARY)
            .backgroundColor(C_PRIMARY_BG)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(999)
            .onClick(() => {
              router.pushUrl({ url: 'pages/Tools' }).catch((err: BusinessError) => {
                promptAction.showToast({ message: `打开工具失败：${err.message}`, duration: 2000 });
              });
            })

          Text(this.stateText())
            .fontSize(13)
            .fontColor(this.stateColor())
            .backgroundColor(this.stateBg())
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(999)
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })

      Scroll() {
        Column({ space: 12 }) {
          this.ParamCard()
          this.MonitorCard()
          this.RecordCard()
          this.NoticeCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)

      this.ControlBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  // ---- 参数卡 ----

  @Builder
  ParamCard() {
    Column({ space: 14 }) {
      Text('参数设置')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      // 目标流量
      Column({ space: 8 }) {
        Text('目标流量额度（MB）')
          .fontSize(13)
          .fontColor(C_TEXT2)
        Row({ space: 8 }) {
          TextInput({ text: this.quotaText, placeholder: '500' })
            .type(InputType.NUMBER_DECIMAL)
            .width(120)
            .height(38)
            .fontSize(15)
            .onChange((v: string) => {
              this.quotaText = v;
            })
          Text('MB')
            .fontSize(14)
            .fontColor(C_TEXT2)
          Blank()
          Text(`≈ ${formatBytes(this.parseQuotaMB() * 1024 * 1024)}`)
            .fontSize(13)
            .fontColor(C_TEXT2)
        }
        .width('100%')

        Row({ space: 8 }) {
          ForEach(['100', '500', '1024', '2048'], (v: string) => {
            Text(`${parseInt(v) >= 1024 ? `${parseInt(v) / 1024}GB` : `${v}MB`}`)
              .fontSize(12)
              .fontColor(this.quotaText === v ? C_PRIMARY : C_TEXT)
              .backgroundColor(this.quotaText === v ? C_PRIMARY_BG : '#0F000000')
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(999)
              .onClick(() => {
                this.quotaText = v;
              })
          }, (v: string) => v)
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Divider().color('#0F182431').strokeWidth(0.5)

      // 并发线程
      Column({ space: 6 }) {
        Row() {
          Text('并发请求数')
            .fontSize(13)
            .fontColor(C_TEXT2)
            .layoutWeight(1)
          Text(`${this.threads} 个${this.threads >= 24 ? '（高负载，易发热）' : ''}`)
            .fontSize(13)
            .fontColor(this.threads >= 24 ? C_WARN : C_TEXT)
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')

        Slider({ value: this.threads, min: 1, max: MAX_THREADS, step: 1, style: SliderStyle.OutSet })
          .width('100%')
          .selectedColor(C_PRIMARY)
          .onChange((v: number) => {
            this.threads = Math.round(v);
          })
        Text(`系统上限 ${MAX_THREADS} 并发，超出部分自动截断，防止 CPU 过载`)
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Divider().color('#0F182431').strokeWidth(0.5)

      // 限速
      Column({ space: 6 }) {
        Row() {
          Text('限速保护（可选）')
            .fontSize(13)
            .fontColor(C_TEXT2)
            .layoutWeight(1)
          Text(this.limitEnabled ? formatSpeed(this.limitKBps * 1024) : '不限速')
            .fontSize(13)
            .fontColor(this.limitEnabled ? C_PRIMARY : C_TEXT2)
            .fontWeight(FontWeight.Medium)
          Toggle({ type: ToggleType.Switch, isOn: this.limitEnabled })
            .selectedColor(C_PRIMARY)
            .margin({ left: 8 })
            .onChange((on: boolean) => {
              this.limitEnabled = on;
            })
        }
        .width('100%')

        if (this.limitEnabled) {
          Slider({ value: this.limitKBps, min: 100, max: 20480, step: 100, style: SliderStyle.OutSet })
            .width('100%')
            .selectedColor(C_PRIMARY)
            .onChange((v: number) => {
              this.limitKBps = Math.round(v);
            })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Divider().color('#0F182431').strokeWidth(0.5)

      // 最长运行时长：与流量额度双重保护，任一条件满足即自动停止
      Column({ space: 8 }) {
        Row() {
          Text('最长运行时长')
            .fontSize(13)
            .fontColor(C_TEXT2)
            .layoutWeight(1)
          Text(DURATION_LABELS[this.durationIndex])
            .fontSize(13)
            .fontColor(this.durationIndex === 0 ? C_TEXT2 : C_PRIMARY)
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')

        Select(this.durationOptions())
          .selected(this.durationIndex)
          .value(DURATION_LABELS[this.durationIndex])
          .font({ size: 14 })
          .width('100%')
          .onSelect((index: number) => {
            this.durationIndex = index;
          })

        Text('到时自动停止；与流量额度同时生效，任一条件满足即停止')
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Divider().color('#0F182431').strokeWidth(0.5)

      // 压测源
      Column({ space: 8 }) {
        Text('压测源')
          .fontSize(13)
          .fontColor(C_TEXT2)
        Select(this.sourceOptions())
          .selected(this.sourceIndex)
          .value(this.currentSourceName())
          .font({ size: 14 })
          .width('100%')
          .onSelect((index: number) => {
            this.sourceIndex = index;
          })
        Text(this.currentSourceNote())
          .fontSize(11)
          .fontColor(C_TEXT2)
        if (this.sourceIndex === SOURCES.length - 1) {
          TextInput({ text: this.customUrl, placeholder: 'https://your-server.com/file.bin' })
            .type(InputType.URL)
            .width('100%')
            .height(38)
            .fontSize(13)
            .onChange((v: string) => {
              this.customUrl = v;
            })
          Text('⚠ 仅允许压测自有或已获授权的服务器，禁止对第三方未授权地址压测')
            .fontSize(11)
            .fontColor(C_WARN)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Divider().color('#0F182431').strokeWidth(0.5)

      // 保护开关
      Column({ space: 10 }) {
        Row() {
          Column({ space: 2 }) {
            Text('移动数据自动暂停')
              .fontSize(14)
              .fontColor(C_TEXT)
            Text('Wi-Fi 切到移动数据时自动暂停任务')
              .fontSize(11)
              .fontColor(C_TEXT2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.pauseOnCellular })
            .selectedColor(C_PRIMARY)
            .onChange((on: boolean) => {
              this.pauseOnCellular = on;
            })
        }
        .width('100%')

        Row() {
          Column({ space: 2 }) {
            Text('保存压测记录')
              .fontSize(14)
              .fontColor(C_TEXT)
            Text('结束后在本地保存耗时、总流量、平均速率')
              .fontSize(11)
              .fontColor(C_TEXT2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.keepRecord })
            .selectedColor(C_PRIMARY)
            .onChange((on: boolean) => {
              this.keepRecord = on;
            })
        }
        .width('100%')
      }
      .width('100%')
    }
    .cardStyle()
  }

  private parseQuotaMB(): number {
    const n: number = parseFloat(this.quotaText);
    return isNaN(n) || n <= 0 ? 0 : n;
  }

  private sourceOptions(): SelectOption[] {
    return SOURCES.map((s: SourceOption): SelectOption => {
      return { value: s.name } as SelectOption;
    });
  }

  private durationOptions(): SelectOption[] {
    return DURATION_LABELS.map((s: string): SelectOption => {
      return { value: s } as SelectOption;
    });
  }

  // ---- 监控卡 ----

  @Builder
  MonitorCard() {
    Column({ space: 12 }) {
      Row({ space: 6 }) {
        Text('实时监控')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Row({ space: 4 }) {
          ForEach(REFRESH_OPTIONS, (ms: number) => {
            Text(`${ms}ms`)
              .fontSize(10)
              .fontColor(this.refreshMs === ms ? C_PRIMARY : C_TEXT2)
              .backgroundColor(this.refreshMs === ms ? C_PRIMARY_BG : '#0F000000')
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
              .borderRadius(999)
              .onClick(() => {
                this.setRefresh(ms);
              })
          }, (ms: number) => `${ms}`)
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')

      // 实时网速（大数字）
      Text(formatSpeed(this.speedBps))
        .fontSize(40)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.state === StressState.RUNNING ? C_PRIMARY : C_TEXT)
        .maxLines(1)

      // 累计流量 + 进度
      Column({ space: 6 }) {
        Row() {
          Text('累计已消耗')
            .fontSize(13)
            .fontColor(C_TEXT2)
            .layoutWeight(1)
          Text(`${formatBytes(this.totalBytes)} / ${formatBytes(this.quotaBytes)}`)
            .fontSize(13)
            .fontColor(C_TEXT)
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')

        Progress({ value: this.quotaPct(), total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(8)
          .color(C_PRIMARY)

        Text(`额度使用 ${this.quotaPct()}%，达到额度将自动停止，防止超额扣费`)
          .fontSize(11)
          .fontColor(C_TEXT2)

        if (this.remainingMs > 0 && (this.state === StressState.RUNNING || this.state === StressState.PAUSED)) {
          Text(`距自动停止还有 ${formatDuration(this.remainingMs)}`)
            .fontSize(11)
            .fontColor(C_PRIMARY)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      // 速率曲线
      Row({ space: 2 }) {
        ForEach(this.history, (v: number, i: number) => {
          Column()
            .width(5)
            .height(this.barHeight(v))
            .borderRadius(3)
            .backgroundColor(v > 0 ? (i === this.history.length - 1 ? C_PRIMARY : '#4D0A59F7') : '#14000000')
        }, (v: number, i: number) => `${i}_${v}_${this.history.length}`)
      }
      .width('100%')
      .height(56)
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Bottom)

      Text(`速率曲线 · 最近 ${Math.round(HISTORY_MAX * this.refreshMs / 1000)} 秒`)
        .fontSize(10)
        .fontColor(C_TEXT2)
        .width('100%')
        .textAlign(TextAlign.End)

      // 关键指标（直接绑定 @State，避免 @Builder 按值传参不刷新的问题）
      Row() {
        Column({ space: 2 }) {
          Text(formatDuration(this.elapsedMs))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text('有效时长')
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Text(formatSpeed(this.peakBps))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text('峰值速率')
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Text(`${this.okCount} / ${this.failCount}`)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.failCount > 0 ? C_WARN : C_TEXT)
          Text('成功 / 失败')
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      if (this.netCellular && (this.state === StressState.RUNNING || this.state === StressState.PAUSED)) {
        Text('⚠ 当前正在使用移动数据，压测将消耗套餐流量')
          .fontSize(12)
          .fontColor(C_WARN)
          .backgroundColor(C_WARN_BG)
          .width('100%')
          .padding(8)
          .borderRadius(8)
      }

      if (this.lastError !== '') {
        Text(`最近异常：${this.lastError}`)
          .fontSize(11)
          .fontColor(C_DANGER)
          .maxLines(2)
          .width('100%')
      }
    }
    .cardStyle()
  }

  // ---- 记录卡 ----

  @Builder
  RecordCard() {
    Column({ space: 10 }) {
      Row() {
        Text('压测记录')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        if (this.records.length > 0) {
          Text('清空')
            .fontSize(13)
            .fontColor(C_DANGER)
            .onClick(() => {
              RecordStore.clear().then(() => {
                this.records = [];
                promptAction.showToast({ message: '记录已清空', duration: 1500 });
              });
            })
        }
      }
      .width('100%')

      if (this.records.length === 0) {
        Text('暂无记录，完成一次压测后自动保存')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
      } else {
        ForEach(this.records, (r: StressRecord) => {
          Column({ space: 4 }) {
            Row() {
              Text(formatRecordTime(r.ts))
                .fontSize(13)
                .fontColor(C_TEXT)
                .fontWeight(FontWeight.Medium)
                .layoutWeight(1)
              Text(stopReasonText(r.reason))
                .fontSize(11)
                .fontColor(r.reason === StopReason.QUOTA ? C_OK : C_TEXT2)
            }
            .width('100%')

            Row() {
              Text(`总流量 ${formatBytes(r.bytes)}`)
                .fontSize(12)
                .fontColor(C_TEXT2)
              Text(`时长 ${formatDuration(r.durationMs)}`)
                .fontSize(12)
                .fontColor(C_TEXT2)
              Text(`均值 ${formatSpeed(r.avgBps)}`)
                .fontSize(12)
                .fontColor(C_TEXT2)
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .width('100%')
          .padding({ top: 8, bottom: 8 })
          .border({ width: { top: 0.5 }, color: '#0F182431' })
          .onClick(() => {
            this.showRecordDetail(r);
          })
        }, (r: StressRecord) => `${r.ts}`)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 合规提示卡 ----

  @Builder
  NoticeCard() {
    Column({ space: 8 }) {
      Text('重要提示')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      this.NoticeLine('· 本 APP 统计为应用内部请求字节数（不含协议头与重传开销），与运营商计费流量存在误差，仅供参考，不作为计费依据。')
      this.NoticeLine('· 高负载压测会明显增加功耗与发热，请注意手机温度，避免长时间满负荷运行。')
      this.NoticeLine('· 国内镜像源为公共镜像站的大文件下载，仅在测速时短暂使用，请控制额度，勿长时间高负载反复拉取。')
      this.NoticeLine('· 切到后台会自动暂停任务（鸿蒙对后台管控严格，不做强行保活），回前台后可手动继续。')
      this.NoticeLine('· 仅允许对公开测速节点或自有/已授权服务器压测，禁止任何形式的恶意压测、刷流量行为，使用者自行承担全部责任。')
      this.NoticeLine('· 本工具为自用私有分发应用，不在华为应用市场上架，请通过本地 HAP 安装。')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  @Builder
  NoticeLine(text: string) {
    Text(text)
      .fontSize(11)
      .fontColor(C_TEXT2)
      .lineHeight(16)
      .width('100%')
  }

  // ---- 底部控制条 ----

  @Builder
  ControlBar() {
    Column() {
      if (this.state === StressState.RUNNING) {
        Row({ space: 12 }) {
          Button('暂停')
            .buttonStyle(ButtonStyleMode.NORMAL)
            .fontSize(16)
            .fontColor(C_TEXT)
            .backgroundColor('#FFFFFF')
            .layoutWeight(1)
            .height(48)
            .borderRadius(24)
            .onClick(() => {
              this.engine.pause();
            })
          Button('停止')
            .buttonStyle(ButtonStyleMode.NORMAL)
            .fontSize(16)
            .fontColor('#FFFFFF')
            .backgroundColor(C_DANGER)
            .layoutWeight(1)
            .height(48)
            .borderRadius(24)
            .onClick(() => {
              this.requestStop();
            })
        }
        .width('100%')
      } else if (this.state === StressState.PAUSED) {
        Row({ space: 12 }) {
          Button('继续')
            .fontSize(16)
            .fontColor('#FFFFFF')
            .backgroundColor(C_PRIMARY)
            .layoutWeight(1)
            .height(48)
            .borderRadius(24)
            .onClick(() => {
              this.engine.resume();
            })
          Button('停止')
            .buttonStyle(ButtonStyleMode.NORMAL)
            .fontSize(16)
            .fontColor('#FFFFFF')
            .backgroundColor(C_DANGER)
            .layoutWeight(1)
            .height(48)
            .borderRadius(24)
            .onClick(() => {
              this.requestStop();
            })
        }
        .width('100%')
      } else {
        Button(this.probing ? '正在预检压测源…' : (this.state === StressState.FINISHED ? '重新开始压测' : '开始压测'))
          .fontSize(16)
          .fontColor('#FFFFFF')
          .backgroundColor(this.probing ? '#7A0A59F7' : C_PRIMARY)
          .width('100%')
          .height(48)
          .borderRadius(24)
          .enabled(!this.probing)
          .onClick(() => {
            this.requestStart();
          })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 12 })
    .backgroundColor(C_BG)
  }
}
