import { AirBoardFrameSource } from './FrameSource';
import { AirBoardStaticAssets } from '../net/StaticAssets';
import { AirBoardLogger } from '../common/Logger';

export class AirBoardStaticFrameSource implements AirBoardFrameSource {
  readonly name: string = 'static-frame-source';
  private assets: AirBoardStaticAssets;
  private frame: Uint8Array | null = null;
  private active: boolean = false;

  constructor(assets: AirBoardStaticAssets) {
    this.assets = assets;
  }

  async start(): Promise<void> {
    if (this.active) {
      return;
    }
    const placeholder: Uint8Array | null = await this.assets.getPlaceholderBytes();
    if (placeholder === null) {
      AirBoardLogger.error('static frame source has no placeholder image');
      return;
    }
    this.frame = placeholder;
    this.active = true;
  }

  async stop(): Promise<void> {
    this.frame = null;
    this.active = false;
  }

  async readFrame(): Promise<Uint8Array | null> {
    return this.frame;
  }

  isActive(): boolean {
    return this.active;
  }
}
