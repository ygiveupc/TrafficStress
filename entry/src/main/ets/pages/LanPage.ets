/**
 * 局域网扫描 - 独立页面
 *
 * 从工具箱宫格进入。视图（LanView）自带标题栏与返回按钮。
 */

import { LanView } from './Lan';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct LanPage {
  build() {
    Column() {
      LanView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
