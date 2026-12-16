import { image } from '@kit.ImageKit';
import { AirBoardConstants } from '../common/Constants';

const JPEG_MIME: string = 'image/jpeg';

export class AirBoardJpegEncoder {
  static async encode(pixelMap: image.PixelMap): Promise<Uint8Array> {
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      const option: image.PackingOption = {
        format: JPEG_MIME,
        quality: AirBoardConstants.DEFAULT_FRAME_QUALITY
      };
      const packed: ArrayBuffer = await packer.packToData(pixelMap, option);
      return new Uint8Array(packed);
    } finally {
      await packer.release();
    }
  }
}
