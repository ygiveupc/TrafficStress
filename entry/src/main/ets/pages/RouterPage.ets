/**
 * 路由器监控 - 独立页面
 *
 * 从工具箱宫格进入。视图（RouterView）自带标题栏与返回按钮。
 */

import { RouterView } from './Router';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct RouterPage {
  build() {
    Column() {
      RouterView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
