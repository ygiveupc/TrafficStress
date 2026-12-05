/**
 * 网络深度诊断 - 主视图
 *
 * 六阶段一键体检：链路 / DNS / TCP 时延 / HTTP / 网关 / 端口组。
 * 与旧版四个独立工具卡片相比，新增评分、阶段进度、抖动与丢包、
 * 可操作建议和历史记录；旧的一次性工具能力全部保留在体检结果里。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DiagEngine, DiagReport, DiagCheck, DiagHistoryItem } from '../service/DiagEngine';
import { DiagStore } from '../service/DiagStore';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_OK, C_WARN, C_DANGER, C_DIVIDER }
  from '../model/Theme';

function statusColor(s: string): string {
  if (s === '通过') {
    return C_OK;
  }
  if (s === '警告') {
    return C_WARN;
  }
  if (s === '失败') {
    return C_DANGER;
  }
  return C_PRIMARY;
}

function scoreColor(score: number): string {
  if (score >= 85) {
    return C_OK;
  }
  if (score >= 65) {
    return C_PRIMARY;
  }
  if (score >= 40) {
    return C_WARN;
  }
  return C_DANGER;
}

@Component
export struct DiagCenterView {
  @State target: string = 'mirrors.cernet.edu.cn';
  @State report: DiagReport = new DiagReport();
  @State history: DiagHistoryItem[] = [];
  @State showHistory: boolean = false;
  @State expanded: string = '';

  aboutToAppear(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    DiagStore.init(ctx);
    DiagStore.load().then((list: DiagHistoryItem[]) => {
      this.history = list;
    });
  }

  private start(): void {
    if (this.report.running) {
      return;
    }
    const t: string = this.target.trim();
    if (t === '') {
      promptAction.showToast({ message: '请输入目标主机或 IP', duration: 1800 });
      return;
    }
    this.expanded = '';
    DiagEngine.run(t, (r: DiagReport) => {
      this.report = r;
    }).then((r: DiagReport) => {
      const item: DiagHistoryItem = new DiagHistoryItem();
      item.at = r.finishedAt;
      item.score = r.score;
      item.verdict = r.verdict;
      item.target = r.target;
      DiagStore.save(item).then(() => {
        DiagStore.load().then((list: DiagHistoryItem[]) => {
          this.history = list;
        });
      });
    }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `体检失败：${err.message}`, duration: 2000 });
    });
  }

  private clearHistory(): void {
    DiagStore.clear().then(() => {
      this.history = [];
      promptAction.showToast({ message: '历史已清空', duration: 1500 });
    });
  }

  private timeText(ts: number): string {
    const d: Date = new Date(ts);
    const hh: string = d.getHours().toString().padStart(2, '0');
    const mm: string = d.getMinutes().toString().padStart(2, '0');
    return `${d.getMonth() + 1}/${d.getDate()} ${hh}:${mm}`;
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
          Text('网络深度诊断')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text('六阶段体检 · 评分 · 优化建议')
            .fontSize(11)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.history.length > 0 ? `历史 ${this.history.length}` : '')
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(10)
          .onClick(() => {
            if (this.history.length > 0) {
              this.showHistory = !this.showHistory;
            }
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 12 }) {
          this.HeroCard()
          this.ConfigCard()

          if (this.showHistory) {
            this.HistoryCard()
          }

          if (this.report.checks.length > 0) {
            this.StageCard()
            if (this.report.samples.length > 1) {
              this.LatencyCard()
            }
            this.AdviceCard()
          } else {
            this.IntroCard()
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

  // ---- 评分主卡 ----
  @Builder
  HeroCard() {
    Column() {
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Progress({
            value: this.report.score,
            total: 100,
            type: ProgressType.Ring
          })
            .width(104)
            .height(104)
            .color(scoreColor(this.report.score))
            .backgroundColor('#1F182431')
          Column() {
            Text(`${this.report.score}`)
              .fontSize(30)
              .fontWeight(FontWeight.Bold)
              .fontColor(scoreColor(this.report.score))
            Text('综合分')
              .fontSize(10)
              .fontColor(C_TEXT2)
          }
        }
        .width(104)
        .height(104)

        Column({ space: 8 }) {
          Text(this.report.finishedAt > 0 ? this.report.verdict : '准备就绪')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text(this.report.finishedAt > 0
            ? `耗时 ${Math.round((this.report.finishedAt - this.report.startedAt) / 100) / 10} 秒 · 目标 ${this.report.target}`
            : '点下方按钮，自动跑完六项检查')
            .fontSize(12)
            .fontColor(C_TEXT2)
            .lineHeight(18)
          Row({ space: 6 }) {
            Text(`${this.report.checks.filter((c: DiagCheck) => c.status === '通过').length}/6 通过`)
              .fontSize(11)
              .fontColor(C_OK)
              .backgroundColor('#120EA96E')
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(8)
            if (this.report.running) {
              Text('检测中…')
                .fontSize(11)
                .fontColor(C_PRIMARY)
                .backgroundColor(C_PRIMARY_BG)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(8)
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 16 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 目标配置 ----
  @Builder
  ConfigCard() {
    Column({ space: 10 }) {
      Text('检测目标')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      TextInput({ text: this.target, placeholder: '域名或 IP，如 mirrors.cernet.edu.cn' })
        .width('100%')
        .height(40)
        .fontSize(14)
        .onChange((v: string) => {
          this.target = v;
        })

      Row({ space: 8 }) {
        Button('DNS')
          .fontSize(12)
          .height(30)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(15)
          .onClick(() => {
            this.target = '223.5.5.5';
          })
        Button('百度')
          .fontSize(12)
          .height(30)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(15)
          .onClick(() => {
            this.target = 'www.baidu.com';
          })
        Button('网关')
          .fontSize(12)
          .height(30)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .borderRadius(15)
          .onClick(() => {
            this.target = '192.168.1.1';
          })
      }
      .width('100%')

      Button(this.report.running ? '体检进行中…' : '开始六项体检')
        .fontSize(15)
        .fontColor('#FFFFFF')
        .backgroundColor(this.report.running ? '#7A0A59F7' : C_PRIMARY)
        .width('100%')
        .height(42)
        .borderRadius(21)
        .enabled(!this.report.running)
        .onClick(() => {
          this.start();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 阶段明细 ----
  @Builder
  StageCard() {
    Column({ space: 0 }) {
      Row() {
        Text('检查明细')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text(`${this.report.score} / 100`)
          .fontSize(13)
          .fontColor(scoreColor(this.report.score))
      }
      .width('100%')
      .padding({ bottom: 8 })

      ForEach(this.report.checks, (c: DiagCheck, idx: number) => {
        Column() {
          Row({ space: 8 }) {
            Text(`${idx + 1}`)
              .fontSize(11)
              .fontColor('#FFFFFF')
              .fontWeight(FontWeight.Bold)
              .width(20)
              .height(20)
              .textAlign(TextAlign.Center)
              .borderRadius(10)
              .backgroundColor(statusColor(c.status))

            Text(c.title)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(C_TEXT)
              .layoutWeight(1)

            Text(c.status)
              .fontSize(11)
              .fontColor(statusColor(c.status))
            Text(`${c.score}/${c.maxScore}`)
              .fontSize(11)
              .fontColor(C_TEXT2)
              .width(38)
              .textAlign(TextAlign.End)
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .onClick(() => {
            this.expanded = this.expanded === c.id ? '' : c.id;
          })

          if (this.expanded === c.id && c.detail !== '') {
            Text(c.detail)
              .fontSize(12)
              .fontColor(C_TEXT2)
              .lineHeight(18)
              .width('100%')
              .padding({ bottom: 10 })
          }
          if (idx < this.report.checks.length - 1) {
            Divider().color(C_DIVIDER).strokeWidth(0.5)
          }
        }
        .width('100%')
      }, (c: DiagCheck) => `${c.id}_${c.status}_${c.score}_${c.detail}`)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 时延柱状图 ----
  @Builder
  LatencyCard() {
    Column({ space: 10 }) {
      Row() {
        Text('TCP 握手时延采样')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text(`${this.report.samples.length} 次`)
          .fontSize(12)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      Row({ space: 6 }) {
        ForEach(this.report.samples, (ms: number, i: number) => {
          Column() {
            Column()
              .width('100%')
              .height(this.barHeight(ms))
              .backgroundColor(ms < 100 ? C_OK : (ms < 300 ? C_WARN : C_DANGER))
              .borderRadius({ topLeft: 3, topRight: 3, bottomLeft: 0, bottomRight: 0 })
            Text(`${ms}`)
              .fontSize(9)
              .fontColor(C_TEXT2)
              .margin({ top: 3 })
          }
          .width(28)
          .justifyContent(FlexAlign.End)
        }, (ms: number, i: number) => `${i}_${ms}`)
      }
      .width('100%')
      .height(86)
      .alignItems(VerticalAlign.Bottom)
      .justifyContent(FlexAlign.SpaceEvenly)

      Text('每根柱子是一次 TCP 握手耗时；高度差越大说明抖动越明显。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  private barHeight(ms: number): number {
    if (ms <= 0) {
      return 2;
    }
    return Math.max(4, Math.min(58, Math.round(ms / 8)));
  }

  // ---- 建议 ----
  @Builder
  AdviceCard() {
    Column({ space: 8 }) {
      Row() {
        Text('优化建议')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text(`${this.report.suggestions.length} 条`)
          .fontSize(12)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      ForEach(this.report.suggestions, (s: string, i: number) => {
        Row({ space: 8 }) {
          Text(`${i + 1}`)
            .fontSize(11)
            .fontColor(C_WARN)
            .fontWeight(FontWeight.Bold)
          Text(s)
            .fontSize(12)
            .fontColor(C_TEXT)
            .lineHeight(18)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ top: 6, bottom: 6 })
      }, (s: string, i: number) => `adv_${i}_${s}`)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 历史 ----
  @Builder
  HistoryCard() {
    Column({ space: 0 }) {
      Row() {
        Text('最近体检')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text('清空')
          .fontSize(12)
          .fontColor(C_DANGER)
          .onClick(() => {
            this.clearHistory();
          })
      }
      .width('100%')
      .padding({ bottom: 6 })

      ForEach(this.history, (h: DiagHistoryItem, i: number) => {
        Row({ space: 10 }) {
          Text(`${h.score}`)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(scoreColor(h.score))
            .width(32)
          Column({ space: 2 }) {
            Text(h.verdict)
              .fontSize(12)
              .fontColor(C_TEXT)
            Text(`${this.timeText(h.at)} · ${h.target}`)
              .fontSize(10)
              .fontColor(C_TEXT2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 8, bottom: 8 })
      }, (h: DiagHistoryItem, i: number) => `${h.at}_${i}`)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 首次进入说明 ----
  @Builder
  IntroCard() {
    Column({ space: 8 }) {
      Text('这轮体检会做什么')
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_TEXT)
      Text('① 读取本机 IP / 网关 / DNS / MTU，确认链路层正常')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .lineHeight(18)
        .width('100%')
      Text('② 并发解析三个常用域名，检查 DNS 是否稳定')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .lineHeight(18)
        .width('100%')
      Text('③ 对目标端口做 6 次 TCP 握手，统计延迟、抖动与丢包')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .lineHeight(18)
        .width('100%')
      Text('④ 并发访问三个 HTTPS 站点，验证真实可用性')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .lineHeight(18)
        .width('100%')
      Text('⑤ 探测网关可达性，⑥ 检查目标主机常用端口开放情况')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .lineHeight(18)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  @Builder
  TipCard() {
    Column({ space: 6 }) {
      Text('口径与边界')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
      Text('· 鸿蒙普通应用不开放 ICMP，所有「时延」都是 TCP 建连耗时，与系统 ping 的 ICMP 值口径不同。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 端口检查只探常用端口的开放状态，不对目标做大规模扫描；请仅用于自有或已授权目标。')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .lineHeight(17)
        .width('100%')
      Text('· 评分是基于本轮采样的 heuristics，不等于运营商 SLA 或专业拨测结论。')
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
