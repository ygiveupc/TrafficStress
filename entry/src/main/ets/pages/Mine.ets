/**
 * 我的页签
 *
 * 集中放「看数据」和「看说明」的内容：当前网络/公网 IP、两类记录、版本与合规说明。
 * 首页只做概览，具体功能都在工具箱里，这里不重复放操作入口。
 */

import { IpCard } from '../components/IpCard';
import { StressRecords } from '../components/StressRecords';
import { SpeedRecords } from '../components/SpeedRecords';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_DIVIDER } from '../model/Theme';

/** 应用信息（与 AppScope/app.json5 保持一致） */
const APP_NAME: string = '铁锅炖';
const APP_VERSION: string = '1.4.0';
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
  build() {
    Column() {
      // 顶栏
      Row() {
        Column() {
          Text('我的')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text('网络信息 · 记录 · 关于')
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })

      Scroll() {
        Column({ space: 12 }) {
          IpCard()
          StressRecords()
          SpeedRecords()
          this.AboutCard()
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

  @Builder
  AboutCard() {
    Column({ space: 10 }) {
      Text('关于')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)

      Row() {
        Text(APP_NAME)
          .fontSize(14)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(`v${APP_VERSION}`)
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(999)
      }
      .width('100%')

      Text(`包名 ${BUNDLE_NAME} · 本机私有分发，未上架应用市场`)
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Text('功能一览')
        .fontSize(13)
        .fontColor(C_TEXT)
        .width('100%')

      this.Line('首页 · 概览：当前网络与出口 IP、功能快捷入口、最近一次压测/测速结果')
      this.Line('工具箱 · 流量压测：自定义额度/并发/限速/时长，实时速率曲线与额度保护')
      this.Line('工具箱 · 网络测速：延迟 / 下载 / 上传三段式，给出宽带档位建议')
      this.Line('工具箱 · 网络诊断：连通性、端口、DNS、HTTP 探测')
      this.Line('我的 · 记录：压测与测速历史，可查看详情并复制导出')

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Text('权限与隐私')
        .fontSize(13)
        .fontColor(C_TEXT)
        .width('100%')
      this.Line('仅申请网络权限（INTERNET），不申请存储、通讯录、定位等任何权限')
      this.Line('所有记录保存在本机应用沙箱，不上传服务器、不收集设备信息')
      this.Line('IP 查询只把请求发往公开接口，用于显示出口地址，不做其他用途')
      this.Line('统计值为应用内部请求字节数，不含协议头与重传开销，不作为计费依据')

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Text('使用限制')
        .fontSize(13)
        .fontColor(C_WARN)
        .width('100%')
      this.Line('仅允许对公开测速节点或自有/已授权服务器压测测速')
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
