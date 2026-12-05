/**
 * 四个高级网络工具的视图集合
 *  DnsView     —— DNS over HTTPS 多服务器 / 多记录类型查询
 *  HeaderView  —— HTTP 响应头与安全性检查
 *  IpView      —— 公网 IP 档案与本机隐私提示
 *  Ipv6View    —— IPv6 端到端连通性检测
 */

import { promptAction, router } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  DohQuery, DohResult, DnsAnswer, HeaderChecker, HeaderReport, HeaderItem, SecurityHeader,
  IpProfiler, IpProfile, Ipv6Checker, Ipv6Report
} from '../service/AdvancedNet';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_OK, C_WARN, C_DANGER, C_DIVIDER }
  from '../model/Theme';

@Styles
function advCardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

/** 通用标题栏 */
@Component
struct ToolHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';

  build() {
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
        Text(this.title)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Text(this.subtitle)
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
  }
}

// ==================== DNS 查询 ====================

@Component
export struct DnsView {
  @State name: string = 'example.com';
  @State type: string = 'A';
  @State results: DohResult[] = [];
  @State busy: boolean = false;

  private async run(): Promise<void> {
    if (this.busy) {
      return;
    }
    const n: string = this.name.trim();
    if (n === '') {
      promptAction.showToast({ message: '请输入域名', duration: 1800 });
      return;
    }
    this.busy = true;
    this.results = [];
    try {
      const list: DohResult[] = await DohQuery.compare(n, this.type);
      this.results = list;
    } catch (err) {
      const e = err as BusinessError;
      promptAction.showToast({ message: `查询失败：${e.message}`, duration: 2000 });
    }
    this.busy = false;
  }

