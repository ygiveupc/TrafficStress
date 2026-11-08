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
import { StressEngine } from '../service/StressEngine';
import { NetWatcher, NetStatus } from '../service/NetWatcher';
import { RecordStore } from '../service/RecordStore';
import { SourceStore, CustomSource } from '../service/SourceStore';
import { SourceOption, STRESS_SOURCES } from '../model/Sources';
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

// ---------------- 压测源（清单统一在 model/Sources.ets 维护，与工具箱的测速页共用） ----------------

/** 源预检结果 */
interface ProbeItem {
  url: string;
  /** 空字符串表示通过，否则为失败原因 */
  err: string;
}

const SOURCES: SourceOption[] = STRESS_SOURCES;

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

/**
 * 首页 · 压测
 *
 * 作为「首页」页签的内容组件（由 pages/Main.ets 的 Tabs 承载），
 * 只放「设参数 → 看实时数据 → 开始/暂停/停止」这条主流程；
 * 记录移到「我的」，网络信息与设置也归「我的」，避免首屏过长。
 */

@Component
export struct StressView {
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

  // -------- 自定义源（可保存复用） --------
  @State customList: CustomSource[] = [];
  /**
   * 参数卡是否收起。
   * 开始压测后参数已经生效，把整块参数卡收成一行摘要，
   * 监控卡（实时网速）直接顶到首屏，省掉用户「先往下滑才看得到速度」的一步。
   */
  @State paramCollapsed: boolean = false;

