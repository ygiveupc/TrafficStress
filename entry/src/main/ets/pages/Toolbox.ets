/**
 * 工具箱页签
 *
 * 功能入口宫格：每个能力一张卡片，点进去是独立页面。
 * 之前用顶部分段切换把「测速 / 诊断」挤在一页，功能一多就装不下；
 * 改成宫格后新增功能只要往 TOOLS 里加一条，不用再动布局。
 *
 * 图标用 Path 手绘线稿（24×24 视口），零图片资源、跟随主题色，也不用担心
 * 换主题或深色模式时图标不匹配。
 */

import { promptAction, router } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { C_BG, C_CARD, C_TEXT, C_TEXT2 } from '../model/Theme';

class ToolEntry {
  name: string = '';
  desc: string = '';
  route: string = '';
  /** SVG path 命令，24×24 视口 */
  icon: string = '';
  /** 图标主色 */
  color: string = '';
  /** 图标底色 */
  bg: string = '';
}

function makeTool(name: string, desc: string, route: string,
  icon: string, color: string, bg: string): ToolEntry {
  const t: ToolEntry = new ToolEntry();
  t.name = name;
  t.desc = desc;
  t.route = route;
  t.icon = icon;
  t.color = color;
  t.bg = bg;
  return t;
}

const TOOLS: ToolEntry[] = [
  makeTool('流量压测', '按额度持续跑满带宽，看吞吐稳不稳',
    'pages/StressPage',
    'M7 20 L7 4 M4 7 L7 4 L10 7 M17 4 L17 20 M14 17 L17 20 L20 17',
    '#E6820C', '#FFF4E5'),
  makeTool('网络测速', '延迟 / 下载 / 上传，换算宽带档位',
    'pages/SpeedPage',
    'M4 16 A8 8 0 0 1 20 16 M12 16 L16.5 9.5',
    '#0A59F7', '#EDF3FF'),
  makeTool('网络诊断', 'TCP Ping / 端口 / DNS / HTTP 探测',
    'pages/DiagPage',
    'M2 12 L6.5 12 L9 6.5 L13 17.5 L15.5 12 L22 12',
    '#0EA96E', '#E7F7EF')
];

@Component
export struct ToolboxView {
  build() {
    Column() {
      // 头部
      Column() {
        Text('工具箱')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Text('一个入口，装下所有网络工具')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })

      Scroll() {
        Column() {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
            ForEach(TOOLS, (t: ToolEntry) => {
              this.ToolCard(t)
            }, (t: ToolEntry) => t.route)
            this.MoreCard()
          }
          .width('100%')

          Text('更多网络工具正在路上。想加什么功能，直接告诉我。')
            .fontSize(11)
            .fontColor(C_TEXT2)
            .width('100%')
            .padding({ left: 2, top: 4 })
            .lineHeight(16)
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
  ToolCard(t: ToolEntry) {
    Column({ space: 6 }) {
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(44)
            .height(44)
            .borderRadius(14)
            .backgroundColor(t.bg)
          Path()
            .width(24)
            .height(24)
            .commands(t.icon)
            .stroke(t.color)
            .strokeWidth(2)
            .strokeLineCap(LineCapStyle.Round)
            .strokeLineJoin(LineJoinStyle.Round)
            .fill('#00000000')
        }
        .width(44)
        .height(44)

        Blank()

        Text('›')
          .fontSize(20)
          .fontColor('#C4CCD9')
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Text(t.name)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
        .margin({ top: 2 })

      Text(t.desc)
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')
        .lineHeight(15)
        .maxLines(2)
    }
    .alignItems(HorizontalAlign.Start)
    .width('48%')
    .padding(14)
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .margin({ bottom: 12 })
    .onClick(() => {
      router.pushUrl({ url: t.route }).catch((err: BusinessError) => {
        promptAction.showToast({ message: `打开失败：${err.message}`, duration: 2000 });
      });
    })
  }

  @Builder
  MoreCard() {
    Column({ space: 6 }) {
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(44)
            .height(44)
            .borderRadius(14)
            .backgroundColor('#F2F4F7')
          Text('+')
            .fontSize(22)
            .fontColor('#B4BECC')
        }
        .width(44)
        .height(44)

        Blank()
      }
      .width('100%')

      Text('更多功能')
        .fontSize(15)
        .fontColor(C_TEXT2)
        .width('100%')
        .margin({ top: 2 })

      Text('正在开发中')
        .fontSize(11)
        .fontColor(C_TEXT2)
        .width('100%')
        .lineHeight(15)
    }
    .alignItems(HorizontalAlign.Start)
    .width('48%')
    .padding(14)
    .borderRadius(16)
    .border({ width: 1, color: '#E3E8EF', style: BorderStyle.Dashed })
    .margin({ bottom: 12 })
    .onClick(() => {
      promptAction.showToast({ message: '这个位置留给下一个功能', duration: 1800 });
    })
  }
}
