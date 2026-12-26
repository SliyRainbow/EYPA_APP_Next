import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Persists non-sensitive UI display preferences (theme mode, OLED black toggle,
 * and literature reader typography) in HarmonyOS application Preferences.
 */
export default class PreferencesPlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;
  private pending: Promise<void> = Promise.resolve();

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'EypaPreferencesPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(
      binding.getBinaryMessenger(),
      'cn.eqmemory.eypa/preferences',
    );
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.pending = this.pending.then(async () => {
      try {
        const store = await preferences.getPreferences(
          this.context,
          'eypa_ui_preferences',
        );
        if (call.method === 'read') {
          const raw = await store.get('ui_settings_v1', '');
          const text = typeof raw === 'string' ? raw : '';
          result.success(text.length > 0 ? text : null);
        } else if (call.method === 'write') {
          const json = call.argument('json') as string;
          if (typeof json !== 'string' || json.length > 16384) {
            result.error('preferences', '偏好数据无效', null);
            return;
          }
          await store.put('ui_settings_v1', json);
          await store.flush();
          result.success(null);
        } else {
          result.notImplemented();
        }
      } catch (_error) {
        result.error('preferences', '偏好存储暂不可用', null);
      }
    });
  }
}
