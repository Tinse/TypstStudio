import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { offeredName } from '../model/FileAccess';

export default class EntryAbility extends UIAbility {
  private receive(want: Want): void {
    if (want.action === 'ohos.want.action.viewData' && want.uri && offeredName(want.uri)) {
      // Surface a local import action. Never compile unsolicited input.
      AppStorage.setOrCreate('studio.offered', want.uri);
    }
  }

  onCreate(want: Want, _params: AbilityConstant.LaunchParam): void {
    this.receive(want);
  }

  onNewWant(want: Want, _params: AbilityConstant.LaunchParam): void {
    this.receive(want);
  }

  onMemoryLevel(_level: AbilityConstant.MemoryLevel): void {
    this.context.eventHub.emit('studio.trim');
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index').catch((error: Error) => {
      console.error('Cannot open editor', error.message);
    });
  }
}
