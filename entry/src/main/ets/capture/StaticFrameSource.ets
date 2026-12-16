import { image } from '@kit.ImageKit';
import { AirBoardFrameSource, AirBoardStrokeOverlay } from './FrameSource';
import { AirBoardJpegEncoder } from './JpegEncoder';
import { AirBoardStaticAssets } from '../net/StaticAssets';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardStroke } from '../protocol/DrawProtocol';
import { AirBoardAnnotationCompositor } from '../canvas/AnnotationCompositor';

export class AirBoardStaticFrameSource implements AirBoardFrameSource {
  readonly name: string = 'static-frame-source';
  private assets: AirBoardStaticAssets;
  private overlay: AirBoardStrokeOverlay | null = null;
  private compositor: AirBoardAnnotationCompositor | null = null;
  private frame: Uint8Array | null = null;
  private active: boolean = false;
  private basePixelMap: image.PixelMap | null = null;
  private annotatedFrame: Uint8Array | null = null;
  private annotatedToken: number = -1;

  constructor(assets: AirBoardStaticAssets, overlay: AirBoardStrokeOverlay | null) {
    this.assets = assets;
    this.overlay = overlay;
    if (overlay !== null) {
      this.compositor = new AirBoardAnnotationCompositor();
    }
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
    this.annotatedFrame = null;
    this.annotatedToken = -1;
    await this.releaseBasePixelMap();
  }

  async readFrame(): Promise<Uint8Array | null> {
    if (!this.active) {
      return null;
    }
    const overlay: AirBoardStrokeOverlay | null = this.overlay;
    const compositor: AirBoardAnnotationCompositor | null = this.compositor;
    if (overlay === null || compositor === null) {
      return this.frame;
    }
    const strokes: AirBoardStroke[] = overlay.getStrokes();
    if (strokes.length === 0) {
      return this.frame;
    }
    const token: number = overlay.getChangeToken();
    if (token === this.annotatedToken && this.annotatedFrame !== null) {
      return this.annotatedFrame;
    }
    const composed: Uint8Array | null = await this.composeAnnotatedFrame(strokes);
    if (composed === null) {
      return this.frame;
    }
    this.annotatedFrame = composed;
    this.annotatedToken = token;
    return composed;
  }

  isActive(): boolean {
    return this.active;
  }

  private async composeAnnotatedFrame(strokes: AirBoardStroke[]): Promise<Uint8Array | null> {
    const compositor: AirBoardAnnotationCompositor | null = this.compositor;
    if (compositor === null) {
      return null;
    }
    const base: image.PixelMap | null = await this.getBasePixelMap();
    if (base === null) {
      return null;
    }
    try {
      const info: image.ImageInfo = await base.getImageInfo();
      const width: number = info.size.width;
      const height: number = info.size.height;
      if (width <= 0 || height <= 0) {
        return null;
      }
      const composed: image.PixelMap | null =
        await compositor.compositePixelMap(base, strokes, width, height);
      if (composed === null) {
        return null;
      }
      try {
        return await AirBoardJpegEncoder.encode(composed);
      } finally {
        await composed.release();
      }
    } catch (error) {
      AirBoardLogger.warn('failed to composite annotations into placeholder frame');
      return null;
    }
  }

  private async getBasePixelMap(): Promise<image.PixelMap | null> {
    const cached: image.PixelMap | null = this.basePixelMap;
    if (cached !== null) {
      return cached;
    }
    const frame: Uint8Array | null = this.frame;
    if (frame === null) {
      return null;
    }
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(frame.length);
      new Uint8Array(buffer).set(frame);
      const source: image.ImageSource = image.createImageSource(buffer);
      try {
        const decoded: image.PixelMap = await source.createPixelMap();
        this.basePixelMap = decoded;
        return decoded;
      } finally {
        await source.release();
      }
    } catch (error) {
      AirBoardLogger.warn('failed to decode placeholder image');
      return null;
    }
  }

  private async releaseBasePixelMap(): Promise<void> {
    const base: image.PixelMap | null = this.basePixelMap;
    this.basePixelMap = null;
    if (base !== null) {
      try {
        await base.release();
      } catch (error) {
        AirBoardLogger.warn('failed to release placeholder pixel map');
      }
    }
  }
}
