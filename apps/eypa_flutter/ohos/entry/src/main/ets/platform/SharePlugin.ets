import { common } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { window } from '@kit.ArkUI';
import { FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler,
  MethodChannel, MethodResult } from '@ohos/flutter_ohos';

/** Presents the system link share panel without media tickets or account data. */
export default class SharePlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;
  private controller: systemShare.ShareController | null = null;
  private opening: boolean = false;
  private attached: boolean = false;
  constructor(context: common.UIAbilityContext) { this.context = context; }
  getUniqueClassName(): string { return 'EypaSharePlugin'; }

  private onDismiss = (): void => {
    this.controller?.off('dismiss', this.onDismiss);
    this.controller = null;
  };

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.attached = true;
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'cn.eqmemory.eypa/sharing');
    this.channel.setMethodCallHandler(this);
  }
  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.attached = false;
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.onDismiss();
  }
  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'shareLink') { result.notImplemented(); return; }
    if (this.opening || this.controller !== null || !this.attached) {
      result.error('sharing', '系统分享暂不可用', null); return;
    }
    this.opening = true;
    this.share(call, result);
  }
  private async share(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const link = call.argument('url') as string;
      const title = call.argument('title') as string;
      if (!link || link.length > 8192 || /[\x00-\x20\x7f]/.test(link) ||
        !/^https:\/\/[^/?#@\s]+(?:[/?#]|$)/.test(link) || !title || title.length > 600) {
        throw new Error('Invalid share data');
      }
      const current = await window.getLastWindow(this.context);
      if (!this.attached) { return; }
      const bounds = current.getWindowProperties().windowRect;
      const data = new systemShare.SharedData({
        utd: uniformTypeDescriptor.UniformDataType.HYPERLINK,
        content: link,
        title: title
      });
      this.controller = new systemShare.ShareController(data);
      this.controller.on('dismiss', this.onDismiss);
      await this.controller.show(this.context, {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        anchor: { windowOffset: { x: bounds.width / 2, y: bounds.height / 2 } }
      });
      if (this.attached) { result.success(null); }
    } catch (error) {
      this.onDismiss();
      if (this.attached) { result.error('sharing', '系统分享暂不可用', null); }
    } finally {
      this.opening = false;
    }
  }
}
