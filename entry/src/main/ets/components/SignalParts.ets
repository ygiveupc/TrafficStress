/**
 * 网络信号页用的小部件
 *
 * 单独拆成 @Component + @Prop，而不是 @Builder 传参：
 * @Builder 按值传的动态内容是取「首次渲染」时的值，信号强度、IP 每次刷新都变，
 * 用 @Builder 传参会出现「数字不动」；@Prop 才是跟着父状态走的。
 */

import { C_TEXT, C_TEXT2, C_DIVIDER } from '../model/Theme';

/** 五格信号柱（level 0~4，越大格数越多） */
@Component
export struct SignalBars {
  @Prop level: number = 0;
  @Prop color: string = '#0A59F7';

  build() {
    Row({ space: 5 }) {
      ForEach([0, 1, 2, 3, 4], (i: number) => {
        Column()
          .width(9)
          .height(14 + i * 9)
          .borderRadius(3)
          .backgroundColor(i <= this.level ? this.color : '#1F182431')
      }, (i: number) => `bar_${i}`)
    }
    .height(52)
    .alignItems(VerticalAlign.Bottom)
  }
}

/** 一行「名称 — 值」，last 为 true 时不画分割线 */
@Component
export struct InfoRow {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop last: boolean = false;

  build() {
    Row({ space: 12 }) {
      Text(this.label)
        .fontSize(13)
        .fontColor(C_TEXT2)
        .width('38%')
      Text(this.value)
        .fontSize(13)
        .fontColor(C_TEXT)
        .textAlign(TextAlign.End)
        .layoutWeight(1)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .alignItems(VerticalAlign.Top)
    .border({ width: { bottom: this.last ? 0 : 0.5 }, color: C_DIVIDER })
  }
}
