/**
 * 网络信号 - 独立页面视图
 *
 * 「铁锅炖」里第一个纯「看」的工具：不压流量、不发请求，
 * 只把系统接口里关于当前网络的字段尽量摊开给用户看。
 *
 * 分三层展示：
 *  - 顶部大信号：当前承载（Wi-Fi / 移动网络）的强度可视化 + 质量评价
 *  - 网络概览：接口、MTU、链路带宽、IP / 网关 / DNS（任何承载都成立）
 *  - 承载详情：Wi-Fi 一整套（频段/信道/速率/标准/加密）或蜂窝一整套
 *    （运营商/制式/注册状态/漫游/NSA/载波聚合），附近 Wi-Fi 列表作为补充
 *
 * 刷新策略：2.5 秒静默轮询（信号是实时量），手动点刷新时顺带扫一次周边。
 */

import { promptAction, router } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetInfo, SignalSnapshot, WifiDetail, CellDetail, NearbyWifi, qualityByDbm } from '../service/NetInfo';
import { SignalBars, InfoRow } from '../components/SignalParts';
import {
  C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_WARN_BG, C_OK, C_DANGER, C_DIVIDER
} from '../model/Theme';

const REFRESH_MS: number = 2500;

@Styles
function cardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

@Component
export struct SignalView {
  @State snap: SignalSnapshot = new SignalSnapshot();
  @State loading: boolean = true;
  @State errorText: string = '';
  /** 最近若干次采样的 dBm，用来画一小段信号曲线 */
  @State history: number[] = [];

  private timer: number = -1;
  private busy: boolean = false;

  aboutToAppear(): void {
    this.refresh(true);
    this.timer = setInterval(() => {
      if (!this.busy) {
        this.refresh(false);
      }
    }, REFRESH_MS);
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private async refresh(withScan: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const s: SignalSnapshot = await NetInfo.collect(withScan);
      // 整体替换引用：@State 只观察第一层，改字段不会触发刷新
      this.snap = s;

      // 记录一段信号曲线（只放有效值，避免断网时被 0 拉平）
      const dbm: number = s.wifi !== null ? s.wifi.rssi : (s.cell !== null ? s.cell.dbm : 0);
      if (dbm !== 0) {
        const h: number[] = this.history.slice();
        h.push(dbm);
        if (h.length > 40) {
          h.shift();
        }
        this.history = h;
      }
      this.errorText = '';
    } catch (err) {
      this.errorText = `读取网络信息失败：${(err as BusinessError).message}`;
    }
    this.busy = false;
    this.loading = false;
  }

  /** dBm → 曲线柱高：-40 满格，-120 贴底 */
  private histHeight(v: number): number {
    const k: number = (v + 120) / 80;
    return Math.max(3, Math.min(30, 3 + k * 27));
  }

  // ---------------- 取值辅助 ----------------

  private heroTitle(): string {
    const w: WifiDetail | null = this.snap.wifi;
    if (w !== null) {
      return w.ssid !== '' ? w.ssid : 'Wi-Fi 网络';
    }
    const c: CellDetail | null = this.snap.cell;
    if (c !== null) {
      return c.operator !== '' ? c.operator : '移动网络';
    }
    return this.snap.bearer;
  }

  private heroSub(): string {
    const w: WifiDetail | null = this.snap.wifi;
    if (w !== null) {
      return `${w.rssi} dBm · ${w.band} · 信道 ${w.channel}`;
    }
    const c: CellDetail | null = this.snap.cell;
    if (c !== null) {
      return `${c.tech} · ${c.dbm} dBm`;
    }
    return this.snap.available ? '—' : '当前没有可用网络';
  }

  private heroLevel(): number {
    const w: WifiDetail | null = this.snap.wifi;
    if (w !== null) {
      return w.level;
    }
    const c: CellDetail | null = this.snap.cell;
    if (c !== null) {
      return c.level;
    }
    return 0;
  }

  private heroColor(): string {
    return this.snap.isCellular ? C_WARN : C_PRIMARY;
  }

