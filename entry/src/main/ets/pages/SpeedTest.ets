/**
 * 网络测速页
 *
 * 与「流量压测」互补：压测关心「能持续跑多久、跑多稳」，测速关心
 * 「这条宽带/这张卡的上限是多少」，用标准的三段式（延迟 → 下载 → 上传）给出结论。
 *
 * 交互：一个开始按钮跑完全程（约 11 秒），中途可随时停止（会立即销毁在途请求）。
 * 结果落地到本地记录，可复制成一行文本。
 */

import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { SpeedTester } from '../service/SpeedTester';
import { SpeedStore } from '../service/SpeedStore';
import { NetWatcher, NetStatus } from '../service/NetWatcher';
import {
  SpeedPhase,
  SpeedSource,
  SpeedSnapshot,
  SpeedResult,
  parseSpeedSource,
  bpsToMbps,
  fmtMbps,
  mbpsToMBs,
  phaseText,
  gradeText,
  gradeAdvice,
  resultSummary
} from '../model/SpeedTypes';
import { formatBytes, formatRecordTime } from '../model/StressTypes';
import { SPEED_SOURCES as SPEED_PRESETS, SourceOption } from '../model/Sources';
import { SourceStore, CustomSource } from '../service/SourceStore';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_WARN_BG, C_DANGER, C_OK, C_DIVIDER }
  from '../model/Theme';

/** 测速源：优先国内可用、支持多流并发的大文件（清单与压测页共用 model/Sources.ets） */
const SPEED_SOURCES: SpeedSource[] = SPEED_PRESETS.map((s: SourceOption): SpeedSource => {
  return parseSpeedSource(s.name, s.url, s.note);
});

/** 曲线柱子数量：200ms 一根，40 根约 8 秒 */
const BAR_COUNT: number = 40;

@Styles
function cardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

@Component
export struct SpeedView {
  // -------- 测速状态 --------
  @State phase: SpeedPhase = SpeedPhase.IDLE;
  @State liveBps: number = 0;
  @State peakBps: number = 0;
  @State latencyMs: number = 0;
  @State jitterMs: number = 0;
  @State progress: number = 0;
  @State usedBytes: number = 0;
  @State errMsg: string = '';
  @State running: boolean = false;
  @State bars: number[] = [];

  // -------- 结果 --------
  @State rDown: number = -1;
  @State rUp: number = -1;
  @State rLatency: number = 0;
  @State rJitter: number = 0;
  @State rBytes: number = 0;
  @State rSource: string = '';
  @State rTime: number = 0;

  // -------- 源与网络 --------
  @State sourceIdx: number = 0;
  @State customUrl: string = '';
  @State customList: CustomSource[] = [];
  @State netLabel: string = '检测中';
  @State netCellular: boolean = false;

  @State history: SpeedResult[] = [];

  private tester: SpeedTester = SpeedTester.shared();
  private watcher: NetWatcher = new NetWatcher();

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    SpeedStore.init(ctx);
    SourceStore.init(ctx);
    SpeedStore.load().then((list: SpeedResult[]) => {
      this.history = list;
    });
    // 与压测页共用「我的源」与草稿，填过一次两边都能用
    SourceStore.loadList().then((list: CustomSource[]) => {
      this.customList = list;
    });
    SourceStore.loadDraft().then((draft: string) => {
      if (this.customUrl === '' && draft !== '') {
        this.customUrl = draft;
      }
    });

    this.tester.onProgress = (s: SpeedSnapshot) => {
      this.phase = s.phase;
      this.liveBps = s.liveBps;
      this.peakBps = s.peakBps;
      this.latencyMs = s.latencyMs;
      this.jitterMs = s.jitterMs;
      this.progress = s.progress;
      this.usedBytes = s.bytes;
      if (s.err !== '') {
        this.errMsg = s.err;
      }
      if (s.phase === SpeedPhase.DOWNLOAD || s.phase === SpeedPhase.UPLOAD) {
        const next: number[] = this.bars.concat([s.liveBps]);
        this.bars = next.length > BAR_COUNT ? next.slice(next.length - BAR_COUNT) : next;
      }
    };

