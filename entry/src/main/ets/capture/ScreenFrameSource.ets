import { display } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import airboardCapture from 'libairboard_capture.so';
import { AirBoardFrameSource, AirBoardStrokeOverlay } from './FrameSource';
import { AirBoardJpegEncoder } from './JpegEncoder';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardStroke } from '../protocol/DrawProtocol';
import { AirBoardAnnotationCompositor } from '../canvas/AnnotationCompositor';

export class AirBoardScreenFrameSource implements AirBoardFrameSource {
  readonly name: string = 'screen-frame-source';
  private frameWidth: number = 0;
  private frameHeight: number = 0;
  private active: boolean = false;
  private overlay: AirBoardStrokeOverlay | null = null;
  private compositor: AirBoardAnnotationCompositor | null = null;

  constructor(overlay: AirBoardStrokeOverlay | null) {
    this.overlay = overlay;
    if (overlay !== null) {
      this.compositor = new AirBoardAnnotationCompositor();
    }
  }

  async start(): Promise<void> {
    if (this.active) {
      return;
    }
    let screenWidth: number = 0;
    let screenHeight: number = 0;
    try {
      const displayInfo: display.Display = display.getDefaultDisplaySync();
      screenWidth = displayInfo.width;
      screenHeight = displayInfo.height;
    } catch (error) {
      throw new Error('display info unavailable');
    }
    this.frameWidth = screenWidth;
    this.frameHeight = screenHeight;
    if (this.frameWidth <= 0 || this.frameHeight <= 0) {
      throw new Error('invalid display size');
    }
    const started: boolean = airboardCapture.startCapture(this.frameWidth, this.frameHeight);
    if (!started) {
      const errorCode: number = airboardCapture.getLastError();
      AirBoardLogger.error(`screen capture failed to start, error=${errorCode}`);
      throw new Error(`screen capture failed: ${errorCode}`);
    }
    this.active = true;
    AirBoardLogger.info(`screen capture started: ${this.frameWidth}x${this.frameHeight}`);
  }

  async stop(): Promise<void> {
    if (!this.active) {
      return;
    }
    airboardCapture.stopCapture();
    this.active = false;
    AirBoardLogger.info('screen capture stopped');
  }

  async readFrame(): Promise<Uint8Array | null> {
    if (!this.active) {
      return null;
    }
    const rgba: ArrayBuffer | null = airboardCapture.readFrame();
    if (rgba === null || rgba.byteLength === 0) {
      return null;
    }
    try {
      return await this.encodeJpeg(rgba);
    } catch (error) {
      AirBoardLogger.warn('failed to encode screen frame to jpeg');
      return null;
    }
  }

  isActive(): boolean {
    return this.active;
  }

  private async encodeJpeg(rgba: ArrayBuffer): Promise<Uint8Array> {
    const pixelMap: image.PixelMap = await this.createPixelMap(rgba);
    try {
      return await AirBoardJpegEncoder.encode(pixelMap);
    } finally {
      await pixelMap.release();
    }
  }

  private async createPixelMap(rgba: ArrayBuffer): Promise<image.PixelMap> {
    const overlay: AirBoardStrokeOverlay | null = this.overlay;
    const compositor: AirBoardAnnotationCompositor | null = this.compositor;
    if (overlay !== null && compositor !== null) {
      const strokes: AirBoardStroke[] = overlay.getStrokes();
      if (strokes.length > 0) {
        try {
          const composed: image.PixelMap | null =
            await compositor.compositeRgbaFrame(rgba, strokes, this.frameWidth, this.frameHeight);
          if (composed !== null) {
            return composed;
          }
        } catch (error) {
          AirBoardLogger.warn('failed to composite annotations into frame');
        }
      }
    }
    const options: image.InitializationOptions = {
      size: { width: this.frameWidth, height: this.frameHeight },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888
    };
    return await image.createPixelMap(rgba, options);
  }
}
