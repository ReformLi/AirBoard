import { image } from '@kit.ImageKit';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { AirBoardStroke } from '../protocol/DrawProtocol';
import { AirBoardAnnotationRenderer } from './AnnotationRenderer';
import { AirBoardLogger } from '../common/Logger';

const RGBA_BYTES_PER_PIXEL: number = 4;

export class AirBoardAnnotationCompositor {
  private width: number = 0;
  private height: number = 0;
  private layer: OffscreenCanvas | null = null;
  private layerContext: OffscreenCanvasRenderingContext2D | null = null;
  private output: OffscreenCanvas | null = null;
  private outputContext: OffscreenCanvasRenderingContext2D | null = null;

  isReady(): boolean {
    return this.layerContext !== null && this.outputContext !== null;
  }

  async compositeRgbaFrame(rgba: ArrayBuffer, strokes: AirBoardStroke[],
    width: number, height: number): Promise<image.PixelMap | null> {
    if (width <= 0 || height <= 0 || strokes.length === 0) {
      return null;
    }
    if (rgba.byteLength < width * height * RGBA_BYTES_PER_PIXEL) {
      AirBoardLogger.warn('frame buffer is smaller than expected, skip annotation compositing');
      return null;
    }
    const outputContext: OffscreenCanvasRenderingContext2D | null = this.ensureReady(width, height);
    if (outputContext === null) {
      return null;
    }
    const frameData: ImageData =
      new ImageData(width, height, new Uint8ClampedArray(rgba), LengthMetricsUnit.PX);
    outputContext.putImageData(frameData, 0, 0);
    return this.drawStrokes(strokes, width, height);
  }

  async compositePixelMap(base: image.PixelMap, strokes: AirBoardStroke[],
    width: number, height: number): Promise<image.PixelMap | null> {
    if (width <= 0 || height <= 0 || strokes.length === 0) {
      return null;
    }
    const outputContext: OffscreenCanvasRenderingContext2D | null = this.ensureReady(width, height);
    if (outputContext === null) {
      return null;
    }
    outputContext.drawImage(base, 0, 0, width, height);
    return this.drawStrokes(strokes, width, height);
  }

  private drawStrokes(strokes: AirBoardStroke[], width: number, height: number): image.PixelMap | null {
    const layer: OffscreenCanvas | null = this.layer;
    const layerContext: OffscreenCanvasRenderingContext2D | null = this.layerContext;
    const outputContext: OffscreenCanvasRenderingContext2D | null = this.outputContext;
    if (layer === null || layerContext === null || outputContext === null) {
      return null;
    }
    layerContext.clearRect(0, 0, width, height);
    AirBoardAnnotationRenderer.render(layerContext, strokes, width, height);
    const overlay: ImageBitmap = layer.transferToImageBitmap();
    try {
      outputContext.drawImage(overlay, 0, 0, width, height);
      return outputContext.getPixelMap(0, 0, width, height);
    } finally {
      overlay.close();
    }
  }

  private ensureReady(width: number, height: number): OffscreenCanvasRenderingContext2D | null {
    if (this.isReady() && this.width === width && this.height === height) {
      return this.outputContext;
    }
    try {
      const layer: OffscreenCanvas = new OffscreenCanvas(width, height, LengthMetricsUnit.PX);
      const output: OffscreenCanvas = new OffscreenCanvas(width, height, LengthMetricsUnit.PX);
      const layerContext: OffscreenCanvasRenderingContext2D =
        layer.getContext('2d', new RenderingContextSettings(true));
      const outputContext: OffscreenCanvasRenderingContext2D =
        output.getContext('2d', new RenderingContextSettings(true));
      this.layer = layer;
      this.layerContext = layerContext;
      this.output = output;
      this.outputContext = outputContext;
      this.width = width;
      this.height = height;
      return outputContext;
    } catch (error) {
      AirBoardLogger.warn('failed to create offscreen canvases for annotation compositing');
      this.layer = null;
      this.layerContext = null;
      this.output = null;
      this.outputContext = null;
      this.width = 0;
      this.height = 0;
      return null;
    }
  }
}
