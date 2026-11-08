/**
 * 局域网扫描 - 页面视图
 *
 * 用途：看看当前这个网里除了自己还有谁——路由器、电视盒子、摄像头、
 * 打印机、别人的手机电脑，都能从「有没有开放端口」探出来。
 *
 * 只扫本机所在的 /24，边扫边出结果，随时可停。
 */

import { promptAction, router } from '@kit.ArkUI';
import { LanScan, LanNet, LanHost, portName } from '../service/LanScan';
import {
  C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_OK, C_WARN, C_DANGER, C_DIVIDER
} from '../model/Theme';

@Component
export struct LanView {
  @State net: LanNet | null = null;
  @State scanning: boolean = false;
  @State done: number = 0;
  @State total: number = 254;
  @State hosts: LanHost[] = [];
  @State errText: string = '';
  /** 是否已经扫过一轮（用于区分「还没扫」和「扫完没东西」） */
  @State scanned: boolean = false;

  aboutToAppear(): void {
    this.loadNet();
  }

  aboutToDisappear(): void {
    LanScan.cancel();
  }

  private loadNet(): void {
    this.net = null;
    this.errText = '';
    LanScan.describe().then((n: LanNet | null) => {
      if (n === null) {
        this.errText = '没读到本机的 IPv4 地址——可能用的是移动数据，或网络还没连上。内网扫描需要先连上 Wi-Fi / 有线。';
        return;
      }
      this.net = n;
    });
  }

  private start(): void {
    const n: LanNet | null = this.net;
    if (n === null) {
      promptAction.showToast({ message: '先连上局域网再扫', duration: 1800 });
      return;
    }
    this.scanning = true;
    this.scanned = true;
    this.hosts = [];
    this.done = 0;
    this.total = 254;
    LanScan.scan(n, (h: LanHost) => {
      const arr: LanHost[] = this.hosts.slice();
      arr.push(h);
      this.hosts = arr;
    }, (d: number, t: number) => {
      this.done = d;
      this.total = t;
    }).then((list: LanHost[]) => {
      this.hosts = list;
      this.scanning = false;
      promptAction.showToast({
        message: list.length > 0 ? `扫完了，${list.length} 台设备在线` : '扫完了，没发现别的设备',
        duration: 2000
      });
    });
  }

  private stop(): void {
    LanScan.cancel();
    this.scanning = false;
    promptAction.showToast({ message: '已停止扫描', duration: 1500 });
  }

  private pct(): number {
    return this.total > 0 ? Math.min(100, Math.round(this.done * 100 / this.total)) : 0;
  }

  private hostCount(): string {
    return `${this.hosts.length}`;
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
          Text('局域网扫描')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text(this.net !== null ? `${this.net.label} · 本机 ${this.net.ip}` : '正在识别当前网段…')
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('↻')
          .fontSize(20)
          .fontColor(C_PRIMARY)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(18)
          .onClick(() => {
            if (this.scanning) {
              promptAction.showToast({ message: '先停掉当前扫描', duration: 1500 });
              return;
            }
            this.loadNet();
            promptAction.showToast({ message: '重新识别网段', duration: 1200 });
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
              .backgroundColor('#1AE6820C')
              .width('100%')
              .padding(12)
              .borderRadius(12)
          }

          this.NetCard()

          if (this.scanned) {
            this.ResultCard()
          }

          this.TipsCard()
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

  // ---- 网段与扫描控制 ----

  @Builder
  NetCard() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('本机')
            .fontSize(11)
            .fontColor(C_TEXT2)
          Text(this.net !== null ? this.net.ip : '—')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text('网关')
            .fontSize(11)
            .fontColor(C_TEXT2)
          Text(this.net !== null && this.net.gateway !== '' ? this.net.gateway : '—')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text('在线')
            .fontSize(11)
            .fontColor(C_TEXT2)
          Text(this.hostCount())
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.hosts.length > 0 ? C_OK : C_TEXT)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Row() {
        Text(this.net !== null ? `扫描范围 ${this.net.base}1 ~ ${this.net.base}254` : '扫描范围 —')
          .fontSize(12)
          .fontColor(C_TEXT2)
        Blank()
        Text('并发 32 · 一轮约 10 秒')
          .fontSize(12)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      if (this.scanning) {
        Progress({ value: this.done, total: this.total, type: ProgressType.Linear })
          .width('100%')
          .height(6)
          .color(C_PRIMARY)
          .backgroundColor('#1F182431')
          .borderRadius(3)
        Row() {
          Text(`已扫 ${this.done} / ${this.total}`)
            .fontSize(12)
            .fontColor(C_TEXT2)
          Blank()
          Text(`${this.pct()}%`)
            .fontSize(12)
            .fontColor(C_PRIMARY)
        }
        .width('100%')
      }

      Button(this.scanning ? '停止扫描' : '开始扫描')
        .fontSize(15)
        .width('100%')
        .height(42)
        .backgroundColor(this.scanning ? '#1AD94838' : C_PRIMARY)
        .fontColor(this.scanning ? C_DANGER : '#FFFFFF')
        .onClick(() => {
          if (this.scanning) {
            this.stop();
          } else {
            this.start();
          }
        })
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 扫描结果 ----

  @Builder
  ResultCard() {
    Column() {
      Row() {
        Text('在线设备')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text(this.scanning ? '扫描中…' : `共 ${this.hosts.length} 台`)
          .fontSize(12)
          .fontColor(C_TEXT2)
      }
      .width('100%')
      .margin({ bottom: 4 })

      if (this.hosts.length === 0) {
        Text(this.scanning ? '还没发现设备，继续扫…' : '这台网络里没扫到别的设备。可能是网络做了隔离（访客 Wi-Fi 常见），或设备都在休眠。')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .padding({ top: 8, bottom: 4 })
      }

      ForEach(this.hosts, (h: LanHost, idx: number) => {
        Column() {
          Row({ space: 10 }) {
            Text(h.ip)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
              .width(112)

            Column({ space: 3 }) {
              Text(h.kind)
                .fontSize(13)
                .fontColor(C_TEXT)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Row({ space: 4 }) {
                ForEach(h.ports, (p: number) => {
                  Text(portName(p))
                    .fontSize(10)
                    .fontColor(C_PRIMARY)
                    .backgroundColor(C_PRIMARY_BG)
                    .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .borderRadius(6)
                }, (p: number) => `${h.ip}-${p}`)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text(`${h.ms} ms`)
              .fontSize(11)
              .fontColor(h.ms < 20 ? C_OK : C_TEXT2)
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (idx < this.hosts.length - 1) {
            Divider().color(C_DIVIDER).strokeWidth(0.5)
          }
        }
        .width('100%')
      }, (h: LanHost) => h.ip)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 说明 ----

  @Builder
  TipsCard() {
    Column({ space: 6 }) {
      Text('怎么理解这些结果')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
      Text('· 判活方式是 TCP 握手，不是系统 ping：设备在线但没有任何开放端口时也扫不到。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
      Text('· 耗时是建连往返时间，一般 1~5 ms 是同一交换机/路由器下，几十毫秒说明走了无线或中继。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
      Text('· 设备类型是按开放端口猜的（554 摄像头、9100 打印、445 Windows），仅供辨认参考。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
      Text('· 只扫本机所在的一个 /24，不跨网段、不做口令尝试；请在自己或已获授权的网络里使用。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }
}
