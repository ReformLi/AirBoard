import { resourceManager } from '@kit.LocalizationKit';
import { AirBoardConstants } from '../common/Constants';
import { AirBoardLogger } from '../common/Logger';

export class AirBoardStaticAssets {
  private manager: resourceManager.ResourceManager | null = null;
  private indexHtml: Uint8Array | null = null;
  private placeholderJpeg: Uint8Array | null = null;

  setResourceManager(manager: resourceManager.ResourceManager): void {
    this.manager = manager;
  }

  isReady(): boolean {
    return this.manager !== null;
  }

  async getIndexHtmlBytes(): Promise<Uint8Array | null> {
    if (this.indexHtml !== null) {
      return this.indexHtml;
    }
    const content: Uint8Array | null = await this.loadRawFile(AirBoardConstants.RAW_INDEX_HTML);
    if (content !== null) {
      this.indexHtml = content;
    }
    return content;
  }

  async getPlaceholderBytes(): Promise<Uint8Array | null> {
    if (this.placeholderJpeg !== null) {
      return this.placeholderJpeg;
    }
    const content: Uint8Array | null = await this.loadRawFile(AirBoardConstants.RAW_PLACEHOLDER_JPEG);
    if (content !== null) {
      this.placeholderJpeg = content;
    }
    return content;
  }

  private async loadRawFile(path: string): Promise<Uint8Array | null> {
    const manager: resourceManager.ResourceManager | null = this.manager;
    if (manager === null) {
      AirBoardLogger.warn('resource manager is not ready');
      return null;
    }
    try {
      const content: Uint8Array = await manager.getRawFileContent(path);
      return content;
    } catch (error) {
      AirBoardLogger.error(`failed to load rawfile: ${path}`);
      return null;
    }
  }
}
