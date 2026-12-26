import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler,
  MethodChannel, MethodResult } from '@ohos/flutter_ohos';

/** The user selects a document; only bounded chunks cross the platform channel. */
export default class FileStorePlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;
  private pending: Promise<void> = Promise.resolve();
  private file: fileIo.File | null = null;
  private uri: string = '';
  private id: string = '';
  private attached: boolean = false;
  constructor(context: common.UIAbilityContext) { this.context = context; }
  getUniqueClassName(): string { return 'EypaFileStorePlugin'; }
  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.attached = true;
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'cn.eqmemory.eypa/files');
    this.channel.setMethodCallHandler(this);
  }
  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.attached = false;
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.pending = this.pending.then(async () => {
      try { await this.close(true); } catch (error) { /* Engine is already detached. */ }
    });
  }
  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.pending = this.pending.then(async () => {
      try {
        if (!this.attached) { throw new Error('Detached'); }
        if (call.method === 'create') {
          if (this.file !== null) { throw new Error('A document is already open'); }
          const name = call.argument('name') as string;
          if (!name || name.length > 180 || /[/\\\x00-\x1f]/.test(name)) { throw new Error('Invalid name'); }
          const options = new picker.DocumentSaveOptions();
          options.newFileNames = [name];
          const uris = await new picker.DocumentViewPicker(this.context).save(options);
          if (uris.length === 0) { result.success(null); return; }
          this.uri = uris[0];
          this.file = await fileIo.open(this.uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
          this.id = util.generateRandomUUID(true);
          if (!this.attached) { await this.close(true); return; }
          result.success(this.id);
        } else if (call.method === 'write') {
          this.check(call);
          const bytes = call.argument('bytes') as Uint8Array;
          if (!bytes || bytes.byteLength > 65536) { throw new Error('Invalid chunk'); }
          let position: number = 0;
          while (position < bytes.byteLength) {
            const content: ArrayBuffer = bytes.slice(position).buffer as ArrayBuffer;
            const written = await fileIo.write(this.file!.fd, content);
            if (written <= 0) { throw new Error('Incomplete write'); }
            position += written;
          }
          result.success(null);
        } else if (call.method === 'finish' || call.method === 'abort') {
          if (call.method === 'finish' || this.file !== null) { this.check(call); }
          await this.close(call.method === 'abort');
          result.success(null);
        } else { result.notImplemented(); }
      } catch (error) { result.error('file_store', '无法保存所选文件', null); }
    });
  }
  private check(call: MethodCall): void {
    if (this.file === null || call.argument('id') !== this.id) { throw new Error('Unknown document'); }
  }
  private async close(remove: boolean): Promise<void> {
    const file = this.file;
    const uri = this.uri;
    if (file === null) { return; }
    if (remove) {
      this.file = null; this.id = ''; this.uri = '';
      try { await fileIo.close(file.fd); } finally { await fileIo.unlink(uri); }
    } else {
      await fileIo.close(file.fd);
      this.file = null; this.id = ''; this.uri = '';
    }
  }
}
