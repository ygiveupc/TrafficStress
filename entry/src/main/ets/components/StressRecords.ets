/**
 * 压测记录列表（「我的」页使用）
 *
 * 自己从 RecordStore 读数据，不依赖首页状态；首页只负责在任务结束时写入。
 * 点击某条记录看详情，详情里可复制成文本。
 */

import { promptAction } from '@kit.ArkUI';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { RecordStore } from '../service/RecordStore';
import {
  StressRecord,
  StopReason,
  formatBytes,
  formatSpeed,
  formatDuration,
  formatRecordTime,
  stopReasonText
} from '../model/StressTypes';
import { C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_DANGER, C_OK } from '../model/Theme';

@Component
export struct StressRecords {
  /**
   * 嵌入模式：只出列表，不要自己的卡片壳和标题。
   * 「我的」页把两类记录放进同一张「使用记录」卡里分段切换时用。
   */
  @Prop embedded: boolean = false;
  @State records: StressRecord[] = [];

  aboutToAppear(): void {
    this.reload();
  }

  /** 供父组件在压测结束后触发刷新 */
  reload(): void {
    RecordStore.load().then((list: StressRecord[]) => {
      this.records = list;
    });
  }

  private detailText(r: StressRecord): string {
    const lines: string[] = [];
    lines.push('【流量压测记录】');
    lines.push(`时间：${formatRecordTime(r.ts)}`);
    lines.push(`总流量：${formatBytes(r.bytes)}`);
    lines.push(`有效时长：${formatDuration(r.durationMs)}`);
    lines.push(`平均速率：${formatSpeed(r.avgBps)}`);
    lines.push(`峰值速率：${formatSpeed(r.peakBps)}`);
    lines.push(`成功 / 失败：${r.okCount} / ${r.failCount}`);
    lines.push(`结束原因：${stopReasonText(r.reason)}`);
    lines.push(`压测源：${r.url}`);
    return lines.join('\n');
  }

  private copyText(text: string): void {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      promptAction.showToast({ message: '已复制到剪贴板', duration: 1500 });
    }).catch((err: BusinessError) => {
      promptAction.showToast({ message: `复制失败：${err.message}`, duration: 2000 });
    });
  }

  private showDetail(r: StressRecord): void {
    const text: string = this.detailText(r);
    AlertDialog.show({
      title: '压测记录详情',
      message: text,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '关闭',
        action: () => {
        }
      },
      secondaryButton: {
        value: '复制详情',
        fontColor: C_PRIMARY,
        action: () => {
          this.copyText(text);
        }
      }
    });
  }

  private clearAll(): void {
    AlertDialog.show({
      title: '清空压测记录',
      message: '将删除本机保存的全部压测记录，删除后无法恢复。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: C_DANGER,
        action: () => {
          RecordStore.clear().then(() => {
            this.records = [];
            promptAction.showToast({ message: '记录已清空', duration: 1500 });
          });
        }
      }
    });
  }

  build() {
    Column({ space: 10 }) {
      if (!this.embedded) {
        Row() {
          Text('压测记录')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
            .layoutWeight(1)
          if (this.records.length > 0) {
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

      if (this.records.length === 0) {
        Text('暂无记录，完成一次压测后自动保存')
          .fontSize(12)
          .fontColor(C_TEXT2)
          .width('100%')
      } else {
        ForEach(this.records, (r: StressRecord, i: number) => {
          Column({ space: 4 }) {
            Row() {
              Text(formatRecordTime(r.ts))
                .fontSize(13)
                .fontColor(C_TEXT)
                .fontWeight(FontWeight.Medium)
                .layoutWeight(1)
              Text(stopReasonText(r.reason))
                .fontSize(11)
                .fontColor(r.reason === StopReason.QUOTA ? C_OK : C_TEXT2)
            }
            .width('100%')

            Row() {
              Text(`总流量 ${formatBytes(r.bytes)}`)
                .fontSize(12)
                .fontColor(C_TEXT2)
              Text(`时长 ${formatDuration(r.durationMs)}`)
                .fontSize(12)
                .fontColor(C_TEXT2)
              Text(`均值 ${formatSpeed(r.avgBps)}`)
                .fontSize(12)
                .fontColor(C_TEXT2)
            }
            .width('100%')
            .justifyContent(FlexAlign.SpaceBetween)
          }
          .width('100%')
          .padding({ top: 8, bottom: 8 })
          .border({ width: { top: 0.5 }, color: '#0F182431' })
          .onClick(() => {
            this.showDetail(r);
          })
        }, (r: StressRecord, i: number) => `${r.ts}_${i}`)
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
