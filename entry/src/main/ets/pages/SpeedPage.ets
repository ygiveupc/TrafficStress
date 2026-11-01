/**
 * 网络测速 - 独立页面
 *
 * 从工具箱的宫格进入；视图自带标题栏与返回按钮。
 */

import { SpeedView } from './SpeedTest';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct SpeedPage {
  build() {
    Column() {
      SpeedView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
