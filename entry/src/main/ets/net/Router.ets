import { AirBoardHttpRequest } from './HttpRequest';
import { AirBoardHttpResponse } from './HttpResponse';
import { AirBoardStaticAssets } from './StaticAssets';
import { AirBoardConstants } from '../common/Constants';

const FALLBACK_INDEX_HTML: string = '<!DOCTYPE html><html><head><meta charset="utf-8">' +
  '<title>AirBoard</title></head><body><h1>Hello AirBoard</h1></body></html>';

export interface AirBoardFrameProvider {
  getLatestFrame(): Uint8Array | null;
  buildStatusPayload(): string;
  notifyFrameRequested(): void;
}

export interface AirBoardRequestHandler {
  handle(request: AirBoardHttpRequest): Promise<AirBoardHttpResponse>;
}

export class AirBoardRouter implements AirBoardRequestHandler {
  private assets: AirBoardStaticAssets;
  private frameProvider: AirBoardFrameProvider | null = null;

  constructor(assets: AirBoardStaticAssets) {
    this.assets = assets;
  }

  setFrameProvider(provider: AirBoardFrameProvider): void {
    this.frameProvider = provider;
  }

  async handle(request: AirBoardHttpRequest): Promise<AirBoardHttpResponse> {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return AirBoardHttpResponse.text(405, 'Method Not Allowed', 'Only GET is supported');
    }
    const path: string = request.path;
    if (path === AirBoardConstants.ROUTE_INDEX || path === AirBoardConstants.ROUTE_INDEX_HTML) {
      return await this.serveIndexHtml();
    }
    if (path === AirBoardConstants.ROUTE_PLACEHOLDER) {
      const placeholder: Uint8Array | null = await this.assets.getPlaceholderBytes();
      if (placeholder === null) {
        return AirBoardHttpResponse.text(404, 'Not Found', 'Placeholder image is missing');
      }
      return AirBoardHttpResponse.jpeg(200, 'OK', placeholder);
    }
    if (path === AirBoardConstants.ROUTE_FRAME) {
      return this.serveFrame();
    }
    if (path === AirBoardConstants.ROUTE_STATUS) {
      return this.serveStatus();
    }
    return AirBoardHttpResponse.text(404, 'Not Found', 'Not Found');
  }

  private async serveIndexHtml(): Promise<AirBoardHttpResponse> {
    const html: Uint8Array | null = await this.assets.getIndexHtmlBytes();
    if (html === null) {
      return AirBoardHttpResponse.html(200, 'OK', FALLBACK_INDEX_HTML);
    }
    return new AirBoardHttpResponse(200, 'OK', 'text/html; charset=utf-8', html, 'no-store');
  }

  private serveFrame(): AirBoardHttpResponse {
    const provider: AirBoardFrameProvider | null = this.frameProvider;
    if (provider === null) {
      return AirBoardHttpResponse.text(503, 'Service Unavailable', 'Sharing is not running');
    }
    provider.notifyFrameRequested();
    const frame: Uint8Array | null = provider.getLatestFrame();
    if (frame === null) {
      return AirBoardHttpResponse.text(503, 'Service Unavailable', 'No frame available yet');
    }
    return AirBoardHttpResponse.jpeg(200, 'OK', frame);
  }

  private serveStatus(): AirBoardHttpResponse {
    const provider: AirBoardFrameProvider | null = this.frameProvider;
    if (provider === null) {
      return AirBoardHttpResponse.json(200, 'OK', '{"running":false,"frames":0}');
    }
    provider.notifyFrameRequested();
    return AirBoardHttpResponse.json(200, 'OK', provider.buildStatusPayload());
  }
}
