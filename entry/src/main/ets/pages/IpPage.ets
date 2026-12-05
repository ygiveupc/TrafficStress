/** IP 档案独立页 */
import { IpView } from './Advanced';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct IpPage {
  build() {
    Column() {
      IpView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
