/**
 * 网络工具箱
 *
 * 提供压测之外的网络诊断能力：
 *  - 连通性测试（TCP Ping）：用建连耗时近似时延，取最小/平均/最大与丢包率
 *  - 端口探测（telnet 等价）：判断目标端口是否开放
 *  - DNS 解析：域名到 IP
 *  - HTTP 探测：状态码、总耗时、响应大小
 *
 * 注：鸿蒙不向普通应用开放 ICMP，故「Ping」为 TCP 握手时延，非 ICMP 往返时延。
 */

import { promptAction, router } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { NetTools, TcpProbeResult, DnsResult, HttpProbeResult, delay } from '../service/NetTools';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_DANGER, C_OK, C_DIVIDER, C_CHIP_BG }
  from '../model/Theme';

/** 单次 ping 的采样次数 */
const PING_COUNT: number = 4;
/** 每次 ping 之间的间隔（毫秒） */
const PING_GAP_MS: number = 300;

@Styles
function cardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

@Component
export struct ToolsView {
  @State host: string = 'mirrors.cernet.edu.cn';
  @State portText: string = '443';
  @State dnsHost: string = 'mirrors.cernet.edu.cn';
  @State httpUrl: string = 'https://mirrors.cernet.edu.cn/';

  @State pinging: boolean = false;
  @State pingLines: string[] = [];
  @State pingSummary: string = '';
  @State pingOk: boolean = false;

  @State dnsBusy: boolean = false;
  @State dnsLines: string[] = [];

  @State httpBusy: boolean = false;
  @State httpSummary: string = '';

