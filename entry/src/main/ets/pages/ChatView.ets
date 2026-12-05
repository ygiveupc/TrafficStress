/**
 * 局域网聊天室视图
 * 同 WiFi 设备互聊：UDP 发现在线成员，TCP 直连投递消息。
 * 消息与身份本地留存，退出页面自动断开所有 socket。
 */

import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { ChatRoom, ChatStore, ChatPeer, ChatMessage } from '../service/ChatRoom';
import {
  C_BG, C_CARD, C_TEXT, C_TEXT2, C_PRIMARY, C_PRIMARY_BG,
  C_OK, C_DIVIDER, C_CHIP_BG
} from '../model/Theme';

@Styles
function chatCardStyle() {
  .width('100%')
  .backgroundColor(C_CARD)
  .borderRadius(16)
  .padding(14)
}

@Component
export struct ChatView {
  @State messages: ChatMessage[] = [];
  @State peers: ChatPeer[] = [];
  @State draft: string = '';
  @State nickDraft: string = '';
  @State roomDraft: string = '大厅';
  @State status: string = '正在启动…';
  @State online: number = 0;
  @State showSettings: boolean = true;

  private room: ChatRoom = new ChatRoom();
  private scroller: Scroller = new Scroller();
  private ready: boolean = false;

  aboutToAppear(): void {
    this.bootstrap();
  }

  aboutToDisappear(): void {
    this.room.stop();
  }

  private async bootstrap(): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      await this.room.prepare(ctx);
      this.nickDraft = this.room.nick === ''
        ? `工友${Math.floor(Math.random() * 9000 + 1000)}`
        : this.room.nick;
      if (this.room.nick === '') {
        await this.room.setNick(this.nickDraft);
      }
      this.roomDraft = this.room.room;

      const old: ChatMessage[] = await ChatStore.history();
      this.messages = old;
      this.status = '准备就绪 · 点击「进入房间」开始发现同伴';