  private engine: StressEngine = StressEngine.shared();
  private watcher: NetWatcher = new NetWatcher();
  /** 用于开始压测后把滚动位置拉回顶部 */
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    RecordStore.init(ctx);
    SourceStore.init(ctx);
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
    this.applySnapshot(this.engine.snapshot());
    this.restoreSourcePrefs();
  }

  /** 恢复上次的源选择、自定义地址草稿与已保存的自定义源 */
  private async restoreSourcePrefs(): Promise<void> {
    this.customList = await SourceStore.loadList();
    const draft: string = await SourceStore.loadDraft();
    if (draft !== '') {
      this.customUrl = draft;
    }
    const name: string = await SourceStore.loadSelected();
    if (name !== '') {
      for (let i = 0; i < SOURCES.length; i++) {
        if (SOURCES[i].name === name) {
          this.sourceIndex = i;
          break;
        }
      }
    }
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

  // ---------------- 自定义源的保存与复用 ----------------

  /** 切换源：记住选择，下次打开还是这个源 */
  private onSelectSource(index: number): void {
    this.sourceIndex = index;
    SourceStore.saveSelected(SOURCES[index].name);
  }

  /** 从地址里取主机名，作为自定义源的默认名称 */
  private hostOf(url: string): string {
    let rest: string = url;
    if (rest.indexOf('https://') === 0) {
      rest = rest.substring(8);
    } else if (rest.indexOf('http://') === 0) {
      rest = rest.substring(7);
    }
    const slash: number = rest.indexOf('/');
    if (slash >= 0) {
      rest = rest.substring(0, slash);
    }
    return rest;
  }

  /** 保存当前输入的自定义地址，之后可直接从「我的源」里选 */
  private saveCustomSource(): void {
    const url: string = this.customUrl.trim();
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      promptAction.showToast({ message: '请填写以 http:// 或 https:// 开头的地址', duration: 2500 });
      return;
    }
    const host: string = this.hostOf(url);
    if (host === '') {
      promptAction.showToast({ message: '地址缺少主机名', duration: 2500 });
      return;
    }
    SourceStore.add(host, url).then((list: CustomSource[]) => {
      this.customList = list;
      SourceStore.saveDraft(url);
      promptAction.showToast({ message: `已保存：${host}`, duration: 2000 });
    });
  }

  private useSavedSource(item: CustomSource): void {
    this.customUrl = item.url;
    SourceStore.saveDraft(item.url);
    promptAction.showToast({ message: `已填入：${item.name}`, duration: 1500 });
  }

  private removeSavedSource(item: CustomSource): void {
    SourceStore.remove(item.url).then((list: CustomSource[]) => {
      this.customList = list;
      promptAction.showToast({ message: `已删除：${item.name}`, duration: 1500 });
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
    // 跑起来之后参数就定下来了：收起参数卡，让实时监控直接铺到首屏
    this.paramCollapsed = true;
    this.engine.start(cfg);
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 200 } });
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
      // 顶部标题栏（返回 + 标题 + 运行状态）
      Row({ space: 10 }) {
        Text('←')
          .fontSize(20)
          .fontColor(C_PRIMARY)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back();
          })

        Column() {
          Text('流量压测')
            .fontSize(20)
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
      .alignItems(VerticalAlign.Center)

      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.paramCollapsed) {
            this.ParamSummary()
          } else {
            this.ParamCard()
          }
          this.MonitorCard()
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

  // ---- 参数摘要（压测进行中替代整块参数卡，一点即展开） ----

  private paramSummarySub(): string {
    const limit: string = this.limitEnabled ? `限速 ${formatSpeed(this.limitKBps * 1024)}` : '不限速';
    return `${limit} · ${DURATION_LABELS[this.durationIndex]} · ${this.currentSourceName()}`;
  }

  @Builder
  ParamSummary() {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(`${this.parseQuotaMB()} MB 额度 · ${this.threads} 并发`)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text(this.paramSummarySub())
          .fontSize(11)
          .fontColor(C_TEXT2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('改参数')
        .fontSize(12)
        .fontColor(C_PRIMARY)
        .backgroundColor(C_PRIMARY_BG)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(999)
        .onClick(() => {
          this.paramCollapsed = false;
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .alignItems(VerticalAlign.Center)
  }

  // ---- 参数卡 ----

  @Builder
  ParamCard() {
    Column({ space: 14 }) {
      Row() {
        Text('参数设置')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text('收起')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            this.paramCollapsed = true;
          })
      }
      .width('100%')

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
            this.onSelectSource(index);
          })
        Text(this.currentSourceNote())
          .fontSize(11)
          .fontColor(C_TEXT2)
        if (this.sourceIndex === SOURCES.length - 1) {
          Row({ space: 8 }) {
            TextInput({ text: this.customUrl, placeholder: 'https://your-server.com/file.bin' })
              .type(InputType.URL)
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .onChange((v: string) => {
                this.customUrl = v;
              })
              .onBlur(() => {
                SourceStore.saveDraft(this.customUrl.trim());
              })
            Button('保存')
              .fontSize(13)
              .fontColor('#FFFFFF')
              .backgroundColor(C_PRIMARY)
              .height(38)
              .borderRadius(19)
              .width(64)
              .onClick(() => {
                this.saveCustomSource();
              })
          }
          .width('100%')

          Text('⚠ 仅允许压测自有或已获授权的服务器，禁止对第三方未授权地址压测')
            .fontSize(11)
            .fontColor(C_WARN)

          if (this.customList.length > 0) {
            Text(`我的源（${this.customList.length}）· 点击填入，长按删除`)
              .fontSize(11)
              .fontColor(C_TEXT2)
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.customList, (item: CustomSource) => {
                Text(item.name)
                  .fontSize(11)
                  .fontColor(C_PRIMARY)
                  .backgroundColor(C_PRIMARY_BG)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(999)
                  .margin({ right: 8, bottom: 8 })
                  .maxLines(1)
                  .constraintSize({ maxWidth: 200 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .onClick(() => {
                    this.useSavedSource(item);
                  })
                  .gesture(LongPressGesture().onAction(() => {
                    this.removeSavedSource(item);
                  }))
              }, (item: CustomSource) => item.url)
            }
            .width('100%')
          }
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
