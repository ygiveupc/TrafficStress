/**
 * 网络诊断 - 独立页面
 *
 * 从工具箱的宫格进入；视图自带标题栏与返回按钮。
 */

import { DiagCenterView } from './DiagCenter';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct DiagPage {
  build() {
    Column() {
      DiagCenterView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
