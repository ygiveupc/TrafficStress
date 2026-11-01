/**
 * 首页 - 概览
 *
 * 压测、测速、诊断都收进工具箱后，首页不承载具体功能，只做「一眼看清」：
 *  - 当前网络与公网出口 IP
 *  - 三个功能入口（和工具箱里的宫格指向同一批页面）
 *  - 最近一次压测 / 测速的结果摘要，点一下直接进对应页面
 *
 * 记录用扁平字符串状态展示，不进 UI 结构里做可空判断，
 * 概览只需要几行摘要，没必要把整个记录对象搬进 @State。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { IpCard } from '../components/IpCard';
import { RecordStore } from '../service/RecordStore';
import { SpeedStore } from '../service/SpeedStore';
import {
  StressRecord,
  formatBytes,
  formatRecordTime,
  formatSpeed,
  stopReasonText
} from '../model/StressTypes';
import { SpeedResult, fmtMbps, gradeText } from '../model/SpeedTypes';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_DIVIDER, C_WARN }
  from '../model/Theme';

@Component
export struct HomeView {
  @State hasStress: boolean = false;
  @State hasSpeed: boolean = false;
  @State stressMain: string = '';
  @State stressSub: string = '';
  @State speedMain: string = '';
  @State speedSub: string = '';

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    RecordStore.init(ctx);
    SpeedStore.init(ctx);
    this.reload();
  }

  private async reload(): Promise<void> {
    const list: StressRecord[] = await RecordStore.load();
    if (list.length > 0) {
      const r: StressRecord = list[0];
      this.stressMain = `${formatBytes(r.bytes)} · 平均 ${formatSpeed(r.avgBps)}`;
      this.stressSub = `${formatRecordTime(r.ts)} · ${stopReasonText(r.reason)}`;
      this.hasStress = true;
    } else {
      this.hasStress = false;
    }

    const plist: SpeedResult[] = await SpeedStore.load();
    if (plist.length > 0) {
      const p: SpeedResult = plist[0];
      this.speedMain = `下载 ${fmtMbps(p.downMbps)} Mbps · 延迟 ${p.latencyMs > 0 ? `${p.latencyMs}ms` : '—'}`;
      this.speedSub = `${formatRecordTime(p.ts)} · ${gradeText(p.downMbps)}`;
      this.hasSpeed = true;
    } else {
      this.hasSpeed = false;
    }
  }

  private go(url: string): void {
    router.pushUrl({ url: url }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `打开失败：${err.message}`, duration: 2000 });
    });
  }

  build() {
    Column() {
      // 头部
      Column() {
        Text('概览')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Text('网络状态 · 快捷入口 · 最近结果')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })

      Scroll() {
        Column({ space: 12 }) {
          IpCard()

          // 快捷入口
          Row({ space: 10 }) {
            this.QuickEntry('pages/StressPage', '压测',
              'M7 20 L7 4 M4 7 L7 4 L10 7 M17 4 L17 20 M14 17 L17 20 L20 17', '#E6820C', '#FFF4E5')
            this.QuickEntry('pages/SpeedPage', '测速',
              'M4 16 A8 8 0 0 1 20 16 M12 16 L16.5 9.5', '#0A59F7', '#EDF3FF')
            this.QuickEntry('pages/DiagPage', '诊断',
              'M2 12 L6.5 12 L9 6.5 L13 17.5 L15.5 12 L22 12', '#0EA96E', '#E7F7EF')
          }
          .width('100%')

          this.RecentCard()

          Text('本工具用于自有或已授权网络的测试与诊断，压测会产生真实流量，请留意套餐余量。')
            .fontSize(11)
            .fontColor(C_WARN)
            .width('100%')
            .lineHeight(16)
            .padding({ left: 4, right: 4 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
      .onVisibleAreaChange([0.0, 0.01], (isVisible: boolean, ratio: number) => {
        // 页签切回来、或从子页面返回时刷新记录
        if (isVisible && ratio > 0) {
          this.reload();
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  @Builder
  QuickEntry(route: string, label: string, icon: string, color: string, bg: string) {
    Column({ space: 7 }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(40)
          .height(40)
          .borderRadius(12)
          .backgroundColor(bg)
        Path()
          .width(23)
          .height(23)
          .commands(icon)
          .stroke(color)
          .strokeWidth(2)
          .strokeLineCap(LineCapStyle.Round)
          .strokeLineJoin(LineJoinStyle.Round)
          .fill('#00000000')
      }
      .width(40)
      .height(40)

      Text(label)
        .fontSize(12)
        .fontColor(C_TEXT)
    }
    .layoutWeight(1)
    .padding({ top: 12, bottom: 12 })
    .backgroundColor(C_CARD)
    .borderRadius(14)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.go(route);
    })
  }

  @Builder
  RecentCard() {
    Column({ space: 10 }) {
      Text('最近结果')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')

      if (!this.hasStress && !this.hasSpeed) {
        Text('还没有记录。从上面挑一个功能跑一次，结果会自动留在这里。')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
          .lineHeight(18)
      }

      if (this.hasStress) {
        this.RecentRow(0, 'pages/StressPage')
      }

      if (this.hasSpeed) {
        this.RecentRow(1, 'pages/SpeedPage')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  /**
   * 最近结果一行。
   * 只按值传常量（种类 / 路由），动态文本在内部直接读 @State ——
   * @Builder 按值传参不会随状态刷新，传字符串会停在首次渲染的值。
   */
  @Builder
  RecentRow(kind: number, route: string) {
    Row({ space: 10 }) {
      Text(kind === 0 ? '压测' : '测速')
        .fontSize(11)
        .fontColor(C_PRIMARY)
        .backgroundColor(C_PRIMARY_BG)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .borderRadius(999)

      Column({ space: 3 }) {
        Text(kind === 0 ? this.stressMain : this.speedMain)
          .fontSize(13)
          .fontColor(C_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(kind === 0 ? this.stressSub : this.speedSub)
          .fontSize(10)
          .fontColor(C_TEXT2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('›')
        .fontSize(18)
        .fontColor('#C4CCD9')
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 0.5 }, color: C_DIVIDER })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.go(route);
    })
  }
}
