/** IPv6 检测独立页 */
import { Ipv6View } from './Advanced';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct Ipv6Page {
  build() {
    Column() {
      Ipv6View()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
