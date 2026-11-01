/**
 * 公网 IP 卡片（可复用组件）
 *
 * 展示：网络类型 + 公网出口 IP + 归属地/运营商，附带手动刷新。
 * 首页「我的」页都放这一张，逻辑只维护一份。
 *
 * 说明：IP 只在对端服务器视角存在，查询时会把请求发往公开 IP 接口，
 * 不采集设备信息，也不做任何上报。
 */

import { IpInfoFetcher, IpInfo } from '../service/IpInfo';
import { NetWatcher, NetStatus } from '../service/NetWatcher';
import { C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_WARN, C_WARN_BG, C_OK } from '../model/Theme';

@Component
export struct IpCard {
  @State ip: string = '';
  @State region: string = '';
  @State isp: string = '';
  @State busy: boolean = false;
  @State err: string = '';
  @State netLabel: string = '';
  @State netCellular: boolean = false;

  private watcher: NetWatcher = new NetWatcher();

  aboutToAppear(): void {
    this.watcher.onChange = (s: NetStatus) => {
      const changed: boolean = this.netLabel !== s.label;
      this.netLabel = s.label;
      this.netCellular = s.cellular;
      if (changed) {
        this.refresh();
      }
    };
    const cur: NetStatus = this.watcher.current();
    this.netLabel = cur.label;
    this.netCellular = cur.cellular;
    this.watcher.start();
    this.refresh();
  }

  aboutToDisappear(): void {
    this.watcher.stop();
  }

  private async refresh(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const info: IpInfo = await IpInfoFetcher.fetch();
    this.busy = false;
    if (info.ok) {
      this.ip = info.ip;
      this.region = info.region;
      this.isp = info.isp;
      this.err = '';
    } else {
      this.ip = '';
      this.region = '';
      this.isp = '';
      this.err = info.err;
    }
  }

  private placeText(): string {
    if (this.err !== '' && this.ip === '') {
      return `查询失败：${this.err}`;
    }
    if (this.region === '' && this.isp === '') {
      return '归属地信息不可用';
    }
    if (this.isp === '') {
      return this.region;
    }
    if (this.region === '') {
      return this.isp;
    }
    return `${this.region} · ${this.isp}`;
  }

  private netColor(): string {
    if (this.netLabel === '无网络') {
      return C_WARN;
    }
    return this.netCellular ? C_WARN : C_OK;
  }

  private netBg(): string {
    if (this.netLabel === '无网络') {
      return C_WARN_BG;
    }
    return this.netCellular ? C_WARN_BG : '#0F0EA96E';
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('当前网络')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(C_TEXT)
          .layoutWeight(1)
        Text(this.busy ? '查询中…' : '刷新')
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .backgroundColor(C_PRIMARY_BG)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .onClick(() => {
            this.refresh();
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        Text(this.netLabel === '' ? '网络' : this.netLabel)
          .fontSize(11)
          .fontColor(this.netColor())
          .backgroundColor(this.netBg())
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(999)
        Text(this.ip === '' ? (this.busy ? '查询中…' : '未获取') : this.ip)
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.placeText())
        .fontSize(11)
        .fontColor(this.err !== '' && this.ip === '' ? C_WARN : C_TEXT2)
        .width('100%')
        .maxLines(2)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }
}
