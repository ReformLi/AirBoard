import { util } from '@kit.ArkTS';

export class AirBoardHttpResponse {
  status: number = 200;
  reason: string = 'OK';
  contentType: string = 'text/plain; charset=utf-8';
  body: Uint8Array = new Uint8Array(0);
  cacheControl: string = 'no-store';

  constructor(status: number, reason: string, contentType: string, body: Uint8Array, cacheControl: string) {
    this.status = status;
    this.reason = reason;
    this.contentType = contentType;
    this.body = body;
    this.cacheControl = cacheControl;
  }

  static text(status: number, reason: string, text: string): AirBoardHttpResponse {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const body: Uint8Array = encoder.encodeInto(text);
    return new AirBoardHttpResponse(status, reason, 'text/plain; charset=utf-8', body, 'no-store');
  }

  static html(status: number, reason: string, html: string): AirBoardHttpResponse {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const body: Uint8Array = encoder.encodeInto(html);
    return new AirBoardHttpResponse(status, reason, 'text/html; charset=utf-8', body, 'no-store');
  }

  static json(status: number, reason: string, payload: string): AirBoardHttpResponse {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const body: Uint8Array = encoder.encodeInto(payload);
    return new AirBoardHttpResponse(status, reason, 'application/json; charset=utf-8', body, 'no-store');
  }

  static jpeg(status: number, reason: string, payload: Uint8Array): AirBoardHttpResponse {
    return new AirBoardHttpResponse(status, reason, 'image/jpeg', payload, 'no-store');
  }

  toArrayBuffer(): ArrayBuffer {
    const encoder: util.TextEncoder = new util.TextEncoder();
    let header: string = `HTTP/1.1 ${this.status} ${this.reason}\r\n`;
    header += `Content-Type: ${this.contentType}\r\n`;
    header += `Content-Length: ${this.body.length}\r\n`;
    header += `Cache-Control: ${this.cacheControl}\r\n`;
    header += 'Connection: close\r\n';
    header += '\r\n';
    const headerBytes: Uint8Array = encoder.encodeInto(header);
    const merged: Uint8Array = new Uint8Array(headerBytes.length + this.body.length);
    merged.set(headerBytes, 0);
    merged.set(this.body, headerBytes.length);
    const output: ArrayBuffer = new ArrayBuffer(merged.length);
    new Uint8Array(output).set(merged);
    return output;
  }
}
