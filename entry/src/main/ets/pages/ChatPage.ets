/** 局域网聊天室独立页 */
import { ChatView } from './ChatView';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct ChatPage {
  build() {
    Column() {
      ChatView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
