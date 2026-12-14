import { util } from '@kit.ArkTS';

export enum AirBoardWsOpcode {
  CONTINUATION = 0x0,
  TEXT = 0x1,
  BINARY = 0x2,
  CLOSE = 0x8,
  PING = 0x9,
  PONG = 0xA
}

export enum AirBoardWsFrameState {
  NEED_MORE = 0,
  READY = 1,
  UNMASKED = 2,
  TOO_LARGE = 3
}

export class AirBoardWsFrame {
  fin: boolean = false;
  opcode: number = AirBoardWsOpcode.TEXT;
  payload: Uint8Array = new Uint8Array(0);
  consumed: number = 0;
}

export class AirBoardWsFrameResult {
  state: AirBoardWsFrameState = AirBoardWsFrameState.NEED_MORE;
  frame: AirBoardWsFrame | null = null;
}

const MASK_BIT: number = 0x80;
const FIN_BIT: number = 0x80;

export class AirBoardWsFrameCodec {
  static parse(buffer: Uint8Array, maxPayload: number): AirBoardWsFrameResult {
    const result: AirBoardWsFrameResult = new AirBoardWsFrameResult();
    if (buffer.length < 2) {
      return result;
    }
    const first: number = buffer[0];
    const second: number = buffer[1];
    const fin: boolean = (first & FIN_BIT) !== 0;
    const opcode: number = first & 0x0F;
    const masked: boolean = (second & MASK_BIT) !== 0;
    let headerLength: number = 2;
    let payloadLength: number = second & 0x7F;

    if (payloadLength === 126) {
      headerLength = 4;
      if (buffer.length < headerLength) {
        return result;
      }
      payloadLength = (buffer[2] << 8) | buffer[3];
    } else if (payloadLength === 127) {
      headerLength = 10;
      if (buffer.length < headerLength) {
        return result;
      }
      const high: number = ((buffer[2] << 24) | (buffer[3] << 16) | (buffer[4] << 8) | buffer[5]) >>> 0;
      const low: number = ((buffer[6] << 24) | (buffer[7] << 16) | (buffer[8] << 8) | buffer[9]) >>> 0;
      if (high !== 0) {
        result.state = AirBoardWsFrameState.TOO_LARGE;
        return result;
      }
      payloadLength = low;
    }

    if (payloadLength > maxPayload) {
      result.state = AirBoardWsFrameState.TOO_LARGE;
      return result;
    }
    if (!masked) {
      result.state = AirBoardWsFrameState.UNMASKED;
      return result;
    }
    const maskOffset: number = headerLength;
    const payloadOffset: number = maskOffset + 4;
    const totalLength: number = payloadOffset + payloadLength;
    if (buffer.length < totalLength) {
      return result;
    }

    const frame: AirBoardWsFrame = new AirBoardWsFrame();
    frame.fin = fin;
    frame.opcode = opcode;
    frame.consumed = totalLength;
    const payload: Uint8Array = new Uint8Array(payloadLength);
    for (let i = 0; i < payloadLength; i++) {
      payload[i] = buffer[payloadOffset + i] ^ buffer[maskOffset + (i % 4)];
    }
    frame.payload = payload;
    result.state = AirBoardWsFrameState.READY;
    result.frame = frame;
    return result;
  }

  static encodeFrame(opcode: number, payload: Uint8Array, fin: boolean): ArrayBuffer {
    const firstByte: number = (fin ? FIN_BIT : 0) | (opcode & 0x0F);
    let headerLength: number = 2;
    if (payload.length > 0xFFFF) {
      headerLength = 10;
    } else if (payload.length > 125) {
      headerLength = 4;
    }
    const frame: Uint8Array = new Uint8Array(headerLength + payload.length);
    frame[0] = firstByte;
    if (headerLength === 2) {
      frame[1] = payload.length;
    } else if (headerLength === 4) {
      frame[1] = 126;
      frame[2] = (payload.length >>> 8) & 0xFF;
      frame[3] = payload.length & 0xFF;
    } else {
      frame[1] = 127;
      frame[2] = 0;
      frame[3] = 0;
      frame[4] = 0;
      frame[5] = 0;
      frame[6] = (payload.length >>> 24) & 0xFF;
      frame[7] = (payload.length >>> 16) & 0xFF;
      frame[8] = (payload.length >>> 8) & 0xFF;
      frame[9] = payload.length & 0xFF;
    }
    frame.set(payload, headerLength);
    const output: ArrayBuffer = new ArrayBuffer(frame.length);
    new Uint8Array(output).set(frame);
    return output;
  }

  static encodeText(text: string): ArrayBuffer {
    if (text.length === 0) {
      return AirBoardWsFrameCodec.encodeFrame(AirBoardWsOpcode.TEXT, new Uint8Array(0), true);
    }
    const encoder: util.TextEncoder = new util.TextEncoder();
    return AirBoardWsFrameCodec.encodeFrame(AirBoardWsOpcode.TEXT, encoder.encodeInto(text), true);
  }

  static encodePong(payload: Uint8Array): ArrayBuffer {
    return AirBoardWsFrameCodec.encodeFrame(AirBoardWsOpcode.PONG, payload, true);
  }

  static encodeClose(code: number, reason: string): ArrayBuffer {
    let reasonBytes: Uint8Array = new Uint8Array(0);
    if (reason.length > 0) {
      const encoder: util.TextEncoder = new util.TextEncoder();
      reasonBytes = encoder.encodeInto(reason);
    }
    const payload: Uint8Array = new Uint8Array(2 + reasonBytes.length);
    payload[0] = (code >>> 8) & 0xFF;
    payload[1] = code & 0xFF;
    payload.set(reasonBytes, 2);
    return AirBoardWsFrameCodec.encodeFrame(AirBoardWsOpcode.CLOSE, payload, true);
  }

  static decodeText(payload: Uint8Array): string {
    try {
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      return decoder.decodeToString(payload);
    } catch (error) {
      return '';
    }
  }

  static readCloseCode(payload: Uint8Array): number {
    if (payload.length < 2) {
      return 1005;
    }
    return (payload[0] << 8) | payload[1];
  }
}
