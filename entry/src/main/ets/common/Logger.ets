import { hilog } from '@kit.PerformanceAnalysisKit';

const AIRBOARD_LOG_DOMAIN: number = 0xA1B0;
const AIRBOARD_LOG_TAG: string = 'AirBoard';

export class AirBoardLogger {
  static info(message: string): void {
    hilog.info(AIRBOARD_LOG_DOMAIN, AIRBOARD_LOG_TAG, '%{public}s', message);
  }

  static warn(message: string): void {
    hilog.warn(AIRBOARD_LOG_DOMAIN, AIRBOARD_LOG_TAG, '%{public}s', message);
  }

  static error(message: string): void {
    hilog.error(AIRBOARD_LOG_DOMAIN, AIRBOARD_LOG_TAG, '%{public}s', message);
  }
}
