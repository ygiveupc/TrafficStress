/**
 * 我的页签 —— 应用中心
 *
 * 「铁锅炖」是一锅大杂烩：现在炖着压测、测速、诊断，以后还会往里加别的工具。
 * 所以这一页不能只服务测速，得做成应用级的中心：
 *  - 应用名片：名字、定位、版本、已下锅的工具数
 *  - 当前网络（任何工具都用得上的底账）
 *  - 工具清单：直接读 model/Tools.ets，加工具这里自动多一行
 *  - 使用记录：压测 / 测速分段切换，以后新工具加一段即可
 *  - 本地数据与隐私、使用限制
 *
 * 记录组件用 embedded 模式挂进来，卡片壳和标题由这里统一提供，
 * 避免「一张卡里再套一张卡」的重影感。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { IpCard } from '../components/IpCard';
import { StressRecords } from '../components/StressRecords';
import { SpeedRecords } from '../components/SpeedRecords';
import { RecordStore } from '../service/RecordStore';
import { SpeedStore } from '../service/SpeedStore';
import { TOOLS, ToolEntry } from '../model/Tools';
import {
  C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_DANGER, C_DIVIDER
} from '../model/Theme';

/** 应用信息（与 AppScope/app.json5 保持一致） */
const APP_NAME: string = '铁锅炖';
const APP_VERSION: string = '1.5.0';
const APP_SLOGAN: string = '一口锅，炖着各种网络小工具';
const BUNDLE_NAME: string = 'com.example.trafficstress';

@Styles
function cardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(16)
}

@Component
export struct MineView {
  /** 使用记录分段：0 压测 / 1 测速 */
  @State recTab: number = 0;
  @State stressCount: number = 0;
  @State speedCount: number = 0;

  aboutToAppear(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    RecordStore.init(ctx);
    SpeedStore.init(ctx);
    this.refreshCounts();
  }

  private refreshCounts(): void {
    RecordStore.load().then((l) => {
      this.stressCount = l.length;
    });
    SpeedStore.load().then((l) => {
      this.speedCount = l.length;
    });
  }