      this.room.onPeers = (list: ChatPeer[]): void => {
        this.peers = list;
        this.online = list.length;
      };
      this.room.onStatus = (s: string): void => {
        this.status = s;
      };
      this.room.onMessage = (msg: ChatMessage): void => {
        this.messages = [...this.messages, msg];
        ChatStore.saveHistory(this.messages);
        setTimeout(() => {
          try {
            this.scroller.scrollEdge(Edge.Bottom);
          } catch (err) {
            // 忽略
          }
        }, 60);
      };
      this.ready = true;
    } catch (err) {
      this.status = '初始化失败，请重试';
    }
  }

  /** 进入 / 重新进入房间 */
  private async join(): Promise<void> {
    if (!this.ready) {
      return;
    }
    const nick: string = this.nickDraft.trim();
    if (nick === '') {
      promptAction.showToast({ message: '请先填个昵称', duration: 1600 });
      return;
    }
    await this.room.setNick(nick);
    const target: string = this.roomDraft.trim() === '' ? '大厅' : this.roomDraft.trim();
    await this.room.setRoom(target);
    if (this.room.isRunning) {
      this.room.stop();
    }
    await this.room.start();
  }

  private async send(): Promise<void> {
    const text: string = this.draft.trim();
    if (text === '') {
      return;
    }
    this.draft = '';
    await this.room.send(text);
  }

  private async clearHistory(): Promise<void> {
    this.messages = [];
    await ChatStore.clearHistory();
    promptAction.showToast({ message: '聊天记录已清空', duration: 1600 });
  }

  build() {
    Column() {
      // 标题栏
      Row({ space: 10 }) {
        Text('←')
          .fontSize(22)
          .fontColor(C_PRIMARY)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            router.back();
          })
        Column() {
          Text('局域网聊天室')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
          Text('同一 WiFi · 无需服务器 · 端到端直连')
            .fontSize(11)
            .fontColor(C_TEXT2)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      // 状态条（用 Row 做圆点，避免 Shape 组件在 Row 内的布局异常）
      Row({ space: 8 }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.room.isRunning ? C_OK : '#B0B6BE')
        Text(this.status)
          .fontSize(12)
          .fontColor(C_TEXT2)
          .layoutWeight(1)
        Text('在线 ' + this.online)
          .fontSize(12)
          .fontColor(C_PRIMARY)
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .margin({ left: 16, right: 16 })
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .backgroundColor(C_CARD)
      .borderRadius(12)

      // 设置区（可折叠）
      Column() {
        Row() {
          Text('身份与房间')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(C_TEXT)
          Blank()
          Text(this.showSettings ? '收起 ↑' : '设置 ↓')
            .fontSize(12)
            .fontColor(C_PRIMARY)
            .onClick(() => {
              this.showSettings = !this.showSettings;
            })
        }
        .width('100%')

        if (this.showSettings) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('昵称')
                .fontSize(12)
                .fontColor(C_TEXT2)
                .width(34)
              TextInput({ text: this.nickDraft, placeholder: '别人看到的名字' })
                .fontSize(13)
                .height(36)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.nickDraft = v;
                })
            }
            Row({ space: 8 }) {
              Text('房间')
                .fontSize(12)
                .fontColor(C_TEXT2)
                .width(34)
              TextInput({ text: this.roomDraft, placeholder: '大厅' })
                .fontSize(13)
                .height(36)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.roomDraft = v;
                })
            }
            Row({ space: 8 }) {
              Button('进入房间')
                .fontSize(13)
                .height(34)
                .layoutWeight(1)
                .onClick(() => {
                  this.join();
                })
              Button('回环自测')
                .fontSize(13)
                .height(34)
                .backgroundColor(C_CHIP_BG)
                .fontColor(C_TEXT)
                .onClick(() => {
                  this.room.selfTest();
                })
            }
          }
          .margin({ top: 10 })
        }
      }
      .chatCardStyle()
      .margin({ left: 16, right: 16, top: 10 })

      // 在线成员
      if (this.peers.length > 0) {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.peers, (p: ChatPeer) => {
              Column({ space: 4 }) {
                Stack() {
                  Circle({ width: 34, height: 34 })
                    .fill(p.color)
                  Text(p.nick.substring(0, 1).toUpperCase())
                    .fontSize(15)
                    .fontColor(Color.White)
                    .fontWeight(FontWeight.Bold)
                }
                Text(p.nick)
                  .fontSize(10)
                  .fontColor(C_TEXT2)
                  .maxLines(1)
                  .width(40)
                  .textAlign(TextAlign.Center)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }, (p: ChatPeer) => p.id)
          }
          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .margin({ top: 10 })
      }

      // 消息列表
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.messages.length === 0) {
            Column({ space: 8 }) {
              Text('💬')
                .fontSize(34)
              Text('还没有消息')
                .fontSize(14)
                .fontColor(C_TEXT2)
              Text('让同一 WiFi 下的朋友也打开「局域网聊天室」，点「进入房间」即可互聊')
                .fontSize(11)
                .fontColor(C_TEXT2)
                .textAlign(TextAlign.Center)
                .padding({ left: 30, right: 30 })
            }
            .width('100%')
            .padding({ top: 60 })
          } else {
            ForEach(this.messages, (m: ChatMessage) => {
              this.MessageBubble(m)
            }, (m: ChatMessage) => m.key)
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 18 })
      }
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)

      // 输入区
      Row({ space: 8 }) {
        TextInput({ text: this.draft, placeholder: '说点什么…' })
          .height(42)
          .fontSize(14)
          .layoutWeight(1)
          .backgroundColor(C_CARD)
          .onChange((v: string) => {
            this.draft = v;
          })
          .onSubmit(() => {
            this.send();
          })
        Button('发送')
          .height(42)
          .fontSize(14)
          .onClick(() => {
            this.send();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 14 })
      .backgroundColor(C_CARD)
      .border({ width: { top: 1 }, color: C_DIVIDER })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }

  @Builder
  MessageBubble(m: ChatMessage) {
    if (m.system) {
      Text(m.text)
        .fontSize(11)
        .fontColor(C_TEXT2)
        .backgroundColor(C_CHIP_BG)
        .padding({ left: 12, right: 12, top: 5, bottom: 5 })
        .borderRadius(12)
        .alignSelf(ItemAlign.Center)
    } else {
      Row({ space: 8 }) {
        if (!m.mine) {
          Stack() {
            Circle({ width: 30, height: 30 })
              .fill(m.color)
            Text(m.nick.substring(0, 1).toUpperCase())
              .fontSize(13)
              .fontColor(Color.White)
              .fontWeight(FontWeight.Bold)
          }
        }
        Column({ space: 4 }) {
          if (!m.mine) {
            Text(m.nick)
              .fontSize(10)
              .fontColor(C_TEXT2)
          }
          Column({ space: 2 }) {
            Text(m.text)
              .fontSize(14)
              .fontColor(m.mine ? Color.White : C_TEXT)
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .backgroundColor(m.mine ? C_PRIMARY : C_CARD)
              .borderRadius({ topLeft: 14, topRight: 14, bottomLeft: m.mine ? 14 : 2, bottomRight: m.mine ? 2 : 14 })
            Text(ChatView.timeOf(m.ts))
              .fontSize(9)
              .fontColor(C_TEXT2)
              .alignSelf(m.mine ? ItemAlign.End : ItemAlign.Start)
          }
          .alignItems(m.mine ? HorizontalAlign.End : HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .alignItems(m.mine ? HorizontalAlign.End : HorizontalAlign.Start)
      }
      .width('100%')
      .justifyContent(m.mine ? FlexAlign.End : FlexAlign.Start)
    }
  }

  private static timeOf(ts: number): string {
    const d: Date = new Date(ts);
    const h: string = d.getHours().toString().padStart(2, '0');
    const m: string = d.getMinutes().toString().padStart(2, '0');
    return `${h}:${m}`;
  }
}
