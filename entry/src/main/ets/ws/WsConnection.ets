import { socket } from '@kit.NetworkKit';
import { AirBoardBytes } from '../common/BytesUtil';
import { AirBoardLogger } from '../common/Logger';
import {
  AirBoardWsFrame,
  AirBoardWsFrameCodec,
  AirBoardWsFrameResult,
  AirBoardWsFrameState,
  AirBoardWsOpcode
} from './WsFrame';

const MAX_WS_MESSAGE_BYTES: number = 65536;
const WS_CLOSE_PROTOCOL_ERROR: number = 1002;
const WS_CLOSE_UNSUPPORTED_DATA: number = 1003;
const WS_CLOSE_TOO_LARGE: number = 1009;
const WS_CLOSE_ABNORMAL: number = 1006;
const WS_CLOSE_NO_STATUS: number = 1005;
const WS_CLOSE_FALLBACK: number = 1000;
const WS_SOCKET_CLOSE_DELAY_MS: number = 120;

export interface AirBoardWsConnectionListener {
  onText(connection: AirBoardWsConnection, text: string): void;

  onClosed(connection: AirBoardWsConnection, code: number): void;
}

export class AirBoardWsConnection {
  readonly id: string;
  ready: boolean = false;
  private connection: socket.TCPSocketConnection;
  private listener: AirBoardWsConnectionListener | null = null;
  private buffer: Uint8Array = new Uint8Array(0);
  private open: boolean = true;
  private closeNotified: boolean = false;

  constructor(connection: socket.TCPSocketConnection, id: string) {
    this.connection = connection;
    this.id = id;
  }

  setListener(listener: AirBoardWsConnectionListener | null): void {
    this.listener = listener;
  }

  isOpen(): boolean {
    return this.open;
  }

  feed(bytes: Uint8Array): void {
    if (!this.open) {
      return;
    }
    this.buffer = AirBoardBytes.concat(this.buffer, bytes);
    let parsing: boolean = true;
    while (parsing && this.open) {
      const result: AirBoardWsFrameResult = AirBoardWsFrameCodec.parse(this.buffer, MAX_WS_MESSAGE_BYTES);
      if (result.state === AirBoardWsFrameState.NEED_MORE) {
        parsing = false;
        break;
      }
      if (result.state === AirBoardWsFrameState.UNMASKED) {
        AirBoardLogger.warn('ws client frame is not masked, closing');
        this.close(WS_CLOSE_PROTOCOL_ERROR, 'client frames must be masked');
        parsing = false;
        break;
      }
      if (result.state === AirBoardWsFrameState.TOO_LARGE) {
        AirBoardLogger.warn('ws message exceeds limit, closing');
        this.close(WS_CLOSE_TOO_LARGE, 'message too large');
        parsing = false;
        break;
      }
      const frame: AirBoardWsFrame | null = result.frame;
      if (frame === null) {
        parsing = false;
        break;
      }
      this.buffer = this.buffer.subarray(frame.consumed);
      this.handleFrame(frame);
    }
  }

  sendText(text: string): void {
    this.send(AirBoardWsFrameCodec.encodeText(text));
  }

  notifySocketClosed(): void {
    this.open = false;
    this.notifyClosed(WS_CLOSE_ABNORMAL);
  }

  close(code: number, reason: string): void {
    if (!this.open) {
      return;
    }
    this.send(AirBoardWsFrameCodec.encodeClose(code, reason));
    this.open = false;
    this.notifyClosed(code);
    this.closeSocketLater();
  }

  private handleFrame(frame: AirBoardWsFrame): void {
    if (frame.opcode === AirBoardWsOpcode.TEXT) {
      if (!frame.fin) {
        this.close(WS_CLOSE_UNSUPPORTED_DATA, 'fragmented frames are not supported');
        return;
      }
      const text: string = AirBoardWsFrameCodec.decodeText(frame.payload);
      const listener: AirBoardWsConnectionListener | null = this.listener;
      if (listener !== null && text.length > 0) {
        listener.onText(this, text);
      }
      return;
    }
    if (frame.opcode === AirBoardWsOpcode.CONTINUATION) {
      this.close(WS_CLOSE_UNSUPPORTED_DATA, 'fragmented frames are not supported');
      return;
    }
    if (frame.opcode === AirBoardWsOpcode.BINARY) {
      this.close(WS_CLOSE_UNSUPPORTED_DATA, 'binary frames are not supported');
      return;
    }
    if (frame.opcode === AirBoardWsOpcode.PING) {
      this.send(AirBoardWsFrameCodec.encodePong(frame.payload));
      return;
    }
    if (frame.opcode === AirBoardWsOpcode.PONG) {
      return;
    }
    if (frame.opcode === AirBoardWsOpcode.CLOSE) {
      const code: number = AirBoardWsFrameCodec.readCloseCode(frame.payload);
      const echoCode: number = (code === WS_CLOSE_NO_STATUS || code === WS_CLOSE_ABNORMAL) ?
        WS_CLOSE_FALLBACK : code;
      this.send(AirBoardWsFrameCodec.encodeClose(echoCode, ''));
      this.open = false;
      this.notifyClosed(code);
      this.closeSocketLater();
    }
  }

  private closeSocketLater(): void {
    setTimeout(() => {
      try {
        this.connection.close();
      } catch (error) {
        AirBoardLogger.warn('failed to close ws socket');
      }
    }, WS_SOCKET_CLOSE_DELAY_MS);
  }

  private send(frame: ArrayBuffer): void {
    if (!this.open) {
      return;
    }
    this.connection.send({ data: frame })
      .catch(() => {
        AirBoardLogger.warn(`failed to send ws frame to ${this.id}`);
      });
  }

  private notifyClosed(code: number): void {
    if (this.closeNotified) {
      return;
    }
    this.closeNotified = true;
    const listener: AirBoardWsConnectionListener | null = this.listener;
    if (listener !== null) {
      listener.onClosed(this, code);
    }
  }
}
