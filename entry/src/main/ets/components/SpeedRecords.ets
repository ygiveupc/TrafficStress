/**
 * 测速记录列表（「我的」页使用）
 *
 * 数据来自 SpeedStore（最近 20 条），点击可复制整行结果。
 */

import { promptAction } from '@kit.ArkUI';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { SpeedStore } from '../service/SpeedStore';
import { SpeedResult, fmtMbps } from '../model/SpeedTypes';
import { formatBytes, formatRecordTime } from '../model/StressTypes';
import { C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_DANGER } from '../model/Theme';

@Component
export struct SpeedRecords {
  /** 嵌入模式：只出列表，卡片壳与标题交给父容器 */
  @Prop embedded: boolean = false;
  @State list: SpeedResult[] = [];

  aboutToAppear(): void {
    this.reload();
  }

  reload(): void {
    SpeedStore.load().then((l: SpeedResult[]) => {
      this.list = l;
    });
  }

  private copyOne(r: SpeedResult): void {
    const up: string = r.upMbps < 0 ? '未测出' : `${fmtMbps(r.upMbps)} Mbps`;
    const text: string = `${formatRecordTime(r.ts)} 网络测速（${r.sourceName}）\n` +
      `下载 ${fmtMbps(r.downMbps)} Mbps / 上传 ${up} / 延迟 ${r.latencyMs} ms / 抖动 ${r.jitterMs} ms`;
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      promptAction.showToast({ message: '已复制到剪贴板', duration: 1500 });
    }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `复制失败：${err.message}`, duration: 2000 });
    });
  }

  private clearAll(): void {
    SpeedStore.clear().then(() => {
      this.list = [];
      promptAction.showToast({ message: '已清空测速记录', duration: 1500 });
    });
  }

  build() {
    Column({ space: 10 }) {
      if (!this.embedded) {
        Row() {
          Text('测速记录')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .layoutWeight(1)
          if (this.list.length > 0) {
            Text('清空')
              .fontSize(13)
              .fontColor(C_DANGER)
              .onClick(() => {
                this.clearAll();
              })
          }
        }
        .width('100%')
      }

      if (this.list.length === 0) {
        Text('暂无记录，到「工具箱 · 测速」跑一次')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
      } else {
        ForEach(this.list, (r: SpeedResult, i: number) => {
          Column({ space: 4 }) {
            Row() {
              Text(formatRecordTime(r.ts))
                .fontSize(13)
                .fontColor(C_TEXT)
                .fontWeight(FontWeight.Medium)
                .layoutWeight(1)
              Text(`↓ ${fmtMbps(r.downMbps)} / ↑ ${fmtMbps(r.upMbps)} Mbps`)
                .fontSize(12)
                .fontColor(C_PRIMARY)
            }
            .width('100%')

            Row() {
              Text(`${r.latencyMs > 0 ? `${r.latencyMs}ms` : '延迟 —'} · 抖动 ${r.jitterMs}ms`)
                .fontSize(11)
                .fontColor(C_TEXT2)
                .layoutWeight(1)
              Text(formatBytes(r.bytes))
                .fontSize(11)
                .fontColor(C_TEXT2)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ top: 8, bottom: 8 })
          .border({ width: { top: 0.5 }, color: '#0F182431' })
          .onClick(() => {
            this.copyOne(r);
          })
        }, (r: SpeedResult, i: number) => `sr_${r.ts}_${i}`)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .backgroundColor(this.embedded ? '#00000000' : C_CARD)
    .borderRadius(this.embedded ? 0 : 16)
    .padding(this.embedded ? 0 : 16)
    .onVisibleAreaChange([0.0, 0.01], (isVisible: boolean, ratio: number) => {
      // 页签切回来时刷新：首页完成的压测/测速不会自动通知到这里
      if (isVisible && ratio > 0) {
        this.reload();
      }
    })
  }
}
