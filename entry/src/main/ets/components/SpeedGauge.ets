/**
 * 网络测速仪表盘
 *
 * 用 Canvas 手绘一块 240° 的指针式表盘，替代原来的环形进度条：
 *  - 刻度按对数分布（0 / 10 / 25 / 50 / 100 / 200 / 500 / 1000 Mbps），
 *    让 10M 的窄带和 500M 的千兆在同一块表上都有可读的角度差；
 *  - 进度弧颜色随速率由蓝转青绿，测完整体转绿；
 *  - 指针带缓动（33ms 一帧指数逼近），读数不会一跳一跳；
 *  - 中心留一块浅色圆盘，读数由 ArkUI 的 Text 叠上去，
 *    既能吃到系统字体渲染，也能直接跟随主题改颜色。
 *
 * 为什么不用 Progress/Gauge 组件：ArkUI 自带的 Gauge 没有指针，
 * 只有色环；要指针 + 刻度 + 中心圆盘这种「真仪表盘」只能自己画。
 */

import { SpeedPhase } from '../model/SpeedTypes';
import { C_OK, C_TEXT, C_TEXT2 } from '../model/Theme';

/** 表盘量程与刻度（对数分布） */
const TICK_VALUES: number[] = [0, 10, 25, 50, 100, 200, 500, 1000];
const TICK_LABELS: string[] = ['0', '10', '25', '50', '100', '200', '500', '1k'];
const V_MAX: number = 1000;
/** 对数软起点：越小则低速段占的角度越多 */
const V_SOFT: number = 2;

/** 弧的起止角度（0° 在 3 点钟方向，顺时针为正）：150° 起，扫过 240° */
const A_START: number = 150;
const A_SWEEP: number = 240;

const RING_W: number = 14;
/** 表盘画布高度，以及与读数的对齐基准 */
export const GAUGE_H: number = 244;
const CY: number = 151;

const COL_TRACK: string = '#E8EEF9';
const COL_TICK: string = '#9AA8BE';
const COL_TICK_MINOR: string = '#C8D4E6';
const COL_LABEL: string = '#7E8CA3';
const COL_NEEDLE: string = '#1F2C46';
const COL_DIAL: string = '#F3F7FE';
const COL_DIAL_EDGE: string = '#E1E9F7';

/** Mbps → 0~1 的表盘归一化位置（对数） */
function vToT(v: number): number {
  if (v <= 0) {
    return 0;
  }
  const t: number = Math.log(1 + v / V_SOFT) / Math.log(1 + V_MAX / V_SOFT);
  return t > 1 ? 1 : t;
}

/** 0~1 → 弧度 */
function tToRad(t: number): number {
  return (A_START + t * A_SWEEP) * Math.PI / 180;
}

@Component
export struct SpeedGauge {
  /** 目标读数（Mbps） */
  @Prop @Watch('onInput') value: number = 0;
  /** 本次峰值（Mbps），用于表盘上的峰值刻线 */
  @Prop @Watch('onInput') peak: number = 0;
  @Prop @Watch('onInput') phase: SpeedPhase = SpeedPhase.IDLE;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  /** 当前画笔位置（缓动中的值） */
  private shown: number = 0;
  private target: number = 0;
  private peakV: number = 0;
  private timerId: number = -1;

  aboutToDisappear(): void {
    this.stopTimer();
  }

  private onInput(): void {
    this.target = this.value > 0 ? this.value : 0;
    this.peakV = this.peak > 0 ? this.peak : 0;
    if (!this.ready) {
      return;
    }
    // 结束/空闲时不做缓动，直接把针放到位
    if (this.phase === SpeedPhase.DONE || this.phase === SpeedPhase.IDLE) {
      this.shown = this.target;
      this.stopTimer();
      this.draw();
      return;
    }
    if (this.timerId === -1) {
      this.timerId = setInterval(() => {
        this.step();
      }, 33);
    }
  }

  /** 指数逼近：每帧走剩余距离的 20%，视觉上顺滑又不至于追不上 200ms 的采样节奏 */
  private step(): void {
    const diff: number = this.target - this.shown;
    if (Math.abs(diff) < 0.6) {
      this.shown = this.target;
      this.draw();
      this.stopTimer();
      return;
    }
    this.shown += diff * 0.2;
    this.draw();
  }

