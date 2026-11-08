/**
 * 工具清单（首页快捷入口 / 工具箱宫格 / 我的页共用）
 *
 * 「铁锅炖」是个大杂烩：以后还会往锅里扔更多小工具，
 * 所以工具的名字、描述、路由、配色、图标只在这里维护一份，
 * 新增一个工具 = 往 TOOLS 里加一条，三个页面自动跟着长出来。
 *
 * 图标统一用 24×24 视口的 line path 命令：纯线稿、零图片资源，
 * 线宽与圆头在绘制处统一指定，保证三个图标看起来是「一套」。
 */

export class ToolEntry {
  /** 工具箱里的完整名称 */
  name: string = '';
  /** 首页快捷入口的短名（两个字，避免挤压） */
  short: string = '';
  /** 一句话说明 */
  desc: string = '';
  /** 目标页面路由 */
  route: string = '';
  /** 24×24 视口 path 命令 */
  icon: string = '';
  /** 图标主色 */
  color: string = '';
  /** 图标底色 */
  bg: string = '';
}

/**
 * 图标线稿统一 32×32 视口，绘制处 Path 组件也必须是 32×32。
 *
 * 实测（模拟器 + 真机多轮验证）：ArkUI Path 的命令坐标以「组件尺寸」为偏移——
 * 显示位置 = 命令坐标 − 组件宽高。所以坐标要写成直觉值 +32：
 * 内容 bbox 中心 (48,48) 显示在组件中心 (16,16)，
 * 显示范围约 2.5~29.5，铺满组件八成并严格居中于底色块。
 * 注意：viewPort 只裁剪不缩放；scale 会把超出组件的内容裁掉，都不能用来放大。
 * 线宽 2.9，与 32 视口的线条粗细匹配。
 */

/** 流量压测：三根上升的柱子（显示 bbox y 2.5~29.5，中心 16） */
export const ICON_STRESS: string = 'M36.67 60 L36.67 48.67 M48 60 L48 42 M59.33 60 L59.33 36';

/** 网络测速：3/4 圆表盘 + 指针（显示圆心 16,18，弧顶 4.67） */
export const ICON_SPEED: string = 'M37.33 58 A13.33 13.33 0 1 1 58.67 58 M48 50 L54.4 39.07';

/** 网络诊断：一条脉冲波形（显示 bbox y 3.2~28.8） */
export const ICON_DIAG: string = 'M34 48 L38.67 48 L42 36.67 L50 59.33 L53.33 48 L62 48';

/**
 * 网络信号：三层 Wi-Fi 弧 + 一个点。
 * 三条弧同心（显示圆心 16,26），半径 10.67 / 16 / 21.33，张角 ±58°，
 * 端点由 cos58°=0.5299、sin58°=0.8480 手算；弧顶 4.67，点 26，上下对称。
 * 坐标按「显示位置 = 命令坐标 − 组件尺寸」的实测规律整体 +32（相对显示值）。
 */
export const ICON_SIGNAL: string =
  'M42.35 48.95 A10.67 10.67 0 0 1 53.65 48.95 ' +
  'M39.52 44.43 A16 16 0 0 1 56.48 44.43 ' +
  'M36.7 39.91 A21.33 21.33 0 0 1 59.3 39.91 ' +
  'M47.2 58 L48.8 58';

function makeTool(name: string, short: string, desc: string, route: string,
  icon: string, color: string, bg: string): ToolEntry {
  const t: ToolEntry = new ToolEntry();
  t.name = name;
  t.short = short;
  t.desc = desc;
  t.route = route;
  t.icon = icon;
  t.color = color;
  t.bg = bg;
  return t;
}

export const TOOLS: ToolEntry[] = [
  makeTool('流量压测', '压测', '按额度持续跑满带宽，看吞吐稳不稳',
    'pages/StressPage', ICON_STRESS, '#E6820C', '#FFF4E5'),
  makeTool('网络测速', '测速', '延迟 / 下载 / 上传，换算宽带档位',
    'pages/SpeedPage', ICON_SPEED, '#0A59F7', '#EDF3FF'),
  makeTool('网络诊断', '诊断', 'TCP Ping / 端口 / DNS / HTTP 探测',
    'pages/DiagPage', ICON_DIAG, '#0EA96E', '#E7F7EF'),
  makeTool('网络信号', '信号', 'Wi-Fi / 移动网络的信号强度与链路详情',
    'pages/SignalPage', ICON_SIGNAL, '#7B5CFA', '#F1EDFF')
];

/** 首页放前四个常用入口，再多就挤了；完整清单在工具箱 */
export const HOME_ENTRIES: ToolEntry[] = TOOLS.slice(0, 4);

/** 按路由找工具，找不到返回 undefined */
export function findTool(route: string): ToolEntry | undefined {
  for (let i = 0; i < TOOLS.length; i++) {
    if (TOOLS[i].route === route) {
      return TOOLS[i];
    }
  }
  return undefined;
}
