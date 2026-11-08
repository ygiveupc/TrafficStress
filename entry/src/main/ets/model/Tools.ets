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

/** 流量压测：三根上升的柱子，表示吞吐量往上顶 */
export const ICON_STRESS: string = 'M5.5 19.5 L5.5 13 M11.5 19.5 L11.5 8.5 M17.5 19.5 L17.5 4';

/** 网络测速：半圆表盘 + 指针 */
export const ICON_SPEED: string = 'M3.5 16.5 A9 9 0 0 1 21.5 16.5 M12.5 16.5 L17 10.5';

/** 网络诊断：一条脉冲波形 */
export const ICON_DIAG: string = 'M2.5 12 L6 12 L8.5 7 L12.5 17 L15 12 L21.5 12';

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
    'pages/DiagPage', ICON_DIAG, '#0EA96E', '#E7F7EF')
];

/** 首页只放前三个常用入口，再多就挤了；完整清单在工具箱 */
export const HOME_ENTRIES: ToolEntry[] = TOOLS.slice(0, 3);

/** 按路由找工具，找不到返回 undefined */
export function findTool(route: string): ToolEntry | undefined {
  for (let i = 0; i < TOOLS.length; i++) {
    if (TOOLS[i].route === route) {
      return TOOLS[i];
    }
  }
  return undefined;
}