  private go(url: string): void {
    router.pushUrl({ url: url }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `打开失败：${err.message}`, duration: 2000 });
    });
  }

  private clearAllRecords(): void {
    AlertDialog.show({
      title: '清空本地记录',
      message: '将删除本机保存的全部压测与测速记录，删除后无法恢复。',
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
          RecordStore.clear();
          SpeedStore.clear();
          this.stressCount = 0;
          this.speedCount = 0;
          promptAction.showToast({ message: '本地记录已清空', duration: 1500 });
        }
      }
    });
  }

  build() {
    Column() {
      // 顶栏
      Column() {
        Text('我的')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Text('应用 · 网络 · 工具 · 记录')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })

      Scroll() {
        Column({ space: 12 }) {
          this.AppCard()
          IpCard()
          this.ToolCard()
          this.RecordsCard()
          this.NoticeCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
      .onVisibleAreaChange([0.0, 0.01], (isVisible: boolean, ratio: number) => {
        if (isVisible && ratio > 0) {
          this.refreshCounts();
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  // ---- 应用名片 ----

  @Builder
  AppCard() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Image($r('app.media.app_icon'))
          .width(52)
          .height(52)
          .borderRadius(14)
          .objectFit(ImageFit.Contain)

        Column({ space: 4 }) {
          Row({ space: 8 }) {
            Text(APP_NAME)
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_TEXT)
            Text(`v${APP_VERSION}`)
              .fontSize(10)
              .fontColor(C_PRIMARY)
              .backgroundColor(C_PRIMARY_BG)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .borderRadius(999)
          }
          .alignItems(VerticalAlign.Center)

          Text(APP_SLOGAN)
            .fontSize(11)
            .fontColor(C_TEXT2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text(`${TOOLS.length} 个工具`)
          .fontSize(11)
          .fontColor(C_TEXT)
          .backgroundColor('#0F000000')
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
        Text(`${this.stressCount + this.speedCount} 条本地记录`)
          .fontSize(11)
          .fontColor(C_TEXT)
          .backgroundColor('#0F000000')
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
        Blank()
        Text('还会加更多')
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .cardStyle()
  }

  // ---- 工具清单（读 model/Tools.ets，加工具自动多一行） ----

  @Builder
  ToolCard() {
    Column({ space: 2 }) {
      Row() {
        Text('工具')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(`共 ${TOOLS.length} 个`)
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')
      .margin({ bottom: 6 })

      ForEach(TOOLS, (t: ToolEntry) => {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(36)
              .height(36)
              .borderRadius(12)
              .backgroundColor(t.bg)
            Path()
              .width(24)
              .height(24)
              .commands(t.icon)
              .stroke(t.color)
              .strokeWidth(2.2)
              .strokeLineCap(LineCapStyle.Round)
              .strokeLineJoin(LineJoinStyle.Round)
              .fill('#00000000')
          }
          .width(36)
          .height(36)

          Column({ space: 2 }) {
            Text(t.name)
              .fontSize(14)
              .fontColor(C_TEXT)
            Text(t.desc)
              .fontSize(11)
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
        .padding({ top: 9, bottom: 9 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.go(t.route);
        })
      }, (t: ToolEntry) => t.route)

      Row({ space: 12 }) {
        Text('+')
          .fontSize(18)
          .fontColor('#B4BECC')
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .borderRadius(12)
          .backgroundColor('#F2F4F7')
        Text('更多工具正在下锅')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ top: 9 })
      .alignItems(VerticalAlign.Center)
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  // ---- 使用记录（分段） ----

  @Builder
  RecordsCard() {
    Column({ space: 10 }) {
      Row() {
        Text('使用记录')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        if (this.stressCount + this.speedCount > 0) {
          Text('清空')
            .fontSize(13)
            .fontColor(C_DANGER)
            .onClick(() => {
              this.clearAllRecords();
            })
        }
      }
      .width('100%')

      Row() {
        this.SegTab('压测', 0)
        this.SegTab('测速', 1)
      }
      .width('100%')
      .padding(3)
      .backgroundColor('#0F000000')
      .borderRadius(10)

      if (this.recTab === 0) {
        StressRecords({ embedded: true })
      } else {
        SpeedRecords({ embedded: true })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  /**
   * 分段按钮。
   * 只按值传常量（标签、段号），条数在内部读 @State ——
   * @Builder 按值传的动态内容不会随状态刷新。
   */
  @Builder
  SegTab(label: string, idx: number) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(12)
        .fontWeight(this.recTab === idx ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.recTab === idx ? C_PRIMARY : C_TEXT2)
      if ((idx === 0 ? this.stressCount : this.speedCount) > 0) {
        Text(`${idx === 0 ? this.stressCount : this.speedCount}`)
          .fontSize(10)
          .fontColor(this.recTab === idx ? C_PRIMARY : C_TEXT2)
      }
    }
    .layoutWeight(1)
    .height(32)
    .justifyContent(FlexAlign.Center)
    .borderRadius(8)
    .backgroundColor(this.recTab === idx ? '#FFFFFF' : '#00000000')
    .onClick(() => {
      this.recTab = idx;
    })
  }

  // ---- 隐私 · 权限 · 使用限制 ----

  @Builder
  NoticeCard() {
    Column({ space: 10 }) {
      Text('关于与说明')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      Row() {
        Text('包名')
          .fontSize(13)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(BUNDLE_NAME)
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      Row() {
        Text('分发方式')
          .fontSize(13)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text('本机私有分发，未上架应用市场')
          .fontSize(11)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Text('权限与隐私')
        .fontSize(13)
        .fontColor(C_TEXT)
        .width('100%')
      this.Line('仅申请网络权限（INTERNET），不申请存储、通讯录、定位等任何权限')
      this.Line('记录只保存在本机应用沙箱，不上传服务器、不收集设备信息')
      this.Line('IP 查询只把请求发往公开接口，用于显示出口地址，不做其他用途')
      this.Line('压测统计为应用内部请求字节数，不含协议头与重传开销，不作为计费依据')

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Text('使用限制')
        .fontSize(13)
        .fontColor(C_WARN)
        .width('100%')
      this.Line('仅允许对自己拥有或已获授权的网络与服务做测试、诊断')
      this.Line('禁止任何形式的恶意压测、刷流量、攻击行为，使用者自行承担全部责任')
    }
    .alignItems(HorizontalAlign.Start)
    .cardStyle()
  }

  @Builder
  Line(text: string) {
    Text(`· ${text}`)
      .fontSize(11)
      .fontColor(C_TEXT2)
      .lineHeight(17)
      .width('100%')
  }
}