  private heroQuality(): string {
    const w: WifiDetail | null = this.snap.wifi;
    if (w !== null) {
      return qualityByDbm(w.rssi, true);
    }
    const c: CellDetail | null = this.snap.cell;
    if (c !== null) {
      return qualityByDbm(c.dbm, false);
    }
    return '—';
  }

  private qualityColor(): string {
    const q: string = this.heroQuality();
    if (q === '极佳' || q === '良好') {
      return C_OK;
    }
    if (q === '一般') {
      return C_WARN;
    }
    return C_DANGER;
  }

  private bandText(kbps: number): string {
    if (kbps <= 0) {
      return '—';
    }
    if (kbps >= 1000) {
      return `${(kbps / 1000).toFixed(0)} Mbps`;
    }
    return `${kbps} kbps`;
  }

  private speedText(mbps: number): string {
    return mbps > 0 ? `${mbps} Mbps` : '—';
  }

  private freqText(freq: number): string {
    return freq > 0 ? `${freq} MHz` : '—';
  }

  private yesNo(v: boolean): string {
    return v ? '是' : '否';
  }

  private join(arr: string[], emptyText: string): string {
    return arr.length > 0 ? arr.join('\n') : emptyText;
  }

  // ---------------- UI ----------------

  build() {
    Column() {
      // 顶部栏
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
          Text('网络信号')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text(this.snap.available
            ? `${this.snap.bearer} · 每 ${REFRESH_MS / 1000} 秒自动刷新`
            : (this.loading ? '正在读取…' : '当前无网络连接'))
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.loading ? '…' : '↻')
          .fontSize(20)
          .fontColor(C_PRIMARY)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(18)
          .onClick(() => {
            this.loading = true;
            this.refresh(true);
            promptAction.showToast({ message: '正在重新读取网络信息', duration: 1200 });
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 12 }) {
          this.HeroCard()

          if (this.errorText !== '') {
            Text(this.errorText)
              .fontSize(12)
              .fontColor(C_DANGER)
              .backgroundColor('#1AD94838')
              .width('100%')
              .padding(10)
              .borderRadius(10)
          }

          this.OverviewCard()

          this.CapsCard()

          if (this.snap.wifi !== null) {
            this.WifiCard()
          }

          if (this.snap.cells.length > 0) {
            this.CellCards()
          }

          if (this.snap.scan.length > 0) {
            this.NearbyCard()
          }

          this.PublicCard()

          if (this.snap.issues.length > 0) {
            this.IssuesCard()
          }

          this.FooterCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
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

  // ---- 大信号 ----

  @Builder
  HeroCard() {
    Column({ space: 14 }) {
      Row({ space: 16 }) {
        SignalBars({ level: this.heroLevel(), color: this.heroColor() })

        Column({ space: 4 }) {
          Text(this.heroTitle())
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.heroSub())
            .fontSize(12)
            .fontColor(C_TEXT2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(this.heroQuality())
              .fontSize(11)
              .fontColor('#FFFFFF')
              .backgroundColor(this.qualityColor())
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .borderRadius(999)
            Text(this.snap.bearer)
              .fontSize(11)
              .fontColor(C_TEXT)
              .backgroundColor('#0F000000')
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .borderRadius(999)
          }
          .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Row() {
        Column({ space: 2 }) {
          // 系统在某些机型/制式下会上报 5（超出 0~4），收口到 5 格内
          Text(`${Math.min(5, Math.max(0, this.heroLevel()) + 1)}/5`)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text('信号格')
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(this.snap.wifi !== null ? `${this.snap.wifi.rssi} dBm` :
            (this.snap.cell !== null ? `${this.snap.cell.dbm} dBm` : '—'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Text('信号强度')
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text(this.snap.wifi !== null ? this.snap.wifi.band : (this.snap.cell !== null ? this.snap.cell.tech : '—'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .maxLines(1)
          Text(this.snap.wifi !== null ? '频段' : '网络制式')
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      // 信号走势：每次刷新一个柱，能直观看出信号是在波动还是稳定
      if (this.history.length > 1) {
        Column({ space: 4 }) {
          Row({ space: 2 }) {
            ForEach(this.history, (v: number, i: number) => {
              Column()
                .width(4)
                .height(this.histHeight(v))
                .borderRadius(2)
                .backgroundColor(i === this.history.length - 1 ? this.heroColor() : '#33000000')
            }, (v: number, i: number) => `hh_${i}_${v}`)
          }
          .width('100%')
          .height(32)
          .alignItems(VerticalAlign.Bottom)
          .justifyContent(FlexAlign.End)

          Text(`信号走势 · 最近 ${this.history.length} 次采样（约 ${Math.round(this.history.length * REFRESH_MS / 1000)} 秒）`)
            .fontSize(10)
            .fontColor(C_TEXT2)
            .width('100%')
            .textAlign(TextAlign.End)
        }
        .width('100%')
      }
    }
    .cardStyle()
  }

  // ---- 网络概览 ----

  @Builder
  OverviewCard() {
    Column({ space: 0 }) {
      this.CardTitle('网络概览')

      InfoRow({ label: '承载类型', value: this.snap.bearer })
      InfoRow({ label: '网络接口', value: this.snap.iface !== '' ? this.snap.iface : '—' })
      InfoRow({
        label: '链路带宽估算',
        value: `↓ ${this.bandText(this.snap.downKbps)}　↑ ${this.bandText(this.snap.upKbps)}`
      })
      InfoRow({ label: 'MTU', value: this.snap.mtu > 0 ? `${this.snap.mtu} 字节` : '—' })
      InfoRow({ label: '本机 IP', value: this.join(this.snap.ipList, '—') })
      InfoRow({ label: '网关', value: this.join(this.snap.gateways, '—') })
      InfoRow({ label: 'DNS', value: this.join(this.snap.dnses, '—') })
      InfoRow({ label: 'HTTP 代理', value: this.snap.proxy !== '' ? this.snap.proxy : '未配置' })
      InfoRow({ label: '在线网络', value: this.netsText() })
      InfoRow({ label: '采样时间', value: this.timeText(), last: true })
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  private netsText(): string {
    if (this.snap.nets.length === 0) {
      return '—';
    }
    const parts: string[] = [];
    for (let i = 0; i < this.snap.nets.length; i++) {
      const n = this.snap.nets[i];
      parts.push(`${n.type} #${n.netId}${n.validated ? '' : '（未验证）'}`);
    }
    return parts.join('\n');
  }

  private timeText(): string {
    const d: Date = new Date(this.snap.updatedAt);
    const p2 = (v: number): string => v < 10 ? `0${v}` : `${v}`;
    return `${p2(d.getHours())}:${p2(d.getMinutes())}:${p2(d.getSeconds())}`;
  }

  // ---- 网络能力（system 说这条网能干什么） ----

  @Builder
  CapsCard() {
    Column({ space: 10 }) {
      this.CardTitle('网络能力')

      if (this.snap.netCaps.length === 0) {
        Text('系统未返回网络能力标签')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
      } else {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.snap.netCaps, (c: string, i: number) => {
            Text(c)
              .fontSize(12)
              .fontColor(C_PRIMARY)
              .backgroundColor(C_PRIMARY_BG)
              .padding({ left: 11, right: 11, top: 6, bottom: 6 })
              .borderRadius(999)
              .margin({ right: 8, bottom: 8 })
          }, (c: string, i: number) => `cap_${i}_${c}`)
        }
        .width('100%')

        Text('「已验证连通」表示系统探测到真正能上网；只有「可访问互联网」而没有「已验证」时，常见于需要网页登录的公共 Wi-Fi。')
          .fontSize(10)
          .fontColor(C_TEXT2)
          .lineHeight(15)
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- Wi-Fi 详情 ----

  @Builder
  WifiCard() {
    Column({ space: 0 }) {
      this.CardTitle('Wi-Fi 详情')

      InfoRow({ label: '网络名称', value: this.snap.wifi !== null && this.snap.wifi.ssid !== '' ? this.snap.wifi.ssid : '（隐藏网络）' })
      InfoRow({ label: '接入点 BSSID', value: this.snap.wifi !== null ? this.snap.wifi.bssid : '—' })
      InfoRow({
        label: '信号强度',
        value: this.snap.wifi !== null ? `${this.snap.wifi.rssi} dBm（${qualityByDbm(this.snap.wifi.rssi, true)}）` : '—'
      })
      InfoRow({ label: '信号等级', value: this.snap.wifi !== null ? `${this.snap.wifi.level + 1}/5 格` : '—' })
      InfoRow({ label: '频段', value: this.snap.wifi !== null ? this.snap.wifi.band : '—' })
      InfoRow({ label: '信道 / 频率', value: this.snap.wifi !== null ? `信道 ${this.snap.wifi.channel} · ${this.freqText(this.snap.wifi.frequency)}` : '—' })
      InfoRow({ label: '协商速率', value: this.snap.wifi !== null ? `${this.speedText(this.snap.wifi.linkSpeed)}（收 ${this.speedText(this.snap.wifi.rxLinkSpeed)}）` : '—' })
      InfoRow({
        label: '最大支持速率',
        value: this.snap.wifi !== null ? `发 ${this.speedText(this.snap.wifi.maxTx)} / 收 ${this.speedText(this.snap.wifi.maxRx)}` : '—'
      })
      InfoRow({ label: '信道宽度', value: this.snap.wifi !== null ? this.snap.wifi.width : '—' })
      InfoRow({ label: 'Wi-Fi 标准', value: this.snap.wifi !== null ? this.snap.wifi.standard : '—' })
      InfoRow({ label: '设备类别', value: this.snap.wifi !== null && this.snap.wifi.category !== '' ? this.snap.wifi.category : '—' })
      InfoRow({ label: '本机 MAC', value: this.snap.wifi !== null && this.snap.wifi.mac !== '' ? this.snap.wifi.mac : '（系统已隐藏）' })
      InfoRow({ label: '隐藏网络', value: this.snap.wifi !== null ? this.yesNo(this.snap.wifi.hidden) : '—', last: true })
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 移动网络详情（双卡各一张） ----

  @Builder
  CellCards() {
    Column({ space: 12 }) {
      ForEach(this.snap.cells, (c: CellDetail) => {
        this.CellBlock(c)
      }, (c: CellDetail) => `cell_${c.slot}_${c.dbm}_${c.operator}_${c.regState}_${c.nsa}_${c.caActive}`)
    }
    .width('100%')
  }

  @Builder
  CellBlock(c: CellDetail) {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Text(`卡槽 ${c.slot + 1}${c.isPrimary ? ' · 主卡' : ''}`)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(c.tech)
          .fontSize(11)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .padding({ left: 9, right: 9, top: 3, bottom: 3 })
          .borderRadius(999)
      }
      .width('100%')
      .padding({ bottom: 4 })

      InfoRow({ label: '运营商', value: c.operator !== '' ? c.operator : '—' })
      InfoRow({ label: '运营商标识', value: c.plmn !== '' ? `${c.plmn}（PLMN）` : '—' })
      InfoRow({ label: '网络制式', value: c.tech })
      InfoRow({ label: '信号强度', value: `${c.dbm} dBm（${qualityByDbm(c.dbm, false)}）` })
      InfoRow({ label: '信号等级', value: c.level >= 0 ? `${Math.min(5, c.level + 1)}/5 格` : '—' })
      InfoRow({
        label: '上报制式数',
        value: c.typesCount > 0 ? `${c.typesCount} 条${c.typesCount > 1 ? '（4G/5G 双连接）' : ''}` : '—'
      })
      InfoRow({ label: '注册状态', value: c.regState !== '' ? c.regState : '—' })
      InfoRow({ label: '5G 组网', value: c.nsa !== '' ? c.nsa : '—' })
      InfoRow({ label: '漫游', value: this.yesNo(c.roaming) })
      InfoRow({ label: '载波聚合', value: this.yesNo(c.caActive) })
      InfoRow({ label: '国家 / 地区', value: c.country !== '' ? c.country : '—', last: true })
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 出口信息（公网 IP / 归属地 / 运营商） ----

  @Builder
  PublicCard() {
    Column({ space: 0 }) {
      this.CardTitle('出口信息')

      InfoRow({ label: '公网 IP', value: this.snap.pubOk ? this.snap.pubIp : '—' })
      InfoRow({ label: '归属地', value: this.snap.pubRegion !== '' ? this.snap.pubRegion : '—' })
      InfoRow({ label: '出口运营商', value: this.snap.pubIsp !== '' ? this.snap.pubIsp : '—' })
      InfoRow({
        label: '查询结果',
        value: this.snap.pubOk ? `正常 · 耗时 ${this.snap.pubMs} ms` : (this.snap.pubErr !== '' ? this.snap.pubErr : '未查询'),
        last: true
      })
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 附近 Wi-Fi ----

  @Builder
  NearbyCard() {
    Column({ space: 8 }) {
      Row() {
        Text('附近 Wi-Fi')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(`前 ${this.snap.scan.length} 个 · 按强度排序`)
          .fontSize(10)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      if (this.snap.channelHint !== '') {
        Text(this.snap.channelHint)
          .fontSize(11)
          .fontColor(C_TEXT2)
          .lineHeight(16)
          .width('100%')
          .padding({ bottom: 4 })
      }

      ForEach(this.snap.scan, (n: NearbyWifi, i: number) => {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(n.ssid)
              .fontSize(13)
              .fontColor(C_TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(`${n.band} · 信道 ${n.channel} · ${n.security}`)
              .fontSize(10)
              .fontColor(C_TEXT2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row({ space: 3 }) {
            ForEach([0, 1, 2, 3], (k: number) => {
              Column()
                .width(5)
                .height(5)
                .borderRadius(3)
                .backgroundColor(k <= n.level ? C_PRIMARY : '#1F182431')
            }, (k: number) => `d_${k}`)
          }

          Text(`${n.rssi}`)
            .fontSize(12)
            .fontColor(C_TEXT2)
            .width(40)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .padding({ top: 7, bottom: 7 })
        .alignItems(VerticalAlign.Center)
        .border({ width: { top: i === 0 ? 0 : 0.5 }, color: C_DIVIDER })
      }, (n: NearbyWifi, i: number) => `nw_${n.bssid}_${n.rssi}_${i}`)
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 采集问题 ----

  @Builder
  IssuesCard() {
    Column({ space: 6 }) {
      Text('部分信息读不到')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_WARN)
        .width('100%')
      Text('下面这些字段系统没有返回，通常是权限或机型限制，不影响其余数据：')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')
        .lineHeight(16)
      ForEach(this.snap.issues, (s: string, i: number) => {
        Text(`· ${s}`)
          .fontSize(11)
          .fontColor(C_TEXT2)
          .width('100%')
          .lineHeight(16)
      }, (s: string, i: number) => `is_${i}_${s}`)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .backgroundColor(C_WARN_BG)
    .borderRadius(14)
  }

  // ---- 说明 ----

  @Builder
  FooterCard() {
    Column({ space: 6 }) {
      Text('怎么读这些数')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
      Text('· dBm 是绝对功率，越接近 0 越强：Wi-Fi -50 很好、-80 以下容易掉线；蜂窝 -85 以上很好、-110 以下基本不可用。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 信号格由系统换算（Wi-Fi 按 RSSI 与频段，蜂窝按制式），不同机型阈值略有差异。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 数据全部来自系统网络接口，只在本机展示，不上传、不缓存。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 「出口信息」会向公开 IP 接口发一次几 KB 的请求（点刷新或首次进入时），用于确认真正对外的 IP 与运营商。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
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
