/**
 * 局域网资产发现 - 主视图
 *
 * 从「扫一下有谁在线」升级为：档位化扫描 + 多端口指纹 + 抖动采样 +
 * 与上次对比新增/消失 + 设备别名 + 报告导出。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  LanScan, LanNet, LanHost, LanScanOptions, scanOptions, portName
} from '../service/LanScan';
import { LanStore } from '../service/LanStore';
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
  @State previousIps: string[] = [];
  @State goneIps: string[] = [];
  @State lastAt: number = 0;
  @State scanned: boolean = false;
  @State errText: string = '';
  @State profile: string = '标准';
  @State concurrency: number = 32;
  @State baseText: string = '';
  @State expandedIp: string = '';
  @State aliasText: string = '';
  @State reportText: string = '';
  @State showReport: boolean = false;

  aboutToAppear(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    LanStore.init(ctx);
    LanStore.lastIps().then((ips: string[]) => {
      this.previousIps = ips;
    });
    LanStore.lastTime().then((t: number) => {
      this.lastAt = t;
    });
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
        this.errText = '没读到本机 IPv4 地址——可能用的是移动数据，或网络还没连上。局域网扫描需要先连上 Wi-Fi / 有线。';
        return;
      }
      this.net = n;
      this.baseText = n.base;
    });
  }

  private effectiveNet(): LanNet | null {
    const n: LanNet | null = this.net;
    if (n === null) {
      return null;
    }
    const raw: string = this.baseText.trim();
    if (raw === '' || raw === n.base) {
      return n;
    }
    if (!/^\d{1,3}(\.\d{1,3}){2}\.$/.test(raw)) {
      return null;
    }
    const copy: LanNet = new LanNet();
    copy.ip = n.ip;
    copy.prefix = n.prefix;
    copy.base = raw;
    copy.gateway = n.gateway;
    copy.label = `${raw}0/24`;
    return copy;
  }

  private async start(): Promise<void> {
    const n: LanNet | null = this.effectiveNet();
    if (this.baseText.trim() !== '' && this.net !== null && this.baseText.trim() !== this.net.base && n === null) {
      promptAction.showToast({ message: '网段前缀格式不对，示例：192.168.1.', duration: 2200 });
      return;
    }
    if (n === null) {
      promptAction.showToast({ message: '先连上局域网再扫', duration: 1800 });
      return;
    }
    const opts: LanScanOptions = scanOptions(this.profile, this.concurrency);
    this.scanning = true;
    this.scanned = true;
    this.hosts = [];
    this.goneIps = [];
    this.expandedIp = '';
    this.reportText = '';
    this.showReport = false;
    this.done = 0;
    this.total = 254;

    // 把上次的别名带进本轮结果
    const aliases: Record<string, string> = await LanStore.aliases();

    LanScan.scan(n, opts, this.previousIps, (h: LanHost) => {
      h.alias = aliases[h.ip] !== undefined ? aliases[h.ip] : '';
      const arr: LanHost[] = this.hosts.slice();
      arr.push(h);
      this.hosts = arr;
    }, (d: number, t: number) => {
      this.done = d;
      this.total = t;
    }).then((list: LanHost[]) => {
      for (let i = 0; i < list.length; i++) {
        if (list[i].alias === '' && aliases[list[i].ip] !== undefined) {
          list[i].alias = aliases[list[i].ip];
        }
      }
      this.hosts = list;
      this.scanning = false;
      const current: string[] = [];
      for (let i = 0; i < list.length; i++) {
        current.push(list[i].ip);
      }
      const gone: string[] = [];
      for (let i = 0; i < this.previousIps.length; i++) {
        if (current.indexOf(this.previousIps[i]) < 0) {
          gone.push(this.previousIps[i]);
        }
      }
      this.goneIps = gone;
      this.previousIps = current;
      LanStore.saveIps(current).then(() => {
        LanStore.lastTime().then((t: number) => {
          this.lastAt = t;
        });
      });
      let news: number = 0;
      for (let i = 0; i < list.length; i++) {
        if (list[i].isNew) {
          news++;
        }
      }
      promptAction.showToast({
        message: `扫完了：${list.length} 台在线，${news} 台新增，${gone.length} 台消失`,
        duration: 2500
      });
    }).catch((err: BusinessError) => {
      this.scanning = false;
      promptAction.showToast({ message: `扫描失败：${err.message}`, duration: 2000 });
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

  private jitter(h: LanHost): number {
    if (h.rtts.length < 2) {
      return 0;
    }
    let sum: number = 0;
    for (let i = 1; i < h.rtts.length; i++) {
      sum += Math.abs(h.rtts[i] - h.rtts[i - 1]);
    }
    return Math.round(sum / (h.rtts.length - 1));
  }

  private avgRtt(): number {
    if (this.hosts.length === 0) {
      return 0;
    }
    let sum: number = 0;
    for (let i = 0; i < this.hosts.length; i++) {
      sum += this.hosts[i].ms;
    }
    return Math.round(sum / this.hosts.length);
  }

  private newCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.hosts.length; i++) {
      if (this.hosts[i].isNew) {
        n++;
      }
    }
    return n;
  }

  private saveAlias(ip: string): void {
    const name: string = this.aliasText.trim();
    LanStore.setAlias(ip, name).then(() => {
      const arr: LanHost[] = this.hosts.slice();
      for (let i = 0; i < arr.length; i++) {
        if (arr[i].ip === ip) {
          arr[i].alias = name;
        }
      }
      this.hosts = arr;
      promptAction.showToast({ message: name === '' ? '已清除备注' : '备注已保存', duration: 1500 });
    });
  }

  private buildReport(): void {
    if (this.hosts.length === 0) {
      promptAction.showToast({ message: '还没有扫描结果可导出', duration: 1800 });
      return;
    }
    const lines: string[] = [];
    lines.push(`局域网资产报告 · ${new Date().toLocaleString()}`);
    lines.push(`网段 ${this.net !== null ? this.net.base : ''}0/24 · 档位 ${this.profile} · 在线 ${this.hosts.length} 台`);
    lines.push('');
    for (let i = 0; i < this.hosts.length; i++) {
      const h: LanHost = this.hosts[i];
      lines.push(`${h.alias !== '' ? h.alias + ' · ' : ''}${h.ip}  ${h.kind}`);
      lines.push(`  延迟 ${h.ms}ms · 抖动 ${this.jitter(h)}ms · 端口 ${h.ports.map((p: number) => portName(p)).join(', ')}`);
      if (h.server !== '' || h.title !== '') {
        lines.push(`  指纹 ${h.server} | ${h.title}`);
      }
    }
    this.reportText = lines.join('\n');
    this.showReport = true;
    promptAction.showToast({ message: '报告已生成，可长按文本复制', duration: 2000 });
  }

  build() {
    Column() {
      // 标题栏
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
          Text('局域网资产发现')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text('端口指纹 · 变化对比 · 设备备注')
            .fontSize(11)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('⇩')
          .fontSize(20)
          .fontColor(C_PRIMARY)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(18)
          .onClick(() => {
            this.buildReport();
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

          this.ConfigCard()
          if (this.scanned) {
            this.StatsCard()
            if (this.hosts.length > 0) {
              this.MapCard()
            }
            this.ResultCard()
          }
          if (this.goneIps.length > 0) {
            this.GoneCard()
          }
          if (this.showReport) {
            this.ReportCard()
          }
          this.TipsCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 20 })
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

  // ---- 扫描配置 ----
  @Builder
  ConfigCard() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('当前网段')
            .fontSize(11)
            .fontColor(C_TEXT2)
          Text(this.net !== null ? `${this.net.label} · 本机 ${this.net.ip}` : '正在识别…')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text(this.net !== null && this.net.gateway !== '' ? `网关 ${this.net.gateway}` : '')
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      Text('扫描档位')
        .fontSize(12)
        .fontColor(C_TEXT2)
      Row({ space: 8 }) {
        ForEach(['快速', '标准', '深度'], (p: string) => {
          Text(p)
            .fontSize(13)
            .fontColor(p === this.profile ? '#FFFFFF' : C_TEXT2)
            .fontWeight(p === this.profile ? FontWeight.Medium : FontWeight.Normal)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .backgroundColor(p === this.profile ? C_PRIMARY : '#F1F3F5')
            .borderRadius(16)
            .onClick(() => {
              if (!this.scanning) {
                this.profile = p;
              }
            })
        }, (p: string) => p)
      }
      .width('100%')

      Text('扫描强度（并发）')
        .fontSize(12)
        .fontColor(C_TEXT2)
      Row({ space: 8 }) {
        ForEach([16, 32, 64], (c: number) => {
          Text(`${c}`)
            .fontSize(13)
            .fontColor(c === this.concurrency ? '#FFFFFF' : C_TEXT2)
            .padding({ left: 16, right: 16, top: 6, bottom: 6 })
            .backgroundColor(c === this.concurrency ? C_PRIMARY : '#F1F3F5')
            .borderRadius(16)
            .onClick(() => {
              if (!this.scanning) {
                this.concurrency = c;
              }
            })
        }, (c: number) => `${c}`)
      }
      .width('100%')

      TextInput({ text: this.baseText, placeholder: '可手填网段，如 192.168.1.' })
        .width('100%')
        .height(38)
        .fontSize(13)
        .enabled(!this.scanning)
        .onChange((v: string) => {
          this.baseText = v;
        })

      if (this.scanning) {
        Progress({ value: this.done, total: this.total, type: ProgressType.Linear })
          .width('100%')
          .height(6)
          .color(C_PRIMARY)
          .backgroundColor('#1F182431')
          .borderRadius(3)
        Row() {
          Text(`已扫 ${this.done} / ${this.total} · ${this.hosts.length} 台在线`)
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
        .fontColor(this.scanning ? C_DANGER : '#FFFFFF')
        .backgroundColor(this.scanning ? '#1AD94838' : C_PRIMARY)
        .width('100%')
        .height(42)
        .borderRadius(21)
        .onClick(() => {
          if (this.scanning) {
            this.stop();
          } else {
            this.start();
          }
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 统计卡 ----
  @Builder
  StatsCard() {
    Row({ space: 8 }) {
      this.StatCell('在线', `${this.hosts.length}`, C_OK)
      this.StatCell('新增', `${this.newCount()}`, C_PRIMARY)
      this.StatCell('消失', `${this.goneIps.length}`, C_DANGER)
      this.StatCell('均值', `${this.avgRtt()}ms`, C_WARN)
    }
    .width('100%')
  }

  @Builder
  StatCell(label: string, value: string, color: string) {
    Column({ space: 3 }) {
      Text(value)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(color)
      Text(label)
        .fontSize(10)
        .fontColor(C_TEXT2)
    }
    .width('25%')
    .padding({ top: 10, bottom: 10 })
    .backgroundColor(C_CARD)
    .borderRadius(12)
  }

  // ---- 设备地图 ----
  @Builder
  MapCard() {
    Column({ space: 10 }) {
      Row() {
        Text('设备分布')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text('颜色 = 响应快慢')
          .fontSize(10)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.hosts, (h: LanHost) => {
          Column({ space: 2 }) {
            Stack({ alignContent: Alignment.Center }) {
              Column()
                .width(38)
                .height(38)
                .borderRadius(19)
                .backgroundColor(h.ms < 10 ? '#120EA96E' : (h.ms < 50 ? '#120A59F7' : '#121E6820C'))
              Text(h.ip.substring(h.ip.lastIndexOf('.') + 1))
                .fontSize(11)
                .fontColor(h.ms < 10 ? C_OK : (h.ms < 50 ? C_PRIMARY : C_WARN))
                .fontWeight(FontWeight.Bold)
              if (h.isNew) {
                Text('•')
                  .fontSize(14)
                  .fontColor(C_DANGER)
                  .offset({ x: 16, y: -14 })
              }
            }
            .width(38)
            .height(38)
          }
          .width(52)
          .margin({ bottom: 6 })
        }, (h: LanHost) => `dot_${h.ip}`)
      }
      .width('100%')
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 设备列表 ----
  @Builder
  ResultCard() {
    Column({ space: 0 }) {
      Row() {
        Text('设备清单')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text(this.scanning ? '扫描中…' : `共 ${this.hosts.length} 台 · 上次 ${this.timeText(this.lastAt)}`)
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')
      .padding({ bottom: 6 })

      if (this.hosts.length === 0) {
        Text(this.scanning ? '还没发现设备，继续扫…' : '没扫到其他设备。可能是网络隔离（访客 Wi-Fi 常见），或设备都在休眠。')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .padding({ top: 8, bottom: 8 })
      }

      ForEach(this.hosts, (h: LanHost, idx: number) => {
        Column() {
          Row({ space: 8 }) {
            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(h.alias !== '' ? h.alias : h.ip)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C_TEXT)
                if (h.isNew) {
                  Text('新')
                    .fontSize(9)
                    .fontColor(C_DANGER)
                    .backgroundColor('#14D94838')
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .borderRadius(4)
                }
              }
              Text(h.alias !== '' ? h.ip : h.kind)
                .fontSize(11)
                .fontColor(C_TEXT2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text(`${h.ms} ms`)
              .fontSize(12)
              .fontColor(h.ms < 20 ? C_OK : C_WARN)
          }
          .width('100%')
          .padding({ top: 10, bottom: 8 })
          .onClick(() => {
            this.expandedIp = this.expandedIp === h.ip ? '' : h.ip;
            this.aliasText = h.alias;
          })

          Row({ space: 4 }) {
            ForEach(h.ports, (p: number) => {
              Text(portName(p))
                .fontSize(10)
                .fontColor(C_PRIMARY)
                .backgroundColor(C_PRIMARY_BG)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
            }, (p: number) => `${h.ip}_port_${p}`)
          }
          .width('100%')
          .padding({ bottom: 10 })

          if (this.expandedIp === h.ip) {
            Column({ space: 8 }) {
              Text(`抖动 ${this.jitter(h)} ms · RTT 采样 ${h.rtts.join(' / ')} ms`)
                .fontSize(11)
                .fontColor(C_TEXT2)
                .width('100%')
              if (h.server !== '' || h.title !== '') {
                Text(`Web 指纹：${h.server !== '' ? h.server : '—'} | ${h.title !== '' ? h.title : '无标题'}`)
                  .fontSize(11)
                  .fontColor(C_TEXT2)
                  .width('100%')
                  .lineHeight(16)
              }
              if (h.brand !== '') {
                Text(`识别品牌：${h.brand}`)
                  .fontSize(11)
                  .fontColor(C_OK)
                  .width('100%')
              }
              Row({ space: 8 }) {
                TextInput({ text: this.aliasText, placeholder: '给这台设备起个名字' })
                  .height(34)
                  .fontSize(12)
                  .layoutWeight(1)
                  .onChange((v: string) => {
                    this.aliasText = v;
                  })
                Button('保存')
                  .fontSize(12)
                  .height(34)
                  .backgroundColor(C_PRIMARY)
                  .onClick(() => {
                    this.saveAlias(h.ip);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ bottom: 10 })
          }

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

  @Builder
  GoneCard() {
    Column({ space: 6 }) {
      Text(`相比上次消失 ${this.goneIps.length} 台`)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_DANGER)
      Text(this.goneIps.join('  ·  '))
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')
        .lineHeight(17)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  @Builder
  ReportCard() {
    Column({ space: 8 }) {
      Row() {
        Text('扫描报告')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text('关闭')
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .onClick(() => {
            this.showReport = false;
          })
      }
      .width('100%')
      TextArea({ text: this.reportText })
        .width('100%')
        .height(180)
        .fontSize(11)
        .fontColor(C_TEXT)
        .backgroundColor('#F6F8FA')
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  private timeText(ts: number): string {
    if (ts === 0) {
      return '从未扫描';
    }
    const d: Date = new Date(ts);
    return `${d.getMonth() + 1}/${d.getDate()} ${d.getHours().toString().padStart(2, '0')}:${d.getMinutes().toString().padStart(2, '0')}`;
  }

  @Builder
  TipsCard() {
    Column({ space: 6 }) {
      Text('口径与边界')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 判活靠 TCP 握手而非 ICMP：设备在线但没开放探测端口时可能扫不到。深度档位覆盖更多服务，但耗时更长。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 指纹只读取 Web 首页的 Server 响应头与标题，不登录、不试口令；端口组合与品牌仅用于辨认参考。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 只扫一个 /24，不跨网段、不做端口轰炸；请在自己或已获授权的网络里使用。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }
}
