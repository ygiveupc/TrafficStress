/**
 * 工具箱页签
 *
 * 把「网络测速」和「网络诊断」收进同一个页签，用顶部分段切换，
 * 底部导航只保留三个一级入口（首页 / 工具箱 / 我的），避免入口散落。
 */

import { SpeedView } from './SpeedTest';
import { ToolsView } from './Tools';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG } from '../model/Theme';

/** 分段项 */
const SEG_LABELS: string[] = ['网络测速', '网络诊断'];

@Component
export struct ToolboxView {
  @State seg: number = 0;

  build() {
    Column() {
      // 分段切换
      Row({ space: 8 }) {
        ForEach(SEG_LABELS, (label: string, i: number) => {
          Text(label)
            .fontSize(13)
            .fontWeight(this.seg === i ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.seg === i ? '#FFFFFF' : C_TEXT2)
            .backgroundColor(this.seg === i ? C_PRIMARY : C_CARD)
            .padding({ left: 16, right: 16, top: 7, bottom: 7 })
            .borderRadius(999)
            .onClick(() => {
              if (this.seg !== i) {
                this.seg = i;
              }
            })
        }, (label: string, i: number) => `${label}_${i}`)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 4 })

      Column() {
        if (this.seg === 0) {
          SpeedView()
        } else {
          ToolsView()
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
