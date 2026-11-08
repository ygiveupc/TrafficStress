/**
 * 网络信号 - 独立页面
 *
 * 从工具箱宫格进入。视图（SignalView）自带标题栏与返回按钮，
 * 这里只负责把它撑满整页。
 */

import { SignalView } from './Signal';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct SignalPage {
  build() {
    Column() {
      SignalView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
