import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Permission-free HarmonyOS system photo picker (`PhotoViewPicker`) with
 * aspect-ratio center cropping (`1:1` avatar / `16:5` banner) and JPEG packing.
 */
export default class ImagePickerPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private busy: boolean = false;
  private attached: boolean = false;

  getUniqueClassName(): string {
    return 'EypaImagePickerPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.attached = true;
    this.channel = new MethodChannel(
      binding.getBinaryMessenger(),
      'cn.eqmemory.eypa/images',
    );
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.attached = false;
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'pickImage') {
      result.notImplemented();
      return;
    }
    if (this.busy) {
      result.error('image_picker', '已有图片选择正在进行', null);
      return;
    }
    const slotArg = call.argument('slot') as string;
    const slot = slotArg === 'banner'
      ? 'banner'
      : (slotArg === 'evidence' ? 'evidence' : 'avatar');
    this.busy = true;
    this.pickAndPack(slot)
      .then((bytes: Uint8Array | null) => {
        this.busy = false;
        if (this.attached) {
          result.success(bytes);
        }
      })
      .catch((_error: Error) => {
        this.busy = false;
        if (this.attached) {
          result.error('image_picker', '无法处理所选图片，请换一张重试', null);
        }
      });
  }

  private async pickAndPack(slot: string): Promise<Uint8Array | null> {
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 1;
    const picker = new photoAccessHelper.PhotoViewPicker();
    const selection = await picker.select(options);
    if (!selection.photoUris || selection.photoUris.length === 0) {
      return null;
    }

    let file: fileIo.File | null = null;
    let source: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      file = await fileIo.open(selection.photoUris[0], fileIo.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const info = await source.getImageInfo();
      const srcW = info.size.width;
      const srcH = info.size.height;
      if (srcW <= 0 || srcH <= 0) {
        throw new Error('Invalid image dimensions');
      }

      if (slot === 'evidence') {
        pixelMap = await source.createPixelMap({ editable: true });
        const longEdge = Math.max(srcW, srcH);
        if (longEdge > 2048) {
          const scaleRatio = 2048 / longEdge;
          await pixelMap.scale(scaleRatio, scaleRatio);
        }
      } else {
        const targetAspect = slot === 'banner' ? 16.0 / 5.0 : 1.0;
        const srcAspect = srcW / srcH;
        let cropW: number;
        let cropH: number;
        let cropX: number;
        let cropY: number;
        if (srcAspect > targetAspect) {
          cropH = srcH;
          cropW = Math.min(srcW, Math.max(1, Math.round(srcH * targetAspect)));
          cropX = Math.floor((srcW - cropW) / 2);
          cropY = 0;
        } else {
          cropW = srcW;
          cropH = Math.min(srcH, Math.max(1, Math.round(srcW / targetAspect)));
          cropX = 0;
          cropY = Math.floor((srcH - cropH) / 2);
        }

        const region: image.Region = {
          size: { width: cropW, height: cropH },
          x: cropX,
          y: cropY,
        };
        pixelMap = await source.createPixelMap({
          editable: true,
          desiredRegion: region,
        });

        const maxWidth = slot === 'banner' ? 1600 : 512;
        if (cropW > maxWidth) {
          const scaleRatio = maxWidth / cropW;
          await pixelMap.scale(scaleRatio, scaleRatio);
        }
      }

      packer = image.createImagePacker();
      const buffer = await packer.packToData(pixelMap, {
        format: 'image/jpeg',
        quality: 88,
      });
      return new Uint8Array(buffer);
    } finally {
      if (packer !== null) {
        try { await packer.release(); } catch (_e) {}
      }
      if (pixelMap !== null) {
        try { await pixelMap.release(); } catch (_e) {}
      }
      if (source !== null) {
        try { await source.release(); } catch (_e) {}
      }
      if (file !== null) {
        try { await fileIo.close(file.fd); } catch (_e) {}
      }
    }
  }
}
