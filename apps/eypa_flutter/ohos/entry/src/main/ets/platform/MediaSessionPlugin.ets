import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import image from '@ohos.multimedia.image';
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Integrates media playback with HarmonyOS system media pipeline (`AVSession`
 * Control Center / Lock Screen / Live Capsule + `AUDIO_PLAYBACK` continuous
 * background task) so audio/video playback stays alive across window overlays
 * and backgrounding.
 */
export default class MediaSessionPlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;
  private attached: boolean = false;
  private operations: Promise<void> = Promise.resolve();
  private generation: number = 0;
  private session: avSession.AVSession | null = null;
  private sessionInitPromise: Promise<avSession.AVSession | null> | null = null;
  private launchAgent: WantAgent | null = null;
  private currentPixelMap: image.PixelMap | null = null;
  private lastAssetId: string = '';
  private lastArtworkLength: number = -1;
  private hasPrevListener: boolean = false;
  private hasNextListener: boolean = false;
  private bgRunning: boolean = false;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'EypaMediaSessionPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.attached = true;
    this.channel = new MethodChannel(
      binding.getBinaryMessenger(),
      'cn.eqmemory.eypa/media_session'
    );
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.attached = false;
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.generation++;
    this.operations = this.operations.then(() => this.teardownSession()).catch(() => {});
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'updateMetadata' && call.method !== 'updatePlaybackState' &&
      call.method !== 'deactivate') {
      result.notImplemented();
      return;
    }
    // A slow artwork decode must not publish over the next track or recreate
    // a session after deactivation. Await all AVSession mutations in order.
    if (call.method === 'deactivate') {
      this.generation++;
    }
    const owner: number = this.generation;
    this.operations = this.operations.then(async () => {
      if (!this.attached) {
        return;
      }
      if (call.method === 'deactivate') {
        await this.teardownSession();
      } else if (owner === this.generation) {
        if (call.method === 'updateMetadata') {
          await this.handleUpdateMetadata(call);
        } else {
          await this.handleUpdatePlaybackState(call);
        }
      }
      if (this.attached) {
        result.success(null);
      }
    }).catch(() => {
      if (this.attached) {
        result.error('media_session', '系统媒体会话暂不可用', null);
      }
    });
  }

  private sendCommand(command: string): void {
    if (this.attached && this.channel !== null) {
      this.channel.invokeMethod('onCommand', command);
    }
  }

  private async ensureWantAgent(): Promise<WantAgent | null> {
    if (this.launchAgent !== null) {
      return this.launchAgent;
    }
    try {
      const bundleName: string =
        this.context.abilityInfo?.bundleName ?? 'com.eypa.app.flutterpreview';
      const abilityName: string =
        this.context.abilityInfo?.name ?? 'EntryAbility';
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: bundleName,
            abilityName: abilityName,
          },
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };
      this.launchAgent = await wantAgent.getWantAgent(info);
      return this.launchAgent;
    } catch (_) {
      return null;
    }
  }

  private async ensureSession(): Promise<avSession.AVSession | null> {
    if (this.session !== null) {
      return this.session;
    }
    if (this.sessionInitPromise !== null) {
      return this.sessionInitPromise;
    }
    this.sessionInitPromise = this.createSessionInternal();
    try {
      return await this.sessionInitPromise;
    } finally {
      this.sessionInitPromise = null;
    }
  }

  private async createSessionInternal(): Promise<avSession.AVSession | null> {
    let created: avSession.AVSession | null = null;
    try {
      created = await avSession.createAVSession(
        this.context,
        'EYPA',
        'audio'
      );
      const agent: WantAgent | null = await this.ensureWantAgent();
      if (agent !== null) {
        await created.setLaunchAbility(agent);
      }
      created.on('play', () => this.sendCommand('play'));
      created.on('pause', () => this.sendCommand('pause'));
      created.on('stop', () => this.sendCommand('stop'));
      created.on('seek', (timeMs: number) => {
        const clamped: number = Math.max(0, Math.round(timeMs));
        this.sendCommand(`seek:${clamped}`);
      });
      await created.activate();
      this.session = created;
      return created;
    } catch (_) {
      if (created !== null) {
        try { await created.destroy(); } catch (_) {}
      }
      return null;
    }
  }

  private async decodeArtwork(
    assetId: string,
    artwork: Uint8Array | null
  ): Promise<void> {
    if (artwork === null || artwork.byteLength === 0) {
      if (assetId !== this.lastAssetId) {
        await this.releaseArtwork();
      }
      return;
    }
    if (
      assetId === this.lastAssetId &&
      artwork.byteLength === this.lastArtworkLength &&
      this.currentPixelMap !== null
    ) {
      return;
    }
    let imgSource: image.ImageSource | null = null;
    try {
      const buf: ArrayBuffer = artwork.buffer.slice(
        artwork.byteOffset,
        artwork.byteOffset + artwork.byteLength
      );
      imgSource = image.createImageSource(buf);
      const nextMap: image.PixelMap = await imgSource.createPixelMap({
        desiredSize: { width: 512, height: 512 },
      });
      await this.releaseArtwork();
      this.currentPixelMap = nextMap;
      this.lastArtworkLength = artwork.byteLength;
    } catch (_) {
      // Keep playback session active even if cover decoding fails.
    } finally {
      if (imgSource !== null) {
        try {
          await imgSource.release();
        } catch (_) {}
      }
    }
  }

  private async releaseArtwork(): Promise<void> {
    const prev: image.PixelMap | null = this.currentPixelMap;
    this.currentPixelMap = null;
    this.lastArtworkLength = -1;
    if (prev !== null) {
      try {
        await prev.release();
      } catch (_) {}
    }
  }

  private async handleUpdateMetadata(call: MethodCall): Promise<void> {
    const session: avSession.AVSession | null = await this.ensureSession();
    if (session === null) throw new Error('AVSession unavailable');

    const rawAssetId = call.argument('assetId') as string | null;
    const assetId: string =
      rawAssetId && rawAssetId.length > 0 ? rawAssetId : 'eypa-media';
    const rawTitle = call.argument('title') as string | null;
    const title: string = rawTitle && rawTitle.length > 0 ? rawTitle : 'EYPA';
    const artist: string = (call.argument('artist') as string | null) ?? '';
    const album: string = (call.argument('album') as string | null) ?? '';
    const durationMs: number = Number(call.argument('durationMs') ?? 0);
    const lyric: string | null = call.argument('lyric') as string | null;
    const artwork: Uint8Array | null =
      call.argument('artwork') as Uint8Array | null;
    const canPrev: boolean = Boolean(call.argument('canSkipPrevious'));
    const canNext: boolean = Boolean(call.argument('canSkipNext'));

    await this.decodeArtwork(assetId, artwork);
    this.lastAssetId = assetId;

    if (canPrev && !this.hasPrevListener) {
      session.on('playPrevious', () => this.sendCommand('previous'));
      this.hasPrevListener = true;
    } else if (!canPrev && this.hasPrevListener) {
      session.off('playPrevious');
      this.hasPrevListener = false;
    }

    if (canNext && !this.hasNextListener) {
      session.on('playNext', () => this.sendCommand('next'));
      this.hasNextListener = true;
    } else if (!canNext && this.hasNextListener) {
      session.off('playNext');
      this.hasNextListener = false;
    }

    const metadata: avSession.AVMetadata = {
      assetId: assetId,
      title: title,
    };
    if (artist.length > 0) {
      metadata.artist = artist;
    }
    if (album.length > 0) {
      metadata.album = album;
    }
    if (durationMs > 0) {
      metadata.duration = Math.round(durationMs);
    }
    if (lyric !== null && lyric.length > 0) {
      metadata.lyric = lyric;
    }
    if (this.currentPixelMap !== null) {
      metadata.mediaImage = this.currentPixelMap;
    }
    if (canPrev) {
      metadata.previousAssetId = 'prev';
    }
    if (canNext) {
      metadata.nextAssetId = 'next';
    }
    await session.setAVMetadata(metadata);
  }

  private async handleUpdatePlaybackState(call: MethodCall): Promise<void> {
    const session: avSession.AVSession | null = await this.ensureSession();
    if (session === null) throw new Error('AVSession unavailable');

    const playing: boolean = Boolean(call.argument('playing'));
    const buffering: boolean = Boolean(call.argument('buffering'));
    const positionMs: number = Math.max(
      0,
      Math.round(Number(call.argument('positionMs') ?? 0))
    );
    const durationMs: number = Math.max(
      0,
      Math.round(Number(call.argument('durationMs') ?? 0))
    );

    await this.syncBackgroundTask(playing);

    const pbState: avSession.PlaybackState = playing
      ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
      : buffering
        ? avSession.PlaybackState.PLAYBACK_STATE_PREPARE
        : avSession.PlaybackState.PLAYBACK_STATE_PAUSE;

    const avState: avSession.AVPlaybackState = {
      state: pbState,
      speed: playing ? 1.0 : 0.0,
      position: {
        elapsedTime: positionMs,
        updateTime: Date.now(),
      },
    };
    if (durationMs > 0) {
      avState.duration = durationMs;
    }
    await session.setAVPlaybackState(avState);
  }

  private async syncBackgroundTask(shouldRun: boolean): Promise<void> {
    if (shouldRun && !this.bgRunning) {
      try {
        const agent: WantAgent | null = await this.ensureWantAgent();
        if (agent !== null) {
          await backgroundTaskManager.startBackgroundRunning(
            this.context,
            backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
            agent
          );
          this.bgRunning = true;
        }
      } catch (_) {
        // Already running or simulator environment without full background daemon.
      }
    } else if (!shouldRun && this.bgRunning) {
      this.bgRunning = false;
      try {
        await backgroundTaskManager.stopBackgroundRunning(this.context);
      } catch (_) {}
    }
  }

  private async teardownSession(): Promise<void> {
    await this.syncBackgroundTask(false);
    const current: avSession.AVSession | null = this.session;
    this.session = null;
    this.hasPrevListener = false;
    this.hasNextListener = false;
    this.lastAssetId = '';
    if (current !== null) {
      try {
        current.off('play');
        current.off('pause');
        current.off('stop');
        current.off('seek');
        current.off('playPrevious');
        current.off('playNext');
      } catch (_) {}
      try {
        await current.deactivate();
      } catch (_) {}
      try {
        await current.destroy();
      } catch (_) {}
    }
    await this.releaseArtwork();
  }
}
