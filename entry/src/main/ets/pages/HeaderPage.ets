/** HTTP 标头检查独立页 */
import { HeaderView } from './Advanced';
import { C_BG } from '../model/Theme';

@Entry
@Component
struct HeaderPage {
  build() {
    Column() {
      HeaderView()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}
