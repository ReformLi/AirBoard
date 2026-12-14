import { display } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import airboardCapture from 'libairboard_capture.so';
import { AirBoardFrameSource } from './FrameSource';
import { AirBoardConstants } from '../common/Constants';
import { AirBoardLogger } from '../common/Logger';

const JPEG_MIME: string = 'image/jpeg';

export class AirBoardScreenFrameSource implements AirBoardFrameSource {
  readonly name: string = 'screen-frame-source';
  private frameWidth: number = 0;
  private frameHeight: number = 0;
  private active: boolean = false;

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
    const options: image.InitializationOptions = {
      size: { width: this.frameWidth, height: this.frameHeight },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888
    };
    const pixelMap: image.PixelMap = await image.createPixelMap(rgba, options);
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      const packingOption: image.PackingOption = {
        format: JPEG_MIME,
        quality: AirBoardConstants.DEFAULT_FRAME_QUALITY
      };
      let packed: ArrayBuffer = new ArrayBuffer(0);
      try {
        packed = await packer.packToData(pixelMap, packingOption);
      } catch (error) {
        throw new Error('jpeg encoding failed');
      }
      return new Uint8Array(packed);
    } finally {
      await packer.release();
      await pixelMap.release();
    }
  }
}
