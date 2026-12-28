
import { common } from '@kit.AbilityKit';
import { FlutterPage } from '@ohos/flutter_ohos'

let storage = LocalStorage.getShared()
const EVENT_BACK_PRESS = 'EVENT_BACK_PRESS'

@Entry(storage)
@Component
struct Index {
  @LocalStorageLink('viewId') viewId: string = "";

  build() {
    Column() {
      FlutterPage({ viewId: this.viewId })
    }
  }

  onBackPress(): boolean {
    const context: common.Context | undefined = this.getUIContext().getHostContext()
    context?.eventHub.emit(EVENT_BACK_PRESS)
    return true
  }
}