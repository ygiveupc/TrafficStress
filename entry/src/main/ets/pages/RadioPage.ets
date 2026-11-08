/**
 * 网络电台 - 独立页面
 *
 * 从工具箱宫格进入。视图（RadioView）自带标题栏与返回按钮。
 */

import { RadioView } from './Radio';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct RadioPage {
  build() {
    Column() {
      RadioView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
