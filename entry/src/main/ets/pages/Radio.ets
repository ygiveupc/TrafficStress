/**
 * 网络电台 - 页面视图
 *
 * 万维工坊里的「听」：AVPlayer 直接拉流，预置三个可直连的台，
 * 其余靠用户自己贴地址（电台地址变动太频繁，内置越多死链越多）。
 *
 * 与其它工具一样：自带标题栏、返回按钮，进入即准备播放器，离开页面自动停止。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  Station, PRESET_STATIONS, RadioPlayer,
  R_IDLE, R_PREPARING, R_PLAYING, R_BUFFERING, R_PAUSED, R_ERROR
} from '../service/Radio';
import { RadioStore } from '../service/RadioStore';
import {
  C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG, C_OK, C_WARN, C_DANGER, C_DIVIDER
} from '../model/Theme';

@Component
export struct RadioView {
  @State custom: Station[] = [];
  @State curName: string = '';
  @State curUrl: string = '';
  @State curTag: string = '';
  @State state: string = R_IDLE;
  @State detail: string = '';
  @State volume: number = 70;
  @State newName: string = '';
  @State newUrl: string = '';

  private player: RadioPlayer = new RadioPlayer();

  aboutToAppear(): void {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    RadioStore.init(ctx);
    RadioStore.loadCustom().then((list: Station[]) => {
      this.custom = list;
    });
    RadioStore.loadVolume().then((v: number) => {
      this.volume = Math.round(v * 100);
      this.player.setVolume(v);
    });
    this.player.onChange = (state: string, detail: string) => {
      this.state = state;
      this.detail = detail;
    };
  }

  aboutToDisappear(): void {
    // 离开页面就把音频关掉，别在后台偷偷跑流量
    this.player.stop();
    this.player.release();
  }

  // ---------------- 逻辑 ----------------

  private allStations(): Station[] {
    return PRESET_STATIONS.concat(this.custom);
  }

  private isCurrent(s: Station): boolean {
    return this.curUrl !== '' && s.url === this.curUrl;
  }

  private isBusy(): boolean {
    return this.state === R_PREPARING || this.state === R_BUFFERING;
  }

  private stateText(): string {
    if (this.state === R_PLAYING) {
      return '播放中';
    }
    if (this.state === R_PREPARING) {
      return '连接中';
    }
    if (this.state === R_BUFFERING) {
      return '缓冲中';
    }
    if (this.state === R_PAUSED) {
      return '已暂停';
    }
    if (this.state === R_ERROR) {
      return '出错';
    }
    return '未播放';
  }

  private stateColor(): string {
    if (this.state === R_PLAYING) {
      return C_OK;
    }
    if (this.state === R_PREPARING || this.state === R_BUFFERING) {
      return C_WARN;
    }
    if (this.state === R_ERROR) {
      return C_DANGER;
    }
    return C_TEXT2;
  }

  private playStation(s: Station): void {
    this.curName = s.name;
    this.curUrl = s.url;
    this.curTag = s.tag;
    this.player.play(s.url);
  }

  private toggle(): void {
    if (this.state === R_PLAYING || this.state === R_PREPARING || this.state === R_BUFFERING) {
      this.player.pause();
      return;
    }
    if (this.state === R_PAUSED) {
      this.player.resume();
      return;
    }
    if (this.curUrl !== '') {
      this.player.play(this.curUrl);
      return;
    }
    // 还没选台：直接播第一个预置
    this.playStation(PRESET_STATIONS[0]);
  }

  private addCustom(): void {
    const name: string = this.newName.trim();
    const url: string = this.newUrl.trim();
    if (name === '') {
      promptAction.showToast({ message: '给电台起个名字', duration: 1800 });
      return;
    }
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      promptAction.showToast({ message: '地址要以 http:// 或 https:// 开头', duration: 2200 });
      return;
    }
    for (let i = 0; i < this.custom.length; i++) {
      if (this.custom[i].url === url) {
        promptAction.showToast({ message: '这个地址已经加过了', duration: 1800 });
        return;
      }
    }
    const s: Station = new Station();
    s.name = name;
    s.url = url;
    s.tag = '自定义';
    s.custom = true;
    const list: Station[] = this.custom.slice();
    list.push(s);
    this.custom = list;
    RadioStore.saveCustom(list);
    this.newName = '';
    this.newUrl = '';
    promptAction.showToast({ message: '已添加，点一下就能听', duration: 1800 });
  }

  private removeCustom(s: Station): void {
    const list: Station[] = [];
    for (let i = 0; i < this.custom.length; i++) {
      if (this.custom[i].url !== s.url) {
        list.push(this.custom[i]);
      }
    }
    this.custom = list;
    RadioStore.saveCustom(list);
    promptAction.showToast({ message: '已删除', duration: 1500 });
  }

  // ---------------- UI ----------------

  build() {
    Column() {
      // 顶部栏
      Row({ space: 10 }) {
        Text('←')
          .fontSize(20)
          .fontColor(C_PRIMARY)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back();
          })

        Column() {
          Text('网络电台')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text('流媒体 · 走流量，建议 Wi-Fi 下收听')
            .fontSize(12)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('■')
          .fontSize(15)
          .fontColor(this.curUrl !== '' ? C_DANGER : '#33182431')
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .backgroundColor('#0F000000')
          .borderRadius(18)
          .onClick(() => {
            if (this.curUrl === '') {
              return;
            }
            this.player.stop();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 12 }) {
          this.NowCard()
          this.StationsCard()
          this.CustomCard()
          this.TipsCard()
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  // ---- 正在播放 ----

  @Builder
  NowCard() {
    Column({ space: 14 }) {
      Row({ space: 14 }) {
        // 播放/暂停大按钮
        Stack() {
          Circle()
            .width(60)
            .height(60)
            .fill(this.isBusy() ? C_WARN : C_PRIMARY)
          Text(this.state === R_PLAYING ? '❚❚' : '▶')
            .fontSize(this.state === R_PLAYING ? 16 : 22)
            .fontColor('#FFFFFF')
        }
        .onClick(() => {
          this.toggle();
        })

        Column({ space: 4 }) {
          Text(this.curName !== '' ? this.curName : '还没选电台')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.curName !== '' ? this.detail : '从下面挑一个，或自己贴一个地址')
            .fontSize(12)
            .fontColor(C_TEXT2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(this.stateText())
              .fontSize(11)
              .fontColor('#FFFFFF')
              .backgroundColor(this.stateColor())
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .borderRadius(999)
            if (this.curTag !== '') {
              Text(this.curTag)
                .fontSize(11)
                .fontColor(C_TEXT)
                .backgroundColor('#0F000000')
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(999)
            }
          }
          .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.state === R_ERROR) {
        Text(this.detail)
          .fontSize(12)
          .fontColor(C_DANGER)
          .backgroundColor('#1AD94838')
          .width('100%')
          .padding(10)
          .borderRadius(10)
      }

      Divider().color(C_DIVIDER).strokeWidth(0.5)

      Row({ space: 10 }) {
        Text('音量')
          .fontSize(13)
          .fontColor(C_TEXT2)
        Slider({ value: this.volume, min: 0, max: 100, step: 1, style: SliderStyle.OutSet })
          .layoutWeight(1)
          .selectedColor(C_PRIMARY)
          .trackColor('#1F182431')
          .onChange((v: number, mode: SliderChangeMode) => {
            this.volume = Math.round(v);
            this.player.setVolume(this.volume / 100);
            if (mode === SliderChangeMode.End) {
              RadioStore.saveVolume(this.volume / 100);
            }
          })
        Text(`${this.volume}%`)
          .fontSize(13)
          .fontColor(C_TEXT)
          .width(40)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 电台列表 ----

  @Builder
  StationsCard() {
    Column() {
      Row() {
        Text('电台')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text('点一下就播')
          .fontSize(12)
          .fontColor(C_TEXT2)
      }
      .width('100%')
      .margin({ bottom: 6 })

      ForEach(this.allStations(), (s: Station, idx: number) => {
        Column() {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text(s.name)
                .fontSize(15)
                .fontColor(this.isCurrent(s) ? C_PRIMARY : C_TEXT)
                .fontWeight(this.isCurrent(s) ? FontWeight.Medium : FontWeight.Normal)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(s.tag)
                .fontSize(11)
                .fontColor(C_TEXT2)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (this.isCurrent(s) && this.state === R_PLAYING) {
              Text('播放中')
                .fontSize(11)
                .fontColor(C_OK)
                .backgroundColor('#140EA96E')
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(999)
            } else {
              Text('▶')
                .fontSize(13)
                .fontColor(C_PRIMARY)
                .width(26)
                .height(26)
                .textAlign(TextAlign.Center)
                .backgroundColor(C_PRIMARY_BG)
                .borderRadius(13)
            }
          }
          .width('100%')
          .height(52)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.playStation(s);
          })

          if (idx < this.allStations().length - 1) {
            Divider().color(C_DIVIDER).strokeWidth(0.5)
          }
        }
        .width('100%')
      }, (s: Station) => s.url)
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 自定义电台 ----

  @Builder
  CustomCard() {
    Column({ space: 10 }) {
      Row() {
        Text('自定义电台')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(C_TEXT)
        Blank()
        Text(`${this.custom.length} 个`)
          .fontSize(12)
          .fontColor(C_TEXT2)
      }
      .width('100%')

      Text('支持 .m3u8 / mp3 / aac 的音频流地址；电台换地址了就删掉重加。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')

      if (this.custom.length > 0) {
        Column() {
          ForEach(this.custom, (s: Station, idx: number) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(s.name)
                  .fontSize(14)
                  .fontColor(this.isCurrent(s) ? C_PRIMARY : C_TEXT)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(s.url)
                  .fontSize(11)
                  .fontColor(C_TEXT2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('删除')
                .fontSize(12)
                .fontColor(C_DANGER)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .onClick(() => {
                  this.removeCustom(s);
                })
            }
            .width('100%')
            .padding({ top: 8, bottom: 8 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.playStation(s);
            })
          }, (s: Station) => s.url)
        }
        .width('100%')
        .padding({ top: 2, bottom: 2 })
      }

      TextInput({ text: this.newName, placeholder: '名称，如「上海动感 101」' })
        .height(38)
        .width('100%')
        .fontSize(13)
        .backgroundColor('#0A000000')
        .borderRadius(8)
        .onChange((v: string) => {
          this.newName = v;
        })

      TextInput({ text: this.newUrl, placeholder: '流地址，如 https://.../live.m3u8' })
        .type(InputType.URL)
        .height(38)
        .width('100%')
        .fontSize(13)
        .backgroundColor('#0A000000')
        .borderRadius(8)
        .onChange((v: string) => {
          this.newUrl = v;
        })

      Button('添加电台')
        .fontSize(14)
        .width('100%')
        .height(38)
        .backgroundColor(C_PRIMARY)
        .onClick(() => {
          this.addCustom();
        })
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }

  // ---- 说明 ----

  @Builder
  TipsCard() {
    Column({ space: 6 }) {
      Text('关于电台')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_TEXT)
        .width('100%')
      Text('· 音频流是持续下载，1 小时大概 30~100 MB，Wi-Fi 下听更划算。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
      Text('· 预置电台为公开广播流，可能因地区限制、改地址或停播而失效；失效就换一个或自己加。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
      Text('· 部分系统版本会拦 http 明文流，若央广系列连不上，改用 https 地址的电台。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
      Text('· 离开本页会自动停止播放，避免后台悄悄走流量。')
        .fontSize(12)
        .fontColor(C_TEXT2)
        .width('100%')
    }
    .width('100%')
    .backgroundColor(C_CARD)
    .borderRadius(16)
    .padding(16)
  }
}