  private stopTimer(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    let w: number = ctx.width;
    let h: number = ctx.height;
    if (!(w > 0)) {
      w = 360;
    }
    if (!(h > 0)) {
      h = GAUGE_H;
    }
    ctx.clearRect(0, 0, w, h);

    const cx: number = w / 2;
    const cy: number = h * (CY / GAUGE_H);
    let r: number = Math.min((w - 44) / 2, cy - 16, (h - 16 - cy) * 2);
    if (!(r > 40)) {
      r = 40;
    }

    // ---- 1. 轨道 ----
    ctx.beginPath();
    ctx.lineWidth = RING_W;
    ctx.lineCap = 'round';
    ctx.strokeStyle = COL_TRACK;
    ctx.arc(cx, cy, r, tToRad(0), tToRad(1), false);
    ctx.stroke();

    // ---- 2. 刻度线（每个主刻度之间插 3 根次刻度，视觉等分） ----
    ctx.lineCap = 'butt';
    for (let i = 0; i < TICK_VALUES.length - 1; i++) {
      const t0: number = vToT(TICK_VALUES[i]);
      const t1: number = vToT(TICK_VALUES[i + 1]);
      for (let k = 1; k <= 3; k++) {
        const t: number = t0 + (t1 - t0) * k / 4;
        const a: number = tToRad(t);
        const c: number = Math.cos(a);
        const s: number = Math.sin(a);
        ctx.beginPath();
        ctx.lineWidth = 1.5;
        ctx.strokeStyle = COL_TICK_MINOR;
        ctx.moveTo(cx + c * (r - 9), cy + s * (r - 9));
        ctx.lineTo(cx + c * (r - 14), cy + s * (r - 14));
        ctx.stroke();
      }
    }

    ctx.font = '11px sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (let i = 0; i < TICK_VALUES.length; i++) {
      const a: number = tToRad(vToT(TICK_VALUES[i]));
      const c: number = Math.cos(a);
      const s: number = Math.sin(a);
      ctx.beginPath();
      ctx.lineWidth = 2;
      ctx.strokeStyle = COL_TICK;
      ctx.moveTo(cx + c * (r - 7), cy + s * (r - 7));
      ctx.lineTo(cx + c * (r - 19), cy + s * (r - 19));
      ctx.stroke();
      ctx.fillStyle = COL_LABEL;
      ctx.fillText(TICK_LABELS[i], cx + c * (r - 33), cy + s * (r - 33));
    }

    // ---- 3. 进度弧（蓝 → 青绿渐变，结束后整体转绿） ----
    const done: boolean = this.phase === SpeedPhase.DONE;
    const tNow: number = vToT(this.shown);
    if (tNow > 0.001) {
      ctx.beginPath();
      ctx.lineWidth = RING_W;
      ctx.lineCap = 'round';
      if (done) {
        ctx.strokeStyle = C_OK;
      } else {
        const grad: CanvasGradient = ctx.createLinearGradient(cx - r, cy + r * 0.5, cx + r, cy + r * 0.5);
        grad.addColorStop(0, '#4A8BF5');
        grad.addColorStop(0.6, '#0A59F7');
        grad.addColorStop(1, '#12B27A');
        ctx.strokeStyle = grad;
      }
      ctx.arc(cx, cy, r, tToRad(0), tToRad(tNow), false);
      ctx.stroke();
    }

    // ---- 4. 峰值刻线（橙色短弧，方便看「刚才最高到哪」） ----
    if (this.peakV > this.shown + 1) {
      const tp: number = vToT(this.peakV);
      ctx.beginPath();
      ctx.lineWidth = 2;
      ctx.lineCap = 'round';
      ctx.strokeStyle = '#F0A020';
      ctx.arc(cx, cy, r - RING_W / 2 - 4, tToRad(tp) - 0.012, tToRad(tp) + 0.012, false);
      ctx.stroke();
    }

    // ---- 5. 指针 ----
    const na: number = tToRad(tNow);
    ctx.beginPath();
    ctx.lineWidth = 4;
    ctx.lineCap = 'round';
    ctx.strokeStyle = COL_NEEDLE;
    ctx.moveTo(cx, cy);
    ctx.lineTo(cx + Math.cos(na) * (r - 15), cy + Math.sin(na) * (r - 15));
    ctx.stroke();

    // ---- 6. 中心圆盘（遮住指针内段，让针像从盘后伸出） ----
    const dialR: number = Math.min(r * 0.44, 58);
    ctx.beginPath();
    ctx.arc(cx, cy, dialR, 0, Math.PI * 2);
    ctx.fillStyle = COL_DIAL;
    ctx.fill();
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = COL_DIAL_EDGE;
    ctx.stroke();
  }

  // ================= 中心读数 =================

  /**
   * 读数直接读 @Prop value（响应式）：@Watch 回调与 build 的时序不保证，
   * 普通字段 target 不会驱动 UI，之前出现过「指针在动、数字停在 0.0」。
   * 数字按采样节奏（200ms）跳变，指针负责平滑缓动，两者各司其职。
   */
  private readText(): string {
    if (this.phase === SpeedPhase.IDLE) {
      return '0.0';
    }
    const v: number = this.value > 0 ? this.value : 0;
    return v >= 100 ? `${Math.round(v)}` : v.toFixed(1);
  }

  private readColor(): string {
    if (this.phase === SpeedPhase.DONE) {
      return C_OK;
    }
    if (this.phase === SpeedPhase.IDLE) {
      return C_TEXT2;
    }
    return C_TEXT;
  }

  private unitText(): string {
    return this.phase === SpeedPhase.LATENCY ? '' : 'Mbps';
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Canvas(this.ctx)
        .width('100%')
        .height(GAUGE_H)
        .onReady(() => {
          this.ready = true;
          this.target = this.value > 0 ? this.value : 0;
          this.peakV = this.peak > 0 ? this.peak : 0;
          this.shown = this.target;
          this.draw();
        })

      Column({ space: 0 }) {
        Text(this.readText())
          .fontSize(40)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.readColor())
          .maxLines(1)
        Text(this.unitText())
          .fontSize(10)
          .fontColor(C_TEXT2)
          .margin({ top: -1 })
      }
      .width('100%')
      .height(GAUGE_H)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ top: (CY - GAUGE_H / 2) * 2 })
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height(GAUGE_H)
  }
}
