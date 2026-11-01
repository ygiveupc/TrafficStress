/**
 * 流量压测 - 独立页面
 *
 * 从工具箱的宫格进入。视图本身（StressView）自带标题栏与返回按钮，
 * 这里只负责把它撑满整页，不再重复画标题。
 */

import { StressView } from './Index';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct StressPage {
  build() {
    Column() {
      StressView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
