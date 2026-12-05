/**
 * 工具清单（首页快捷入口 / 工具箱宫格 / 我的页共用）
 *
 * 「万维工坊」是个工具合集：以后还会往里加更多小工具，
 * 所以工具的名字、描述、路由、配色、图标只在这里维护一份，
 * 新增一个工具 = 往 TOOLS 里加一条，三个页面自动跟着长出来。
 *
 * 图标统一用 32×32 视口的 line path 命令：纯线稿、零图片资源，
 * 线宽与圆头在公共组件 ToolIcon 里统一指定，保证七个图标是「一套」。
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
 * ★ 图标坐标约定（模拟器受控实验标定，务必遵守）
 * ------------------------------------------------------------------
 * 实测（网格标定实验，多组命令×窗口交叉验证）：
 *  1. ArkUI Path 的命令坐标以「物理像素 px」为单位渲染，与组件的
 *     width/height（vp）完全无关——组件只是裁剪窗口，从左上角 (0,0) 起画。
 *  2. Shape 的 viewPort 只裁剪不缩放；scale 是组件级变换，放大会裁出窗口。
 *  3. strokeWidth 是 vp/Length 单位，不随命令空间缩放——命令空间小、线宽大，
 *     就是旧图标「缩成一坨粗线」的根因。
 *
 * 因此图标统一按「px 设计空间」绘制：
 *  - 直觉设计空间 0~100（内容约 5~95，90px 图形）；
 *  - 命令 = 直觉坐标 + 20（窗口 140px，(140-100)/2=20，内容严格居中）；
 *  - Path 窗口固定 '140px'，线宽 '8px'（≈24 单位图标线宽 2 的比例）。
 * 绘制统一收口到 components/ToolIcon.ets。
 */

/** 流量压测：三根递增的柱 + 底部基线 + 顶部上升箭头（数据吞吐向上） */
export const ICON_STRESS: string =
  'M28 108 L112 108 ' +
  'M42 108 L42 82 ' +
  'M70 108 L70 58 ' +
  'M98 108 L98 35 ' +
  'M88 47 L98 35 L108 47';

/** 网络测速：3/4 圆表盘 + 指针 + 圆心点（直觉圆心 50,48，半径 38） */
export const ICON_SPEED: string =
  'M43.13 94.87 A38 38 0 1 1 96.87 94.87 ' +
  'M70 68 L92 46 ' +
  'M69.4 68 L70.6 68';

/** 网络诊断：清晰心电脉冲波（平段→尖峰→回落→平段），比锯齿波更易读 */
export const ICON_DIAG: string =
  'M25 72 L43 72 L51 46 L68 96 L80 60 L90 72 L113 72';

/** 网络信号：标准 Wi-Fi——三道同心弧（直觉圆心 50,78，张角 ±45°）+ 底点 */
export const ICON_SIGNAL: string =
  'M55.86 83.86 A20 20 0 0 1 84.14 83.86 ' +
  'M44.54 72.46 A36 36 0 0 1 95.46 72.46 ' +
  'M33.23 61.23 A52 52 0 0 1 106.77 61.23 ' +
  'M68.4 98 L71.6 98';

/** 网络电台：一台收音机——机身 + 扬声器圆 + 两条调频刻度 + 斜天线 */
export const ICON_RADIO: string =
  'M28 54 L112 54 L112 102 L28 102 Z ' +
  'M36 78 A12 12 0 1 1 60 78 A12 12 0 1 1 36 78 ' +
  'M80 68 L104 68 ' +
  'M80 88 L104 88 ' +
  'M32 54 L58 28';

/** 局域网扫描：雷达——双层同心半弧 + 水平基线 + 斜扫描线 + 中心点 */
export const ICON_LAN: string =
  'M30 90 A40 40 0 0 1 110 90 ' +
  'M46 90 A24 24 0 0 1 94 90 ' +
  'M25 90 L115 90 ' +
  'M70 90 L96 46 ' +
  'M68.4 90 L71.6 90';

/** 路由器监控：带双天线的路由器 + 天线顶帽 + 三颗状态灯 */
export const ICON_ROUTER: string =
  'M28 66 L112 66 L112 100 L28 100 Z ' +
  'M48 66 L48 40 ' +
  'M92 66 L92 40 ' +
  'M38 40 L58 40 ' +
  'M82 40 L102 40 ' +
  'M40 83 L48 83 ' +
  'M66 83 L74 83 ' +
  'M92 83 L100 83';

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
    'pages/SignalPage', ICON_SIGNAL, '#7B5CFA', '#F1EDFF'),
  makeTool('网络电台', '电台', '收听流媒体电台，也能自己贴地址',
    'pages/RadioPage', ICON_RADIO, '#D6408A', '#FDEBF4'),
  makeTool('局域网扫描', '内网', '扫当前网段，看局域网里都有谁在线',
    'pages/LanPage', ICON_LAN, '#0E8FA9', '#E4F5F8'),
  makeTool('路由器监控', '路由', '盯住网关：在线状态、延迟、健康度与事件',
    'pages/RouterPage', ICON_ROUTER, '#0B8F7A', '#E3F6F1')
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
