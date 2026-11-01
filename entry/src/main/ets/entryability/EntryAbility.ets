import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { StressEngine } from '../service/StressEngine';

const DOMAIN: number = 0x0000;
const TAG: string = 'TrafficStress';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // 入口是三页签主框架（首页 / 工具箱 / 我的），压测/测速等内容都在 Main 里挂载
    windowStage.loadContent('pages/Main', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  /**
   * 切后台保护：鸿蒙对后台管控严格，普通应用后台持续跑网络容易被系统冻结，
   * 因此切后台时自动暂停压测（暂停会冻结计数，回前台可手动继续）。
   * 如确需后台持续运行，应按规范申请 continuousTask 长时任务，本工具默认不申请。
   */
  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground, auto pause stress task');
    StressEngine.shared().pauseByBackground();
  }
}
