import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler,
  MethodChannel, MethodResult } from '@ohos/flutter_ohos';

/** Short session tokens are persisted in the platform's encrypted Asset Store.
 * No plaintext Preferences fallback. This adapter requires DevEco/device tests.
 */
export default class CredentialStorePlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private alias: Uint8Array = new util.TextEncoder().encodeInto('eypa.session.v1');
  private pending: Promise<void> = Promise.resolve();

  getUniqueClassName(): string { return 'EypaCredentialStorePlugin'; }
  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'cn.eqmemory.eypa/credentials');
    this.channel.setMethodCallHandler(this);
  }
  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }
  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.pending = this.pending.then(async () => {
      try {
        if (call.method === 'read') { result.success(await this.read()); }
        else if (call.method === 'write') {
          const token = call.argument('token') as string;
          if (!this.validToken(token)) { result.error('secure_storage', '无效的凭据', null); return; }
          await this.write(token); result.success(null);
        } else if (call.method === 'clear') { await this.clear(); result.success(null); }
        else { result.notImplemented(); }
      } catch (error) { result.error('secure_storage', '安全存储不可用', null); }
    });
  }
  private query(): asset.AssetMap {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.alias);
    return query;
  }
  private async read(): Promise<string | null> {
    const query = this.query();
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const values = await asset.query(query);
      if (values.length === 0) { return null; }
      const bytes = values[0].get(asset.Tag.SECRET) as Uint8Array;
      const token = util.TextDecoder.create('utf-8').decodeToString(bytes);
      if (!this.validToken(token)) { throw new Error('Invalid stored credential'); }
      return token;
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) { return null; }
      throw new Error('Secure storage unavailable');
    }
  }
  private async write(token: string): Promise<void> {
    const updates: asset.AssetMap = new Map();
    updates.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(token));
    try { await asset.update(this.query(), updates); }
    catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) { throw new Error('Secure storage unavailable'); }
      const attributes = this.query();
      attributes.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(token));
      attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      await asset.add(attributes);
    }
  }
  private async clear(): Promise<void> {
    try { await asset.remove(this.query()); }
    catch (error) { if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) { throw new Error('Secure storage unavailable'); } }
  }
  private validToken(token: string): boolean {
    return typeof token === 'string' && token.length > 0 && token.length <= 4096 && !/[\x00-\x1f\x7f]/.test(token);
  }
}