  build() {
    Column() {
      // 顶部标题栏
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
          Text('网络诊断')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text('连通性 / 端口 / DNS / HTTP 探测')
            .fontSize(11)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 12 }) {
          this.PingCard()
          this.DnsCard()
          this.HttpCard()
          this.TipCard()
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

  // ---- 连通性 / 端口探测 ----

  @Builder
  PingCard() {
    Column({ space: 12 }) {
      Text('连通性测试')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      Row({ space: 8 }) {
        TextInput({ text: this.host, placeholder: '主机名或 IP' })
          .type(InputType.Normal)
          .layoutWeight(1)
          .height(38)
          .fontSize(14)
          .onChange((v: string) => {
            this.host = v;
          })
        TextInput({ text: this.portText, placeholder: '端口' })
          .type(InputType.Number)
          .width(88)
          .height(38)
          .fontSize(14)
          .onChange((v: string) => {
            this.portText = v;
          })
      }
      .width('100%')

      Row({ space: 10 }) {
        Button(this.pinging ? '测试中…' : `测试连接（${PING_COUNT} 次）`)
          .fontSize(14)
          .fontColor('#FFFFFF')
          .backgroundColor(this.pinging ? '#7A0A59F7' : C_PRIMARY)
          .height(40)
          .borderRadius(20)
          .layoutWeight(1)
          .enabled(!this.pinging)
          .onClick(() => {
            this.doPing();
          })
      }
      .width('100%')

      if (this.pingLines.length > 0) {
        Column({ space: 4 }) {
          ForEach(this.pingLines, (line: string, i: number) => {
            Text(line)
              .fontSize(12)
              .fontColor(line.indexOf('失败') >= 0 ? C_DANGER : C_TEXT)
              .width('100%')
          }, (line: string, i: number) => `${i}_${line}`)
        }
        .width('100%')
        .padding(10)
        .backgroundColor('#0A000000')
        .borderRadius(8)
      }

      if (this.pingSummary !== '') {
        Text(this.pingSummary)
          .fontSize(12)
          .fontColor(this.pingOk ? C_OK : C_DANGER)
          .width('100%')
          .padding(10)
          .backgroundColor(this.pingOk ? '#0F0EA96E' : '#14D94838')
          .borderRadius(8)
      }

      Text('说明：鸿蒙不开放 ICMP，此处以 TCP 建连耗时近似时延；能连通说明 DNS、路由、端口与防火墙均正常。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  private async doPing(): Promise<void> {
    if (this.pinging) {
      return;
    }
    const host: string = this.host.trim();
    const port: number = parseInt(this.portText);
    if (host === '') {
      promptAction.showToast({ message: '请输入主机名或 IP', duration: 2000 });
      return;
    }
    if (isNaN(port) || port <= 0 || port > 65535) {
      promptAction.showToast({ message: '端口需在 1 ~ 65535 之间', duration: 2000 });
      return;
    }
    this.pinging = true;
    this.pingLines = [];
    this.pingSummary = '';
    this.pingOk = false;

    let min: number = 0;
    let max: number = 0;
    let sum: number = 0;
    let success: number = 0;

    for (let i = 1; i <= PING_COUNT; i++) {
      const r: TcpProbeResult = await NetTools.tcpProbe(host, port, 5000);
      if (r.ok) {
        success++;
        sum += r.ms;
        if (min === 0 || r.ms < min) {
          min = r.ms;
        }
        if (r.ms > max) {
          max = r.ms;
        }
        this.pingLines = this.pingLines.concat([`第 ${i} 次：${r.ms} ms`]);
      } else {
        this.pingLines = this.pingLines.concat([`第 ${i} 次：失败（${r.err}）`]);
      }
      if (i < PING_COUNT) {
        await delay(PING_GAP_MS);
      }
    }

    if (success > 0) {
      const loss: number = Math.round((PING_COUNT - success) * 100 / PING_COUNT);
      this.pingSummary =
        `${host}:${port}  最小 ${min}ms / 平均 ${Math.round(sum / success)}ms / 最大 ${max}ms / 丢包 ${loss}%`;
      this.pingOk = success === PING_COUNT;
    } else {
      this.pingSummary = `${host}:${port} 全部失败，目标不可达或端口未开放`;
      this.pingOk = false;
    }
    this.pinging = false;
  }

  // ---- DNS 解析 ----

  @Builder
  DnsCard() {
    Column({ space: 12 }) {
      Text('DNS 解析')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      Row({ space: 8 }) {
        TextInput({ text: this.dnsHost, placeholder: '域名，如 example.com' })
          .type(InputType.Normal)
          .layoutWeight(1)
          .height(38)
          .fontSize(14)
          .onChange((v: string) => {
            this.dnsHost = v;
          })
        Button(this.dnsBusy ? '解析中…' : '解析')
          .fontSize(14)
          .fontColor('#FFFFFF')
          .backgroundColor(this.dnsBusy ? '#7A0A59F7' : C_PRIMARY)
          .height(38)
          .borderRadius(19)
          .width(84)
          .enabled(!this.dnsBusy)
          .onClick(() => {
            this.doResolve();
          })
      }
      .width('100%')

      if (this.dnsLines.length > 0) {
        Column({ space: 4 }) {
          ForEach(this.dnsLines, (line: string, i: number) => {
            Text(line)
              .fontSize(12)
              .fontColor(C_TEXT)
              .width('100%')
          }, (line: string, i: number) => `dns_${i}_${line}`)
        }
        .width('100%')
        .padding(10)
        .backgroundColor('#0A000000')
        .borderRadius(8)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  private async doResolve(): Promise<void> {
    if (this.dnsBusy) {
      return;
    }
    const host: string = this.dnsHost.trim();
    if (host === '') {
      promptAction.showToast({ message: '请输入要解析的域名', duration: 2000 });
      return;
    }
    this.dnsBusy = true;
    this.dnsLines = [];
    const r: DnsResult = await NetTools.resolve(host);
    if (r.ok) {
      this.dnsLines = [`解析耗时 ${r.ms} ms，共 ${r.addresses.length} 条记录`].concat(r.addresses);
    } else {
      this.dnsLines = [`解析失败：${r.err}`];
    }
    this.dnsBusy = false;
  }

  // ---- HTTP 探测 ----

  @Builder
  HttpCard() {
    Column({ space: 12 }) {
      Text('HTTP 探测')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      TextInput({ text: this.httpUrl, placeholder: 'https://example.com/file' })
        .type(InputType.URL)
        .width('100%')
        .height(38)
        .fontSize(13)
        .onChange((v: string) => {
          this.httpUrl = v;
        })

      Button(this.httpBusy ? '请求中…' : '发起请求')
        .fontSize(14)
        .fontColor('#FFFFFF')
        .backgroundColor(this.httpBusy ? '#7A0A59F7' : C_PRIMARY)
        .height(40)
        .borderRadius(20)
        .width('100%')
        .enabled(!this.httpBusy)
        .onClick(() => {
          this.doHttp();
        })

      if (this.httpSummary !== '') {
        Text(this.httpSummary)
          .fontSize(12)
          .fontColor(C_TEXT)
          .width('100%')
          .padding(10)
          .backgroundColor('#0A000000')
          .borderRadius(8)
          .lineHeight(18)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  private async doHttp(): Promise<void> {
    if (this.httpBusy) {
      return;
    }
    const url: string = this.httpUrl.trim();
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      promptAction.showToast({ message: '请输入有效的 http/https 地址', duration: 2000 });
      return;
    }
    this.httpBusy = true;
    this.httpSummary = '';
    const r: HttpProbeResult = await NetTools.httpProbe(url, 10000);
    const kb: number = r.bytes / 1024;
    if (r.ok) {
      this.httpSummary = `状态码 ${r.code}，耗时 ${r.ms} ms，收到 ${kb.toFixed(1)} KB`;
    } else {
      this.httpSummary = `请求失败：${r.err}（耗时 ${r.ms} ms）`;
    }
    this.httpBusy = false;
  }

  // ---- 提示 ----

  @Builder
  TipCard() {
    Column({ space: 8 }) {
      Text('工具说明')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 以上工具仅做一次性的连通性与延迟诊断，不会产生大量流量。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 「连通性测试」是 TCP 建连耗时，与系统 ping 的 ICMP 往返时延口径不同，数值通常略高。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
      Text('· 端口探测仅用于自有或已授权目标的排障，请勿对第三方做端口扫描。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(16)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }
}