  build() {
    Column() {
      ToolHeader({ title: 'DNS 查询', subtitle: '三家公共 DoH 交叉验证 · 多记录类型' })
      Scroll() {
        Column({ space: 12 }) {
          this.InputCard()
          if (this.results.length > 0) {
            ForEach(this.results, (r: DohResult) => {
              this.ResultCard(r)
            }, (r: DohResult) => r.server)
          }
          this.TipCard()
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

  @Builder
  InputCard() {
    Column({ space: 10 }) {
      TextInput({ text: this.name, placeholder: '域名，如 example.com' })
        .width('100%')
        .height(40)
        .fontSize(14)
        .onChange((v: string) => {
          this.name = v;
        })

      Row({ space: 8 }) {
        ForEach(['A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS'], (t: string) => {
          Text(t)
            .fontSize(12)
            .fontColor(t === this.type ? '#FFFFFF' : C_TEXT2)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .backgroundColor(t === this.type ? C_PRIMARY : '#F1F3F5')
            .borderRadius(12)
            .onClick(() => {
              if (!this.busy) {
                this.type = t;
              }
            })
        }, (t: string) => t)
      }
      .width('100%')

      Button(this.busy ? '查询中…' : '并发查询三家 DNS')
        .width('100%')
        .height(42)
        .fontSize(15)
        .fontColor('#FFFFFF')
        .backgroundColor(this.busy ? '#7A0A59F7' : C_PRIMARY)
        .borderRadius(21)
        .enabled(!this.busy)
        .onClick(() => {
          this.run();
        })
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  ResultCard(r: DohResult) {
    Column({ space: 8 }) {
      Row() {
        Text(r.server)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text(r.ok ? `${r.ms} ms · 成功` : '失败')
          .fontSize(11)
          .fontColor(r.ok ? C_OK : C_DANGER)
      }
      .width('100%')

      if (r.ok) {
        ForEach(r.answers, (a: DnsAnswer, i: number) => {
          Row({ space: 8 }) {
            Text(`${a.type}`)
              .fontSize(10)
              .fontColor(C_PRIMARY)
              .backgroundColor(C_PRIMARY_BG)
              .padding({ left: 5, right: 5, top: 2, bottom: 2 })
              .borderRadius(5)
            Text(a.data)
              .fontSize(12)
              .fontColor(C_TEXT)
              .layoutWeight(1)
            Text(a.ttl > 0 ? `TTL ${a.ttl}` : 'TTL —')
              .fontSize(10)
              .fontColor(C_TEXT2)
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })
        }, (a: DnsAnswer, i: number) => `${r.server}_${i}_${a.data}`)
      } else {
        Text(r.err)
          .fontSize(12)
          .fontColor(C_DANGER)
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  TipCard() {
    Column({ space: 6 }) {
      Text('怎么看结果')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 三家 DoH 都走 HTTPS，避免本机 DNS 被劫持；结果不一致时，优先看多数派。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· CDN 会按查询方位置返回不同 IP，这不算异常；TTL 是记录在缓存中的存活秒数。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 若某家始终失败，可能是该服务在当前网络被阻断，可换网络复测。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }
}

// ==================== HTTP 标头检查 ====================

@Component
export struct HeaderView {
  @State url: string = 'https://mirrors.cernet.edu.cn/';
  @State report: HeaderReport | null = null;
  @State busy: boolean = false;
  @State showAll: boolean = false;

  private async run(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.url.trim() === '') {
      promptAction.showToast({ message: '请输入网址', duration: 1800 });
      return;
    }
    this.busy = true;
    this.showAll = false;
    try {
      this.report = await HeaderChecker.check(this.url.trim());
    } catch (err) {
      const e = err as BusinessError;
      promptAction.showToast({ message: `检查失败：${e.message}`, duration: 2000 });
    }
    this.busy = false;
  }

  build() {
    Column() {
      ToolHeader({ title: 'HTTP 标头检查', subtitle: '响应头明细 · 安全头评分' })
      Scroll() {
        Column({ space: 12 }) {
          this.InputCard()
          if (this.report !== null) {
            this.ScoreCard(this.report as HeaderReport)
            this.SecurityCard(this.report as HeaderReport)
            this.AllHeadersCard(this.report as HeaderReport)
          }
          this.TipCard()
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

  @Builder
  InputCard() {
    Column({ space: 10 }) {
      TextInput({ text: this.url, placeholder: 'https://example.com' })
        .type(InputType.URL)
        .width('100%')
        .height(40)
        .fontSize(13)
        .onChange((v: string) => {
          this.url = v;
        })
      Button(this.busy ? '检查中…' : '检查响应头')
        .width('100%')
        .height(42)
        .fontSize(15)
        .fontColor('#FFFFFF')
        .backgroundColor(this.busy ? '#7A0A59F7' : C_PRIMARY)
        .borderRadius(21)
        .enabled(!this.busy)
        .onClick(() => {
          this.run();
        })
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  ScoreCard(r: HeaderReport) {
    Row() {
      Column() {
        Text(`${r.score}`)
          .fontSize(32)
          .fontWeight(FontWeight.Bold)
          .fontColor(r.score >= 80 ? C_OK : (r.score >= 60 ? C_WARN : C_DANGER))
        Text('安全分')
          .fontSize(10)
          .fontColor(C_TEXT2)
      }
      .width(72)
      .alignItems(HorizontalAlign.Center)

      Column({ space: 6 }) {
        Text(r.ok ? (r.score >= 80 ? '安全头配置良好' : '安全头有欠缺') : '站点不可达')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Text(`HTTP ${r.code} · ${r.ms} ms · ${r.headers.length} 个响应头 · 正文 ${r.bytes} 字节`)
          .fontSize(11)
          .fontColor(C_TEXT2)
        Text(r.url)
          .fontSize(10)
          .fontColor(C_TEXT2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .advCardStyle()
  }

  @Builder
  SecurityCard(r: HeaderReport) {
    Column({ space: 0 }) {
      Text('安全响应头（每项 10 分）')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
        .padding({ bottom: 6 })

      ForEach(r.security, (s: SecurityHeader, i: number) => {
        Row({ space: 8 }) {
          Text(s.present ? '✓' : '×')
            .fontSize(14)
            .fontColor(s.present ? C_OK : C_DANGER)
            .width(18)
            .textAlign(TextAlign.Center)
          Column({ space: 2 }) {
            Text(s.name)
              .fontSize(13)
              .fontColor(C_TEXT)
            Text(s.why)
              .fontSize(10)
              .fontColor(C_TEXT2)
            if (s.present && s.detail !== '') {
              Text(s.detail)
                .fontSize(10)
                .fontColor(C_PRIMARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 8, bottom: 8 })
        .alignItems(VerticalAlign.Top)
        if (i < r.security.length - 1) {
          Divider().color(C_DIVIDER).strokeWidth(0.5)
        }
      }, (s: SecurityHeader, i: number) => `sec_${i}_${s.name}`)
    }
    .advCardStyle()
  }

  @Builder
  AllHeadersCard(r: HeaderReport) {
    Column({ space: 8 }) {
      Row() {
        Text('全部响应头')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
        Blank()
        Text(this.showAll ? '收起' : `展开 ${r.headers.length} 项`)
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .onClick(() => {
            this.showAll = !this.showAll;
          })
      }
      .width('100%')

      if (this.showAll) {
        ForEach(r.headers, (h: HeaderItem, i: number) => {
          Row({ space: 8 }) {
            Text(h.name)
              .fontSize(11)
              .fontColor(C_PRIMARY)
              .width(120)
            Text(h.value)
              .fontSize(11)
              .fontColor(C_TEXT2)
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })
          .alignItems(VerticalAlign.Top)
        }, (h: HeaderItem, i: number) => `hdr_${i}_${h.name}`)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  TipCard() {
    Column({ space: 6 }) {
      Text('说明')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 评分只看常见安全响应头是否出现，不代表站点整体安全；缺失也不等于一定有漏洞。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 静态资源、CDN 边缘节点与源站的头可能不同；这里读的是你当前实际访问到的节点。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }
}

// ==================== IP 档案 ====================

@Component
export struct IpView {
  @State profile: IpProfile | null = null;
  @State busy: boolean = false;

  aboutToAppear(): void {
    this.run();
  }

  private async run(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      this.profile = await IpProfiler.collect();
    } catch (err) {
      const e = err as BusinessError;
      promptAction.showToast({ message: `查询失败：${e.message}`, duration: 2000 });
    }
    this.busy = false;
  }

  build() {
    Column() {
      ToolHeader({ title: 'IP 档案', subtitle: '公网出口 · 地理归属 · 本机隐私' })
      Scroll() {
        Column({ space: 12 }) {
          if (this.profile !== null) {
            this.HeroCard(this.profile as IpProfile)
            this.InfoCard(this.profile as IpProfile)
            this.LocalCard(this.profile as IpProfile)
            this.NotesCard(this.profile as IpProfile)
          } else if (this.busy) {
            Text('正在查询公网出口信息…')
              .fontSize(13)
              .fontColor(C_TEXT2)
              .padding(20)
          }
          Button(this.busy ? '查询中…' : '重新查询')
            .width('100%')
            .height(42)
            .fontSize(15)
            .fontColor('#FFFFFF')
            .backgroundColor(this.busy ? '#7A0A59F7' : C_PRIMARY)
            .borderRadius(21)
            .enabled(!this.busy)
            .onClick(() => {
              this.run();
            })
          this.TipCard()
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

  @Builder
  HeroCard(p: IpProfile) {
    Column({ space: 8 }) {
      Text(p.publicIp !== '' ? p.publicIp : '未获取到公网 IP')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_TEXT)
      Text(`${p.country} ${p.region} ${p.city}`.trim() !== '' ? `${p.country} ${p.region} ${p.city}`.trim() : '地理信息不可用')
        .fontSize(13)
        .fontColor(C_TEXT2)
      Row({ space: 8 }) {
        Text(`隐私分 ${p.privacyScore}`)
          .fontSize(11)
          .fontColor(p.privacyScore >= 80 ? C_OK : C_WARN)
          .backgroundColor(p.privacyScore >= 80 ? '#120EA96E' : '#1AE6820C')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
        Text(`数据源 ${p.source !== '' ? p.source : '—'}`)
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  InfoCard(p: IpProfile) {
    Column({ space: 8 }) {
      Text('公网归属')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      this.KV('运营商 / 组织', p.isp !== '' ? p.isp : '—')
      this.KV('ASN', p.asn !== '' ? p.asn : '—')
      this.KV('时区', p.timezone !== '' ? p.timezone : '—')
      this.KV('承载', p.bearer !== '' ? p.bearer : '—')
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  LocalCard(p: IpProfile) {
    Column({ space: 8 }) {
      Text('本机链路')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      this.KV('本地地址', p.localIps.length > 0 ? p.localIps.join(' / ') : '—')
      this.KV('DNS', p.dnses.length > 0 ? p.dnses.slice(0, 4).join(' / ') : '—')
      this.KV('HTTP 代理', p.proxy !== '' ? p.proxy : '未配置')
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  KV(k: string, v: string) {
    Row({ space: 8 }) {
      Text(k)
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width(88)
      Text(v)
        .fontSize(12)
        .fontColor(C_TEXT)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  NotesCard(p: IpProfile) {
    Column({ space: 6 }) {
      Text('隐私提示')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      ForEach(p.notes, (s: string, i: number) => {
        Text(`· ${s}`)
          .fontSize(11)
          .fontColor(C_TEXT2)
          .lineHeight(17)
          .width('100%')
      }, (s: string, i: number) => `note_${i}_${s}`)
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  TipCard() {
    Text('公网信息来自第三方 IP 库，仅用于了解出口归属；本工具不上传你的通讯录、文件或本机标识。')
      .fontSize(11)
      .fontColor(C_TEXT2)
      .lineHeight(17)
      .width('100%')
      .advCardStyle()
  }
}

// ==================== IPv6 检测 ====================

@Component
export struct Ipv6View {
  @State report: Ipv6Report | null = null;
  @State busy: boolean = false;

  aboutToAppear(): void {
    this.run();
  }

  private async run(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      this.report = await Ipv6Checker.check();
    } catch (err) {
      const e = err as BusinessError;
      promptAction.showToast({ message: `检测失败：${e.message}`, duration: 2000 });
    }
    this.busy = false;
  }

  build() {
    Column() {
      ToolHeader({ title: 'IPv6 检测', subtitle: '本地地址 · AAAA 解析 · 公网出口' })
      Scroll() {
        Column({ space: 12 }) {
          if (this.report !== null) {
            this.HeroCard(this.report as Ipv6Report)
            this.ChecksCard(this.report as Ipv6Report)
          } else if (this.busy) {
            Text('正在检测 IPv6 连通性…')
              .fontSize(13)
              .fontColor(C_TEXT2)
              .padding(20)
          }
          Button(this.busy ? '检测中…' : '重新检测')
            .width('100%')
            .height(42)
            .fontSize(15)
            .fontColor('#FFFFFF')
            .backgroundColor(this.busy ? '#7A0A59F7' : C_PRIMARY)
            .borderRadius(21)
            .enabled(!this.busy)
            .onClick(() => {
              this.run();
            })
          this.TipCard()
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

  @Builder
  HeroCard(r: Ipv6Report) {
    Column({ space: 8 }) {
      Row() {
        Text(r.reachable ? '✓' : '!')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(r.reachable ? C_OK : C_WARN)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .borderRadius(16)
          .backgroundColor(r.reachable ? '#140EA96E' : '#1AE6820C')
        Text(r.reachable ? 'IPv6 端到端可用' : 'IPv6 尚不可用')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
      }
      .width('100%')

      Text(r.detail)
        .fontSize(12)
        .fontColor(C_TEXT2)
        .lineHeight(18)
        .width('100%')
      if (r.publicV6 !== '') {
        Text(`公网 IPv6：${r.publicV6}`)
          .fontSize(12)
          .fontColor(C_OK)
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }

  @Builder
  ChecksCard(r: Ipv6Report) {
    Column({ space: 0 }) {
      Text('检测项')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
        .padding({ bottom: 6 })
      ForEach(r.checks, (s: string, i: number) => {
        Row({ space: 8 }) {
          Text(`${i + 1}`)
            .fontSize(10)
            .fontColor(C_PRIMARY)
            .width(16)
          Text(s)
            .fontSize(11)
            .fontColor(C_TEXT)
            .lineHeight(17)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 7, bottom: 7 })
      }, (s: string, i: number) => `ipv6_${i}_${s}`)
    }
    .advCardStyle()
  }

  @Builder
  TipCard() {
    Column({ space: 6 }) {
      Text('为什么本机有 v6 地址仍可能检测失败')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 路由器可能只分配了 IPv6 内网地址（ULA），没有公网前缀或没开转发。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 运营商、防火墙或 DNS 解析策略可能阻断 IPv6 出口，此时系统仍会优先尝试 IPv6 导致「时快时慢」。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .advCardStyle()
  }
}
