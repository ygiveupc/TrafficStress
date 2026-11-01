/**
 * 应用主框架
 *
 * 底部三个一级页签：
 *   首页   —— 流量压测（参数 / 实时监控 / 开始停止）
 *   工具箱 —— 网络测速 + 网络诊断
 *   我的   —— 当前网络与公网 IP、两类记录、关于与合规
 *
 * 用 Tabs 而不是路由跳转：页签切换不重建页面栈，压测任务与实时数据不会因为
 * 去看一眼记录就被打断；Tabs 的 TabContent 也只在首次进入时创建。
 */

import { StressView } from './Index';
import { ToolboxView } from './Toolbox';
import { MineView } from './Mine';
import { C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY } from '../model/Theme';

@Entry
@Component
struct Main {
  @State current: number = 0;

  build() {
    Tabs({ barPosition: BarPosition.End, index: this.current }) {
      TabContent() {
        StressView()
      }
      .tabBar(this.TabHome())

      TabContent() {
        ToolboxView()
      }
      .tabBar(this.TabTools())

      TabContent() {
        MineView()
      }
      .tabBar(this.TabMine())
    }
    .barHeight(60)
    .barMode(BarMode.Fixed)
    .barBackgroundColor(C_CARD)
    .scrollable(false)
    .animationDuration(180)
    .divider({ strokeWidth: 0.5, color: '#0F182431' })
    .onChange((index: number) => {
      this.current = index;
    })
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  // ---- 底部页签（只读 @State 判断高亮，避免 @Builder 按值传参不刷新） ----

  @Builder
  TabHome() {
    Column({ space: 3 }) {
      Text('首页')
        .fontSize(14)
        .fontWeight(this.current === 0 ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.current === 0 ? C_PRIMARY : C_TEXT2)
      Row()
        .width(this.current === 0 ? 18 : 0)
        .height(3)
        .borderRadius(2)
        .backgroundColor(C_PRIMARY)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  TabTools() {
    Column({ space: 3 }) {
      Text('工具箱')
        .fontSize(14)
        .fontWeight(this.current === 1 ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.current === 1 ? C_PRIMARY : C_TEXT2)
      Row()
        .width(this.current === 1 ? 18 : 0)
        .height(3)
        .borderRadius(2)
        .backgroundColor(C_PRIMARY)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  TabMine() {
    Column({ space: 3 }) {
      Text('我的')
        .fontSize(14)
        .fontWeight(this.current === 2 ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.current === 2 ? C_PRIMARY : C_TEXT2)
      Row()
        .width(this.current === 2 ? 18 : 0)
        .height(3)
        .borderRadius(2)
        .backgroundColor(C_PRIMARY)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }
}
