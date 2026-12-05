/** DNS 查询独立页 */
import { DnsView } from './Advanced';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct DnsPage {
  build() {
    Column() {
      DnsView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
