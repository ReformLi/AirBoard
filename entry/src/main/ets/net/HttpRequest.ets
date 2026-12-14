import { util } from '@kit.ArkTS';
import { AirBoardBytes } from '../common/BytesUtil';
import { AirBoardConstants } from '../common/Constants';

const HEADER_END_CRLF: number[] = [13, 10, 13, 10];
const HEADER_END_LF: number[] = [10, 10];
const CHAR_CR: number = 13;

export enum AirBoardHttpParseState {
  INCOMPLETE = 0,
  COMPLETE = 1,
  MALFORMED = 2
}

export class AirBoardHttpRequest {
  method: string = '';
  target: string = '';
  path: string = '';
  query: string = '';
  version: string = '';
  headers: Map<string, string> = new Map<string, string>();

  getHeader(name: string): string {
    const value: string | undefined = this.headers.get(name.toLowerCase());
    return value === undefined ? '' : value;
  }

  static parse(buffer: Uint8Array): AirBoardHttpParseResult {
    const result: AirBoardHttpParseResult = new AirBoardHttpParseResult();
    if (buffer.length === 0) {
      result.state = AirBoardHttpParseState.INCOMPLETE;
      return result;
    }
    const crlfIndex: number = AirBoardBytes.indexOfSequence(buffer, HEADER_END_CRLF);
    const lfIndex: number = AirBoardBytes.indexOfSequence(buffer, HEADER_END_LF);
    let headerEndIndex: number = -1;
    let separatorLength: number = 0;
    if (crlfIndex >= 0 && (lfIndex < 0 || crlfIndex >= lfIndex)) {
      headerEndIndex = crlfIndex;
      separatorLength = HEADER_END_CRLF.length;
    } else if (lfIndex >= 0) {
      headerEndIndex = lfIndex;
      separatorLength = HEADER_END_LF.length;
    }
    if (headerEndIndex < 0) {
      if (buffer.length > AirBoardConstants.MAX_REQUEST_BYTES) {
        result.state = AirBoardHttpParseState.MALFORMED;
      } else {
        result.state = AirBoardHttpParseState.INCOMPLETE;
      }
      return result;
    }
    const headerBytes: Uint8Array = buffer.subarray(0, headerEndIndex + separatorLength);
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    const headerText: string = decoder.decodeToString(headerBytes);
    const request: AirBoardHttpRequest | null = AirBoardHttpRequest.parseHeaderText(headerText);
    if (request === null) {
      result.state = AirBoardHttpParseState.MALFORMED;
      return result;
    }
    result.state = AirBoardHttpParseState.COMPLETE;
    result.request = request;
    result.consumed = headerEndIndex + separatorLength;
    return result;
  }

  static parseHeaderText(headerText: string): AirBoardHttpRequest | null {
    const lines: string[] = headerText.split('\n');
    if (lines.length === 0) {
      return null;
    }
    const requestLine: string = AirBoardHttpRequest.stripCr(lines[0]);
    if (requestLine.length === 0) {
      return null;
    }
    const parts: string[] = requestLine.split(' ');
    if (parts.length < 3) {
      return null;
    }
    const request: AirBoardHttpRequest = new AirBoardHttpRequest();
    request.method = parts[0].toUpperCase();
    request.target = parts[1];
    request.version = parts[2];
    if (!request.version.startsWith('HTTP/')) {
      return null;
    }
    const queryIndex: number = request.target.indexOf('?');
    if (queryIndex >= 0) {
      request.path = request.target.substring(0, queryIndex);
      request.query = request.target.substring(queryIndex + 1);
    } else {
      request.path = request.target;
      request.query = '';
    }
    for (let i = 1; i < lines.length; i++) {
      const line: string = AirBoardHttpRequest.stripCr(lines[i]);
      if (line.length === 0) {
        continue;
      }
      const colonIndex: number = line.indexOf(':');
      if (colonIndex <= 0) {
        continue;
      }
      const name: string = line.substring(0, colonIndex).trim().toLowerCase();
      const value: string = line.substring(colonIndex + 1).trim();
      if (name.length > 0) {
        request.headers.set(name, value);
      }
    }
    return request;
  }

  private static stripCr(line: string): string {
    if (line.length > 0 && line.charCodeAt(line.length - 1) === CHAR_CR) {
      return line.substring(0, line.length - 1);
    }
    return line;
  }
}

export class AirBoardHttpParseResult {
  state: AirBoardHttpParseState = AirBoardHttpParseState.INCOMPLETE;
  request: AirBoardHttpRequest | null = null;
  consumed: number = 0;
}
