import { AbilityConstant, Want } from '@kit.AbilityKit';
import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import CredentialStorePlugin from '../platform/CredentialStorePlugin';
import FileStorePlugin from '../platform/FileStorePlugin';
import ImagePickerPlugin from '../platform/ImagePickerPlugin';
import MediaSessionPlugin from '../platform/MediaSessionPlugin';
import OAuthPlugin from '../platform/OAuthPlugin';
import PreferencesPlugin from '../platform/PreferencesPlugin';
import SharePlugin from '../platform/SharePlugin';

export default class EntryAbility extends FlutterAbility {
  private oauthPlugin: OAuthPlugin | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onCreate(want, launchParam);
    this.oauthPlugin?.acceptUri(want.uri);
  }

  onNewWant(want: Want, launchParams: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParams);
    this.oauthPlugin?.acceptUri(want.uri);
  }

  configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine);
    GeneratedPluginRegistrant.registerWith(flutterEngine);
    flutterEngine.getPlugins()?.add(new CredentialStorePlugin());
    flutterEngine.getPlugins()?.add(new FileStorePlugin(this.context));
    flutterEngine.getPlugins()?.add(new SharePlugin(this.context));
    flutterEngine.getPlugins()?.add(new PreferencesPlugin(this.context));
    flutterEngine.getPlugins()?.add(new ImagePickerPlugin());
    flutterEngine.getPlugins()?.add(new MediaSessionPlugin(this.context));
    this.oauthPlugin = new OAuthPlugin(this.context);
    flutterEngine.getPlugins()?.add(this.oauthPlugin);
  }
}
