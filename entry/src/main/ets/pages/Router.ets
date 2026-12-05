/**
 * 路由器监控 - 页面视图
 *
 * 「铁锅炖」里的设备看板：盯住网关这个网络出口，
 * 看它在不在线、回话快不快、管理页通不通，状态变了自动记一笔。
 *
 * 风格上与全局卡片式 UI 一致，但首屏用深色渐变仪表盘做出「监控大屏」的质感：
 * 环形健康度 + 呼吸状态灯 + 实时延迟柱状走势，往下是统计、端口、事件时间线。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { RouterMonitor, RouterStatus, RouterEvent, RouterStore } from '../service/RouterMonitor';
import { RouterPortState } from '../service/RouterMonitor';
import { RouterInfo, RouterDetail, RouterIdentity, RouterPortFull } from '../service/RouterInfo';
import { LanScan, LanNet } from '../service/LanScan';
import { InfoRow, SignalBars } from '../components/SignalParts';
import {
  C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_OK, C_WARN, C_WARN_BG, C_DANGER, C_DIVIDER
} from '../model/Theme';

const MAX_HISTORY: number = 40;

@Styles
function cardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

@Styles
function heroStyle() {
  .width('100%')
  .borderRadius(18)
  .padding(18)
  .linearGradient({
    angle: 135,
    colors: [['#1B2F73', 0], ['#5B2BB7', 1]]
  })
}

@Component
export struct RouterView {
  @State net: LanNet | null = null;
  @State status: RouterStatus = new RouterStatus();
  @State history: number[] = [];
  @State events: RouterEvent[] = [];
  @State monitoring: boolean = false;
  @State intervalSec: number = 3;
  /** 呼吸灯相位，700ms 翻转一次 */
  @State pulse: boolean = false;
  @State loading: boolean = true;
  @State errText: string = '';
  /** 路由器深度信息（Wi-Fi 链路 / 设备指纹 / 扩展端口 / 公网出口） */
  @State detail: RouterDetail = new RouterDetail();
  @State detailLoading: boolean = true;

  private sampleTimer: number = -1;
  private pulseTimer: number = -1;
  private busy: boolean = false;
  private hadSample: boolean = false;

  aboutToAppear(): void {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      RouterStore.init(ctx);
    } catch (err) {
      this.errText = '本地存储初始化失败，事件可能无法保存。';
    }
    this.restore();
    this.loadNet();
    this.pulseTimer = setInterval(() => {
      this.pulse = !this.pulse;
    }, 700);
  }

  aboutToDisappear(): void {
    if (this.sampleTimer >= 0) {
      clearInterval(this.sampleTimer);
      this.sampleTimer = -1;
    }
    if (this.pulseTimer >= 0) {
      clearInterval(this.pulseTimer);
      this.pulseTimer = -1;
    }
  }

  private async restore(): Promise<void> {
    const h: number[] = await RouterStore.loadHistory();
    if (h.length > 0) {
      this.history = h.length > MAX_HISTORY ? h.slice(h.length - MAX_HISTORY) : h;
    }
    this.events = await RouterStore.loadEvents();
  }

  private loadNet(): void {
    this.errText = '';
    LanScan.describe().then((n: LanNet | null) => {
      if (n === null) {
        this.errText = '没读到本机 IPv4 —— 路由器监控需要连上 Wi-Fi 或网线。移动数据下没有可探测的局域网网关。';
        this.loading = false;
        return;
      }
      this.net = n;
      this.loading = false;
      this.start();
      this.loadDetail();
    });
  }

  /** 深度采集：Wi-Fi 链路 / 设备指纹 / 扩展端口 / 公网出口，慢，进页面与手动刷新时各一次 */
  private loadDetail(): void {
    if (this.net === null) {
      return;
    }
    this.detailLoading = true;
    const net: LanNet = this.net;
    RouterInfo.collect(net, true).then((d: RouterDetail) => {
      this.detail = d;
      this.detailLoading = false;
    }).catch((err: BusinessError) => {
      this.detailLoading = false;
    });
  }

  private start(): void {
    if (this.monitoring || this.net === null) {
      return;
    }
    this.monitoring = true;
    this.tick();
    this.sampleTimer = setInterval(() => {
      this.tick();
    }, this.intervalSec * 1000);
  }

  private stop(): void {
    this.monitoring = false;
    if (this.sampleTimer >= 0) {
      clearInterval(this.sampleTimer);
      this.sampleTimer = -1;
    }
    RouterStore.addEvent('stop', '已暂停监控');
    promptAction.showToast({ message: '已暂停，数据保留', duration: 1500 });
  }

  private changeInterval(v: number): void {
    if (this.intervalSec === v) {
      return;
    }
    this.intervalSec = v;
    if (this.monitoring) {
      if (this.sampleTimer >= 0) {
        clearInterval(this.sampleTimer);
      }
      this.sampleTimer = setInterval(() => {
        this.tick();
      }, v * 1000);
    }
    promptAction.showToast({ message: `采样间隔改为 ${v} 秒`, duration: 1200 });
  }

  private async tick(): Promise<void> {
    if (this.busy || this.net === null) {
      return;
    }
    this.busy = true;
    const net: LanNet = this.net;
    try {
      const s: RouterStatus = await RouterMonitor.probe(net, this.history);
      const prev: RouterStatus = this.status;

      if (!this.hadSample) {
        this.hadSample = true;
        await RouterStore.addEvent('start', `开始监控网关 ${s.gateway}`);
      } else {
        if (prev.online && !s.online) {
          await RouterStore.addEvent('offline', `网关 ${s.gateway} 不可达`);
        } else if (!prev.online && s.online) {
          await RouterStore.addEvent('online', `网关 ${s.gateway} 恢复在线`);
        }
        if (s.online && s.latency > 100 && (prev.latency <= 100 || !prev.online)) {
          await RouterStore.addEvent('slow', `延迟升高到 ${s.latency} ms`);
        }
        if (s.online && s.latency <= 100 && prev.latency > 100) {
          await RouterStore.addEvent('normal', `延迟回落到 ${s.latency} ms`);
        }
      }

      this.status = s;
      const h: number[] = this.history.slice();
      h.push(s.online ? s.latency : -1);
      if (h.length > MAX_HISTORY) {
        h.shift();
      }
      this.history = h;
      RouterStore.saveHistory(h);
      this.events = await RouterStore.loadEvents();
      this.errText = '';
    } catch (err) {
      this.errText = `采样失败：${(err as BusinessError).message}`;
    }
    this.busy = false;
  }

  private clearEvents(): void {
    RouterStore.clearEvents().then(() => {
      this.events = [];
      promptAction.showToast({ message: '事件已清空', duration: 1200 });
    });
  }

  // ---------------- 取值辅助 ----------------

  private openPortCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.detail.ports.length; i++) {
      if (this.detail.ports[i].open) {
        n++;
      }
    }
    return n;
  }

  private scoreColor(): string {
    if (this.status.score >= 90) {
      return '#4ADE80';
    }
    if (this.status.score >= 75) {
      return '#7DD3FC';
    }
    if (this.status.score >= 50) {
      return '#FBBF24';
    }
    return '#F87171';
  }

  private barHeight(v: number): number {
    if (v < 0) {
      return 5;
    }
    return 5 + Math.min(200, v) / 200 * 35;
  }

  private barColor(v: number, i: number): string {
    if (v < 0) {
      return '#D94838';
    }
    let c: string = v <= 20 ? '#0EA96E' : (v <= 80 ? '#0A59F7' : (v <= 150 ? '#E6820C' : '#D94838'));
    if (i === this.history.length - 1) {
      c = this.status.online ? '#0A59F7' : '#D94838';
    }
    return c;
  }

  private eventColor(kind: string): string {
    if (kind === 'offline') {
      return C_DANGER;
    }
    if (kind === 'online' || kind === 'normal') {
      return C_OK;
    }
    if (kind === 'slow') {
      return C_WARN;
    }
    return '#9AA5B1';
  }

  private timeText(at: number): string {
    if (at <= 0) {
      return '—';
    }
    const d: Date = new Date(at);
    const p2 = (v: number): string => v < 10 ? `0${v}` : `${v}`;
    return `${p2(d.getHours())}:${p2(d.getMinutes())}:${p2(d.getSeconds())}`;
  }

  private msText(v: number): string {
    return v > 0 ? `${v}` : '—';
  }

  private dnsText(): string {
    return this.status.dns.length > 0 ? this.status.dns.join('\n') : '—';
  }

  // ---------------- UI ----------------

  build() {
    Column() {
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
          Text('路由器监控')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text(this.net !== null
            ? `网关 ${this.net.gateway !== '' ? this.net.gateway : '—'} · 每 ${this.intervalSec} 秒采样`
            : (this.loading ? '正在识别网关…' : '未识别到局域网'))
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.monitoring ? '❚❚' : '▶')
          .fontSize(15)
          .fontColor(this.monitoring ? C_DANGER : C_PRIMARY)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.monitoring ? '#1AD94838' : C_PRIMARY_BG)
          .borderRadius(18)
          .onClick(() => {
            if (this.monitoring) {
              this.stop();
            } else {
              this.start();
            }
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 12 }) {
          if (this.errText !== '') {
            Text(this.errText)
              .fontSize(12)
              .fontColor(C_WARN)
              .backgroundColor(C_WARN_BG)
              .width('100%')
              .padding(12)
              .borderRadius(12)
              .lineHeight(17)
          }

          this.HeroCard()

          this.IdentityCard()

          this.ControlCard()

          this.ChartCard()

          this.StatCard()

          this.WifiLinkCard()

          this.DeepPortsCard()

          this.PublicCard()

          this.PortsCard()

          this.InfoCard()

          this.EventsCard()

          this.TipsCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 18 })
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

  // ---- 深色仪表 Hero ----

  @Builder
  HeroCard() {
    Column({ space: 16 }) {
      Row({ space: 14 }) {
        Stack() {
          Progress({ value: this.status.score, total: 100, type: ProgressType.Ring })
            .width(98)
            .height(98)
            .color(this.scoreColor())
            .backgroundColor('#3DFFFFFF')
          Column({ space: 0 }) {
            Text(`${this.status.score}`)
              .fontSize(34)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .lineHeight(40)
            Text('健康度')
              .fontSize(10)
              .fontColor('#C9D4FF')
          }
          .alignItems(HorizontalAlign.Center)
        }
        .width(98)
        .height(98)

        Column({ space: 6 }) {
          Row({ space: 7 }) {
            Column()
              .width(10)
              .height(10)
              .borderRadius(5)
              .backgroundColor(this.status.online ? '#4ADE80' : '#F87171')
              .opacity(this.pulse ? 1 : 0.35)
              .animation({
                duration: 700,
                curve: Curve.EaseInOut,
                iterations: -1,
                playMode: PlayMode.Alternate
              })
            Text(this.status.state)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
            Text(this.status.level)
              .fontSize(10)
              .fontColor('#FFFFFF')
              .backgroundColor('#33FFFFFF')
              .borderRadius(999)
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          }
          .alignItems(VerticalAlign.Center)

          Text(this.status.gateway !== '' ? this.status.gateway : '—')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row({ space: 5 }) {
            Text(this.status.latency > 0 ? `${this.status.latency}` : '—')
              .fontSize(23)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.scoreColor())
            Text('ms 当前延迟')
              .fontSize(11)
              .fontColor('#C9D4FF')
          }
          .alignItems(VerticalAlign.Bottom)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      Row() {
        Column({ space: 3 }) {
          Text('本机 IP')
            .fontSize(10)
            .fontColor('#A8B6E8')
          Text(this.status.localIp !== '' ? this.status.localIp : '—')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 3 }) {
          Text('所在网段')
            .fontSize(10)
            .fontColor('#A8B6E8')
          Text(this.status.subnet !== '' ? this.status.subnet : '—')
            .fontSize(12)
            .fontColor('#FFFFFF')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 3 }) {
          Text('管理页')
            .fontSize(10)
            .fontColor('#A8B6E8')
          Text(this.status.webAdmin ? '可达' : '未响应')
            .fontSize(12)
            .fontColor(this.status.webAdmin ? '#4ADE80' : '#FFC9C9')
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ top: 12 })
      .border({ width: { top: 0.5 }, color: '#66FFFFFF' })
    }
    .heroStyle()
  }

  // ---- 设备身份（管理页指纹） ----

  @Builder
  IdentityCard() {
    Column({ space: 10 }) {
      Row() {
        Text('设备身份')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text(this.detailLoading ? '读取中…' : '管理页指纹')
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      if (this.detailLoading) {
        Text('正在读网关管理页、探测服务端口…')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      } else {
        Row({ space: 12 }) {
          Column() {
            Text(this.detail.identity.brand !== '' ? this.detail.identity.brand : '未知品牌')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.detail.identity.brand !== '' ? C_PRIMARY : C_TEXT2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.detail.identity.brand !== '') {
            Text('已识别')
              .fontSize(10)
              .fontColor(C_OK)
              .backgroundColor('#E7F7EF')
              .borderRadius(999)
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
          }
        }
        .width('100%')

        if (this.detail.identity.title !== '') {
          InfoRow({ label: '页面标题', value: this.detail.identity.title })
        }
        if (this.detail.identity.server !== '') {
          InfoRow({ label: 'Server 头', value: this.detail.identity.server })
        }
        InfoRow({
          label: '管理页响应',
          value: this.detail.identity.code > 0 ? `HTTP ${this.detail.identity.code}` : '—',
          last: true
        })
        Text(this.detail.identity.note)
          .fontSize(11)
          .fontColor(C_TEXT2)
          .lineHeight(16)
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- Wi-Fi 链路（连的是哪个路由器、信道、速率、信号） ----

  @Builder
  WifiLinkCard() {
    Column({ space: 8 }) {
      Row() {
        Text('Wi-Fi 链路')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        if (this.detail.snap.wifi !== null) {
          SignalBars({ level: this.detail.snap.wifi.level, color: C_PRIMARY })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.detailLoading) {
        Text('读取中…').fontSize(12).fontColor(C_TEXT2).width('100%')
      } else if (this.detail.snap.wifi !== null) {
        InfoRow({ label: '网络名 SSID', value: this.detail.snap.wifi.ssid })
        InfoRow({ label: '路由器 MAC', value: this.detail.snap.wifi.bssid })
        InfoRow({
          label: '频段 / 信道',
          value: `${this.detail.snap.wifi.band} · 信道 ${this.detail.snap.wifi.channel} · ${this.detail.snap.wifi.width}`
        })
        InfoRow({
          label: 'Wi-Fi 标准',
          value: this.detail.snap.wifi.standard !== '' ? this.detail.snap.wifi.standard : '—'
        })
        InfoRow({
          label: '协商速率',
          value: `↓ ${this.detail.snap.wifi.rxLinkSpeed} / ↑ ${this.detail.snap.wifi.linkSpeed} Mbps`
        })
        InfoRow({
          label: '信号强度',
          value: `${this.detail.snap.wifi.rssi} dBm · ${this.detail.snap.wifi.security}`
        })
        InfoRow({ label: '本机 IP', value: this.detail.snap.ipList.length > 0 ? this.detail.snap.ipList[0] : '—', last: true })
      } else {
        Text(this.detail.snap.bearer !== ''
          ? `当前走的是${this.detail.snap.bearer}，没有 Wi-Fi 链路可读。`
          : '未连 Wi-Fi，这一卡只在 Wi-Fi 下有数据。')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .lineHeight(17)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 扩展端口指纹（比快采样更多服务） ----

  @Builder
  DeepPortsCard() {
    Column({ space: 10 }) {
      Row() {
        Text('服务端口')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text(this.detailLoading
          ? '探测中…'
          : `${this.openPortCount()} / ${this.detail.ports.length} 开放`)
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      if (this.detailLoading) {
        Text('并发探测 18 个常见路由服务端口…')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
      } else {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.detail.ports, (p: RouterPortFull) => {
            Row({ space: 4 }) {
              Column()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(p.open ? C_OK : '#33000000')
              Text(`${p.name}`)
                .fontSize(11)
                .fontColor(p.open ? C_TEXT : C_TEXT2)
            }
            .padding({ left: 9, right: 9, top: 6, bottom: 6 })
            .margin({ right: 6, bottom: 6 })
            .borderRadius(8)
            .backgroundColor(p.open ? '#E7F7EF' : '#F5F6F7')
          }, (p: RouterPortFull) => `dp_${p.port}`)
        }
        .width('100%')

        Text('开放组合能看出这台设备开了哪些服务（管理 / 共享 / 发现 / 存储）。')
          .fontSize(11)
          .fontColor(C_TEXT2)
          .lineHeight(15)
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 公网出口（判断宽带运营商 / 是否有 NAT） ----

  @Builder
  PublicCard() {
    Column({ space: 0 }) {
      this.CardTitle('公网出口')
      if (this.detailLoading) {
        Text('读取中…').fontSize(12).fontColor(C_TEXT2).width('100%')
      } else if (this.detail.snap.pubOk) {
        InfoRow({ label: '公网 IP', value: this.detail.snap.pubIp })
        InfoRow({ label: '归属地', value: this.detail.snap.pubRegion !== '' ? this.detail.snap.pubRegion : '—' })
        InfoRow({ label: '运营商', value: this.detail.snap.pubIsp !== '' ? this.detail.snap.pubIsp : '—' })
        InfoRow({
          label: '内外网',
          value: this.detail.snap.pubIp !== '' && this.detail.snap.ipList.length > 0 &&
                 this.detail.snap.pubIp !== this.detail.snap.ipList[0]
            ? '经 NAT 转换（内网 → 公网）' : '—',
          last: true
        })
      } else {
        Text(this.detail.snap.pubErr !== '' ? `未查到：${this.detail.snap.pubErr}` : '未查询')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 监控控制 ----

  @Builder
  ControlCard() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Button(this.monitoring ? '暂停监控' : '开始监控')
          .fontSize(14)
          .height(38)
          .layoutWeight(1)
          .backgroundColor(this.monitoring ? '#1AD94838' : C_PRIMARY)
          .fontColor(this.monitoring ? C_DANGER : '#FFFFFF')
          .onClick(() => {
            if (this.monitoring) {
              this.stop();
            } else {
              this.start();
            }
          })

        Text('刷新')
          .fontSize(12)
          .fontColor(this.detailLoading ? C_TEXT2 : C_PRIMARY)
          .padding({ left: 6, right: 6, top: 6, bottom: 6 })
          .onClick(() => {
            if (!this.detailLoading) {
              this.loadDetail();
              promptAction.showToast({ message: '正在重读路由器信息…', duration: 1200 });
            }
          })

        Row({ space: 5 }) {
          ForEach([2, 3, 5] as number[], (v: number) => {
            Text(`${v}s`)
              .fontSize(12)
              .fontColor(this.intervalSec === v ? C_PRIMARY : C_TEXT2)
              .backgroundColor(this.intervalSec === v ? C_PRIMARY_BG : '#0F182431')
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .borderRadius(8)
              .onClick(() => {
                this.changeInterval(v);
              })
          }, (v: number) => `iv_${v}`)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .cardStyle()
  }

  // ---- 实时曲线 ----

  @Builder
  ChartCard() {
    Column({ space: 10 }) {
      Row() {
        Text('延迟走势')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text(this.history.length > 0 ? `最近 ${this.history.length} 次` : '等待采样')
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      if (this.history.length > 0) {
        Row({ space: 2 }) {
          ForEach(this.history, (v: number, i: number) => {
            Column()
              .width(5)
              .height(this.barHeight(v))
              .borderRadius(2)
              .backgroundColor(this.barColor(v, i))
          }, (v: number, i: number) => `bar_${i}_${v}`)
        }
        .width('100%')
        .height(46)
        .alignItems(VerticalAlign.Bottom)
        .justifyContent(FlexAlign.End)

        Row() {
          Text('0')
            .fontSize(10)
            .fontColor(C_TEXT2)
          Blank()
          Text('100 ms')
            .fontSize(10)
            .fontColor(C_TEXT2)
          Blank()
          Text('200 ms+')
            .fontSize(10)
            .fontColor(C_TEXT2)
        }
        .width('100%')
      } else {
        Text('开始监控后，这里会实时画出到网关的延迟波动。')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .padding({ top: 8, bottom: 6 })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 统计宫格 ----

  @Builder
  StatCard() {
    Column({ space: 0 }) {
      this.CardTitle('本次监控统计')

      Row() {
        StatCell({ label: '当前', value: this.status.latency > 0 ? `${this.status.latency}ms` : '—', color: C_PRIMARY })
        StatCell({ label: '平均', value: this.status.avgMs > 0 ? `${this.status.avgMs}ms` : '—', color: C_TEXT })
        StatCell({ label: '最低', value: this.status.minMs > 0 ? `${this.status.minMs}ms` : '—', color: C_OK })
      }
      .width('100%')

      Row() {
        StatCell({ label: '最高', value: this.status.maxMs > 0 ? `${this.status.maxMs}ms` : '—', color: C_WARN })
        StatCell({ label: '抖动', value: this.status.jitter > 0 ? `${this.status.jitter}ms` : '—', color: C_TEXT })
        StatCell({ label: '丢包', value: `${this.status.loss}%`, color: this.status.loss > 0 ? C_DANGER : C_OK })
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 端口状态灯 ----

  @Builder
  PortsCard() {
    Column({ space: 10 }) {
      Row() {
        Text('网关服务')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text(this.status.webAdmin ? '管理页可达' : '管理页未响应')
          .fontSize(11)
          .fontColor(this.status.webAdmin ? C_OK : C_TEXT2)
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.status.ports, (p: RouterPortState) => {
          Column({ space: 6 }) {
            Row({ space: 5 }) {
              Column()
                .width(7)
                .height(7)
                .borderRadius(4)
                .backgroundColor(p.open ? C_OK : '#33000000')
              Text(p.name)
                .fontSize(12)
                .fontColor(C_TEXT)
                .maxLines(1)
            }
            .width('100%')

            Text(p.open ? `${p.ms} ms` : '未开放')
              .fontSize(11)
              .fontColor(p.open ? C_OK : C_TEXT2)
              .width('100%')
          }
          .width('30%')
          .padding(9)
          .backgroundColor(p.open ? '#E7F7EF' : '#F5F6F7')
          .borderRadius(10)
          .margin({ right: 6, bottom: 8 })
        }, (p: RouterPortState) => `port_${p.port}`)
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 网络信息 ----

  @Builder
  InfoCard() {
    Column({ space: 0 }) {
      this.CardTitle('网络信息')
      InfoRow({ label: '网关地址', value: this.status.gateway !== '' ? this.status.gateway : '—' })
      InfoRow({ label: '本机地址', value: this.status.localIp !== '' ? this.status.localIp : '—' })
      InfoRow({ label: '所在网段', value: this.status.subnet !== '' ? this.status.subnet : '—' })
      InfoRow({ label: 'DNS 服务器', value: this.dnsText() })
      InfoRow({ label: '最近采样', value: this.timeText(this.status.checkedAt), last: true })
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 事件时间线 ----

  @Builder
  EventsCard() {
    Column({ space: 8 }) {
      Row() {
        Text('状态事件')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text('清空')
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .onClick(() => {
            this.clearEvents();
          })
      }
      .width('100%')

      if (this.events.length === 0) {
        Text('还没有事件。掉线、恢复、延迟飙升会自动记在这里。')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .padding({ top: 6, bottom: 4 })
      } else {
        ForEach(this.events, (ev: RouterEvent, i: number) => {
          Row({ space: 10 }) {
            Column()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.eventColor(ev.kind))
              .margin({ top: 5 })
            Column({ space: 2 }) {
              Text(ev.text)
                .fontSize(13)
                .fontColor(C_TEXT)
                .width('100%')
              Text(this.timeText(ev.at))
                .fontSize(10)
                .fontColor(C_TEXT2)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 6, bottom: 6 })
          .alignItems(VerticalAlign.Top)
        }, (ev: RouterEvent, i: number) => `ev_${ev.at}_${i}`)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 说明 ----

  @Builder
  TipsCard() {
    Column({ space: 6 }) {
      Text('怎么读这块看板')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
      Text('· 延迟是 TCP 握手耗时，近似往返时延；鸿蒙不向普通应用开放 ICMP，所以不是系统 ping 的数值。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 健康度综合在线状态、延迟、丢包和管理页可达性打分，只用于看趋势，不是路由器性能跑分。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 设备身份来自网关管理页的 Server 响应头与页面标题，只猜品牌不读型号细节；改成 HTTPS 或要登录的路由器会读不到，属正常。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· Wi-Fi 链路读的是你连上的那台路由器（SSID / 路由器 MAC / 信道 / 协商速率 / 信号），走以太网或移动数据时这一卡为空。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 能看：在不在线、回话快慢、管理页指纹、服务端口、Wi-Fi 链路、公网出口与运营商。看不到：CPU / 内存 / 在线终端数 / WAN 速率——这些要登录路由器后台才有。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 只探本机所在网络的网关，不登录、不试口令、不跨网段。数据只留在本机。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  @Builder
  CardTitle(title: string) {
    Row() {
      Text(title)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
    }
    .width('100%')
    .padding({ bottom: 4 })
  }
}

/**
 * 统计格：必须用 @Component + @Prop。
 * @Builder 按值传参只取首次渲染的值，延迟数值每次采样都在变，用 Builder 会一直显示「—」。
 */
@Component
struct StatCell {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop color: string = C_TEXT;

  build() {
    Column({ space: 4 }) {
      Text(this.value)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.color)
        .maxLines(1)
      Text(this.label)
        .fontSize(11)
        .fontColor(C_TEXT2)
    }
    .layoutWeight(1)
    .padding({ top: 10, bottom: 10 })
    .alignItems(HorizontalAlign.Center)
  }
}