    this.tester.onDone = (downBps: number, upBps: number, latency: number, jitter: number, bytes: number) => {
      this.running = false;
      this.rDown = bpsToMbps(downBps);
      this.rUp = upBps < 0 ? -1 : bpsToMbps(upBps);
      this.rLatency = latency;
      this.rJitter = jitter;
      this.rBytes = bytes;
      this.rSource = this.currentSource().name;
      this.rTime = Date.now();
      this.phase = SpeedPhase.DONE;
      this.persistResult();
    };

    this.tester.onCancel = () => {
      this.running = false;
      this.phase = SpeedPhase.IDLE;
      this.progress = 0;
      this.liveBps = 0;
      this.bars = [];
    };

    this.watcher.onChange = (s: NetStatus) => {
      this.netLabel = s.label;
      this.netCellular = s.cellular;
    };
    this.watcher.start();
    const cur: NetStatus = this.watcher.current();
    this.netLabel = cur.label;
    this.netCellular = cur.cellular;
  }

  aboutToDisappear(): void {
    // 离开页面立即掐断测速，避免在后台继续跑流量
    if (this.tester.isRunning()) {
      this.tester.cancel();
    }
    this.tester.onProgress = null;
    this.tester.onDone = null;
    this.tester.onCancel = null;
    this.watcher.stop();
  }

  // ================= 逻辑 =================

  private currentSource(): SpeedSource {
    const s: SpeedSource = SPEED_SOURCES[this.sourceIdx];
    if (s.url === '') {
      return parseSpeedSource('自定义地址', this.customUrl.trim(), s.note);
    }
    return s;
  }

  private sourceOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (let i = 0; i < SPEED_SOURCES.length; i++) {
      out.push({ value: SPEED_SOURCES[i].name } as SelectOption);
    }
    return out;
  }

  /** 保存当前填写的自定义地址，之后可从「我的源」直接选 */
  private saveCustom(): void {
    const url: string = this.customUrl.trim();
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      promptAction.showToast({ message: '请填写以 http:// 或 https:// 开头的地址', duration: 2500 });
      return;
    }
    const src: SpeedSource = parseSpeedSource('自定义地址', url, '');
    if (src.host === '') {
      promptAction.showToast({ message: '地址缺少主机名', duration: 2500 });
      return;
    }
    SourceStore.add(src.host, url).then((list: CustomSource[]) => {
      this.customList = list;
      SourceStore.saveDraft(url);
      promptAction.showToast({ message: `已保存：${src.host}`, duration: 2000 });
    });
  }

  private onStartClick(): void {
    if (this.running) {
      this.tester.cancel();
      promptAction.showToast({ message: '已停止测速', duration: 1500 });
      return;
    }
    const src: SpeedSource = this.currentSource();
    if (src.url === '' || (src.url.indexOf('http://') !== 0 && src.url.indexOf('https://') !== 0)) {
      promptAction.showToast({ message: '请选择测速源或填写有效的 http/https 地址', duration: 2500 });
      return;
    }
    if (src.host === '') {
      promptAction.showToast({ message: '无法从地址解析主机名，请检查填写', duration: 2500 });
      return;
    }
    if (this.netCellular) {
      AlertDialog.show({
        title: '当前使用移动数据',
        message: '测速是一次性大流量操作，按 50Mbps 估算约消耗 30~40MB，' +
          '高速 5G 下可能达到 200MB 以上。\n\n建议在 Wi-Fi 下测速，或确认套餐流量充足后再继续。',
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '仍要测速',
          fontColor: C_WARN,
          action: () => {
            this.startTest(src);
          }
        }
      });
      return;
    }
    this.startTest(src);
  }

  private startTest(src: SpeedSource): void {
    this.running = true;
    this.errMsg = '';
    this.bars = [];
    this.usedBytes = 0;
    this.progress = 0;
    this.peakBps = 0;
    this.latencyMs = 0;
    this.jitterMs = 0;
    this.rDown = -1;
    this.rUp = -1;
    this.phase = SpeedPhase.LATENCY;
    this.tester.run(src);
  }

  private async persistResult(): Promise<void> {
    const rec: SpeedResult = {
      ts: this.rTime,
      downMbps: this.rDown,
      upMbps: this.rUp,
      latencyMs: this.rLatency,
      jitterMs: this.rJitter,
      bytes: this.rBytes,
      sourceName: this.rSource,
      sourceUrl: this.currentSource().url
    };
    await SpeedStore.save(rec);
    this.history = await SpeedStore.load();
  }

  private doClear(): void {
    AlertDialog.show({
      title: '清空测速记录',
      message: '将删除本机保存的全部测速结果，删除后无法恢复。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: C_DANGER,
        action: () => {
          SpeedStore.clear().then(() => {
            this.history = [];
            promptAction.showToast({ message: '已清空测速记录', duration: 1500 });
          });
        }
      }
    });
  }

  private copyResult(): void {
    if (this.rDown < 0) {
      return;
    }
    const rec: SpeedResult = {
      ts: this.rTime,
      downMbps: this.rDown,
      upMbps: this.rUp,
      latencyMs: this.rLatency,
      jitterMs: this.rJitter,
      bytes: this.rBytes,
      sourceName: this.rSource,
      sourceUrl: this.currentSource().url
    };
    const text: string =
      `${formatRecordTime(rec.ts)} 网络测速（${rec.sourceName}）\n${resultSummary(rec)}\n` +
      `≈ 下载 ${mbpsToMBs(rec.downMbps).toFixed(1)} MB/s，消耗 ${formatBytes(rec.bytes)}`;
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      promptAction.showToast({ message: '已复制到剪贴板', duration: 1500 });
    }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `复制失败：${err.message}`, duration: 2000 });
    });
  }

  // ================= 展示换算 =================

  /** 大号数字：测速中显示实时速率，结束后定格在下载结果 */
  private bigValue(): string {
    if (this.phase === SpeedPhase.DONE) {
      return fmtMbps(this.rDown);
    }
    if (this.phase === SpeedPhase.DOWNLOAD || this.phase === SpeedPhase.UPLOAD) {
      return fmtMbps(bpsToMbps(this.liveBps));
    }
    return '0.0';
  }

  private bigColor(): string {
    if (this.phase === SpeedPhase.DONE) {
      return C_OK;
    }
    if (this.phase === SpeedPhase.IDLE) {
      return C_TEXT2;
    }
    return C_PRIMARY;
  }

  private phaseColor(p: SpeedPhase): string {
    return this.phase === p ? C_PRIMARY : C_TEXT2;
  }

  private phaseBg(p: SpeedPhase): string {
    return this.phase === p ? C_PRIMARY_BG : '#0F000000';
  }

  private barHeight(v: number): number {
    const maxV: number = Math.max(this.peakBps, 128 * 1024);
    const h: number = v * 44 / maxV;
    return Math.max(3, Math.min(44, h));
  }

  private downMBs(): string {
    return this.rDown < 0 ? '—' : `${mbpsToMBs(this.rDown).toFixed(1)} MB/s`;
  }

  private upMBs(): string {
    return this.rUp < 0 ? '—' : `${mbpsToMBs(this.rUp).toFixed(1)} MB/s`;
  }

  private latencyText(): string {
    return this.rLatency > 0 ? `${this.rLatency}` : '—';
  }

  // ================= UI =================

  build() {
    Column() {
      Scroll() {
        Column({ space: 12 }) {
          this.GaugeCard()
          this.SourceCard()
          if (this.rDown >= 0) {
            this.ResultCard()
          }
          if (this.history.length > 0) {
            this.HistoryCard()
          }
          this.NoticeCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  // ---- 测速仪表 ----

  @Builder
  GaugeCard() {
    Column({ space: 14 }) {
      // 环形进度 + 中心读数
      Stack() {
        Progress({ value: this.progress, total: 100, type: ProgressType.Ring })
          .width(188)
          .height(188)
          .color(this.phase === SpeedPhase.DONE ? C_OK : C_PRIMARY)
          .backgroundColor('#140A59F7')
          .style({ strokeWidth: 13 })

        Column({ space: 0 }) {
          Text(this.bigValue())
            .fontSize(46)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.bigColor())
            .maxLines(1)
          Text(this.phase === SpeedPhase.LATENCY ? '' : 'Mbps')
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: -2 })
          Text(phaseText(this.phase))
            .fontSize(11)
            .fontColor(C_PRIMARY)
            .margin({ top: 6 })
        }
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height(196)

      // 阶段指示
      Row({ space: 8 }) {
        Text(this.latencyChipText())
          .fontSize(11)
          .fontColor(this.phaseColor(SpeedPhase.LATENCY))
          .backgroundColor(this.phaseBg(SpeedPhase.LATENCY))
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
        Text('下载')
          .fontSize(11)
          .fontColor(this.phaseColor(SpeedPhase.DOWNLOAD))
          .backgroundColor(this.phaseBg(SpeedPhase.DOWNLOAD))
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
        Text('上传')
          .fontSize(11)
          .fontColor(this.phaseColor(SpeedPhase.UPLOAD))
          .backgroundColor(this.phaseBg(SpeedPhase.UPLOAD))
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
        Blank()
        Text(`已用 ${formatBytes(this.usedBytes)}`)
          .fontSize(10)
          .fontColor(C_TEXT2)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 实时曲线
      Row({ space: 2 }) {
        ForEach(this.bars, (v: number, i: number) => {
          Column()
            .width(4)
            .height(this.barHeight(v))
            .borderRadius(2)
            .backgroundColor(v > 0 ? (i === this.bars.length - 1 ? C_PRIMARY : '#4D0A59F7') : '#14000000')
        }, (v: number, i: number) => `${i}_${v}_${this.bars.length}`)
      }
      .width('100%')
      .height(44)
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Bottom)

      Button(this.running ? '停止测速' : '开始测速')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.running ? C_DANGER : '#FFFFFF')
        .backgroundColor(this.running ? '#14D94838' : C_PRIMARY)
        .height(46)
        .borderRadius(23)
        .width('100%')
        .onClick(() => {
          this.onStartClick();
        })

      if (this.errMsg !== '') {
        Text(this.errMsg)
          .fontSize(11)
          .fontColor(C_WARN)
          .width('100%')
          .padding(8)
          .backgroundColor(C_WARN_BG)
          .borderRadius(8)
      }

      Text('全程约 11 秒：先测延迟，再用 6 条并发流下载 6 秒（前 1.2 秒爬坡不计入），最后测上传。')
        .fontSize(10)
        .fontColor(C_TEXT2)
        .width('100%')
        .lineHeight(15)
    }
    .alignItems(HorizontalAlign.Center)
    .cardStyle()
  }

  private latencyChipText(): string {
    if (this.latencyMs > 0) {
      return `延迟 ${this.latencyMs}ms`;
    }
    return '延迟';
  }

  // ---- 测速源 ----

  @Builder
  SourceCard() {
    Column({ space: 10 }) {
      Row() {
        Text('测速源')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(this.netLabel)
          .fontSize(11)
          .fontColor(this.netCellular ? C_WARN : C_TEXT2)
          .backgroundColor(this.netCellular ? C_WARN_BG : '#0F000000')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(999)
      }
      .width('100%')

      Select(this.sourceOptions())
        .selected(this.sourceIdx)
        .value(SPEED_SOURCES[this.sourceIdx].name)
        .font({ size: 14 })
        .width('100%')
        .enabled(!this.running)
        .onSelect((index: number) => {
          this.sourceIdx = index;
        })

      Text(SPEED_SOURCES[this.sourceIdx].note)
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')

      if (this.sourceIdx === SPEED_SOURCES.length - 1) {
        Row({ space: 8 }) {
          TextInput({ text: this.customUrl, placeholder: 'https://your-server.com/big-file.bin' })
            .type(InputType.URL)
            .layoutWeight(1)
            .height(38)
            .fontSize(13)
            .enabled(!this.running)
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
            .enabled(!this.running)
            .onClick(() => {
              this.saveCustom();
            })
        }
        .width('100%')

        if (this.customList.length > 0) {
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
                  this.customUrl = item.url;
                  SourceStore.saveDraft(item.url);
                })
            }, (item: CustomSource) => `sp_${item.url}`)
          }
          .width('100%')
        }

        Text('⚠ 仅允许对自有或已获授权的服务器测速')
          .fontSize(11)
          .fontColor(C_WARN)
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 本次结果 ----

  @Builder
  ResultCard() {
    Column({ space: 12 }) {
      Row() {
        Text('本次结果')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text('复制')
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .onClick(() => {
            this.copyResult();
          })
      }
      .width('100%')

      Row({ space: 10 }) {
        this.MetricCell('下载', fmtMbps(this.rDown), 'Mbps', this.downMBs(), C_PRIMARY)
        this.MetricCell('上传', fmtMbps(this.rUp), 'Mbps', this.upMBs(), C_TEXT)
      }
      .width('100%')

      Row({ space: 10 }) {
        this.MetricCell('延迟', this.latencyText(), 'ms', 'TCP 建连时延', C_TEXT)
        this.MetricCell('抖动', this.rJitter > 0 ? `${this.rJitter}` : '—', 'ms', '越小越稳', C_TEXT)
      }
      .width('100%')

      Column({ space: 4 }) {
        Text(gradeText(this.rDown))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Text(gradeAdvice(this.rLatency, this.rJitter))
          .fontSize(11)
          .fontColor(C_TEXT2)
          .lineHeight(16)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(12)
      .backgroundColor('#0A000000')
      .borderRadius(10)

      Text(`${formatRecordTime(this.rTime)} · ${this.rSource} · 共消耗 ${formatBytes(this.rBytes)}`)
        .fontSize(10)
        .fontColor(C_TEXT2)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  @Builder
  MetricCell(label: string, value: string, unit: string, sub: string, color: string) {
    Column({ space: 2 }) {
      Text(label)
        .fontSize(11)
        .fontColor(C_TEXT2)
      Row({ space: 2 }) {
        Text(value)
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(color)
        Text(unit)
          .fontSize(10)
          .fontColor(C_TEXT2)
          .margin({ top: 6 })
      }
      .alignItems(VerticalAlign.Top)
      Text(sub)
        .fontSize(10)
        .fontColor(C_TEXT2)
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding(12)
    .backgroundColor('#0A000000')
    .borderRadius(10)
  }

  // ---- 历史记录 ----

  @Builder
  HistoryCard() {
    Column({ space: 10 }) {
      Row() {
        Text('测速记录')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text('清空')
          .fontSize(12)
          .fontColor(C_DANGER)
          .onClick(() => {
            this.doClear();
          })
      }
      .width('100%')

      ForEach(this.history, (r: SpeedResult, i: number) => {
        Column({ space: 4 }) {
          Row() {
            Text(formatRecordTime(r.ts))
              .fontSize(13)
              .fontColor(C_TEXT)
              .fontWeight(FontWeight.Medium)
              .layoutWeight(1)
            Text(`↓ ${fmtMbps(r.downMbps)} / ↑ ${fmtMbps(r.upMbps)} Mbps`)
              .fontSize(12)
              .fontColor(C_PRIMARY)
          }
          .width('100%')
          Row() {
            Text(`${r.latencyMs > 0 ? `${r.latencyMs}ms` : '延迟 —'} · 抖动 ${r.jitterMs}ms`)
              .fontSize(11)
              .fontColor(C_TEXT2)
              .layoutWeight(1)
            Text(formatBytes(r.bytes))
              .fontSize(11)
              .fontColor(C_TEXT2)
          }
          .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ top: 8, bottom: 8 })
        .border({ width: { bottom: 0.5 }, color: C_DIVIDER })
      }, (r: SpeedResult, i: number) => `${r.ts}_${i}`)
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 说明 ----

  @Builder
  NoticeCard() {
    Column({ space: 8 }) {
      Text('测速口径说明')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 速率单位为 Mbps（兆比特/秒），运营商与宽带套餐都用这个口径；除以 8 约等于 MB/s。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 下载用 6 条并发流，是测速工具的通行做法；单连接容易被服务端单流限速，测不出真实带宽。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 上传固定发往 Cloudflare 官方测速上传接口（不落盘存储），上行线路不佳时会显示「未测出」，不影响下载结果。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 延迟为 TCP 建连时延（鸿蒙不开放 ICMP，非系统 ping 的往返时延），数值通常略高于 ping。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 测速结果受测速源、Wi-Fi 频段、运营商出口影响，同一网络重复测 2~3 次取稳定值更可靠。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 测速会真实消耗流量（按速率几十到几百 MB 不等），移动数据下请确认套餐余量。')
        .fontSize(11)
        .fontColor(C_WARN)
        .lineHeight(16)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }
}
