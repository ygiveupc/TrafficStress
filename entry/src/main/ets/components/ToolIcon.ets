/**
 * 工具图标（全应用唯一绘制入口）
 *
 * 首页快捷入口 / 工具箱宫格 / 我的工具清单，三处都用它。
 * 以前三处各写一遍 30 行 Path 绘制，参数漂移导致同一图标在不同页面大小不一；
 * 收口到这里后坐标、线宽、圆头、窗口全部固定，调用方只传色块大小/圆角/配色。
 *
 * ★ Path 的命令坐标是「物理像素 px」单位（受控实验标定，详见 model/Tools.ets），
 * 组件窗口只是裁剪框。这里窗口 '140px'、线宽 '8px'，与 px 命令空间成套设计；
 * 千万不要再把窗口改回 vp 数字——那会把图标裁回一小坨。
 *
 * 坐标约定见 model/Tools.ets：图标命令按「px 设计空间」（直觉 0~100 + 20 偏移），
 * Path 窗口固定 '140px'、线宽 '8px'，内容严格居中于色块。
 */

@Builder
export function ToolIcon(icon: string, color: string, bg: string, box: number = 40, radius: number = 13) {
  Stack({ alignContent: Alignment.Center }) {
    Column()
      .width(box)
      .height(box)
      .borderRadius(radius)
      .backgroundColor(bg)

    Path()
      .commands(icon)
      .stroke(color)
      .strokeWidth('8px')
      .strokeLineCap(LineCapStyle.Round)
      .strokeLineJoin(LineJoinStyle.Round)
      .fill('#00000000')
      .width('140px')
      .height('140px')
  }
  .width(box)
  .height(box)
}
