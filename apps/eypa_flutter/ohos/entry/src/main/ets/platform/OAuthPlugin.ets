import { common, Want } from '@kit.AbilityKit';
import { FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler,
  MethodChannel, MethodResult } from '@ohos/flutter_ohos';

/**
 * Launches the HarmonyOS system browser for OAuth 2.0 PKCE authorization and
 * forwards custom-scheme callback Wants (`eypa://`) to Dart.
 */
export default class OAuthPlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;
  private pendingCallback: string | null = null;
  private listening: boolean = false;
  private attached: boolean = false;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'EypaOAuthPlugin';
  }

  private scheme(): string {
    return 'eypa';
  }

  private redirectUri(): string {
    return `${this.scheme()}://oauth/callback`;
  }

  private paymentReturnUri(): string {
    return `${this.scheme()}://payment/return`;
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.attached = true;
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'cn.eqmemory.eypa/oauth');
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.attached = false;
    this.listening = false;
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  acceptUri(uri: string | undefined): void {
    if (!uri || uri.length > 4096 || /[\x00-\x20\x7f#]/.test(uri)) {
      return;
    }
    const oauthPrefix: string = this.redirectUri();
    const paymentPrefix: string = this.paymentReturnUri();
    const matchesOAuth: boolean = uri === oauthPrefix || uri.startsWith(`${oauthPrefix}?`);
    const matchesPayment: boolean = uri === paymentPrefix || uri.startsWith(`${paymentPrefix}?`);
    if (!matchesOAuth && !matchesPayment) {
      return;
    }
    if (this.attached && this.listening && this.channel !== null) {
      this.channel.invokeMethod('onCallback', uri);
    } else {
      this.pendingCallback = uri;
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'callbackUri') {
      result.success(this.redirectUri());
      return;
    }
    if (call.method === 'consumeInitialCallback') {
      this.listening = true;
      const initial: string | null = this.pendingCallback;
      this.pendingCallback = null;
      result.success(initial);
      return;
    }
    if (call.method === 'openBrowser') {
      this.openBrowser(call, result);
      return;
    }
    result.notImplemented();
  }

  private async openBrowser(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const link = call.argument('url') as string;
      if (!link || link.length > 4096 || /[\x00-\x20\x7f#]/.test(link) ||
        !/^https:\/\/[^/?#@\s]+(?:[/?]|$)/.test(link)) {
        throw new Error('Invalid OAuth URL');
      }
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: link
      };
      await this.context.startAbility(want);
      if (this.attached) {
        result.success(null);
      }
    } catch (error) {
      if (this.attached) {
        result.error('oauth_browser', '未找到可用的系统浏览器', null);
      }
    }
  }
}
