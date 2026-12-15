import { socket } from '@kit.NetworkKit';
import { AirBoardHttpRequest } from '../net/HttpRequest';
import { AirBoardWsConnection } from './WsConnection';

export class AirBoardWsMessage {
  type: string = '';
  seq: number = 0;
  ts: number = 0;
  raw: string = '';
  payload: Object = new Object();
}

export interface AirBoardWsMessageListener {
  onWsMessage(connection: AirBoardWsConnection, message: AirBoardWsMessage): void;

  onWsClosed(connection: AirBoardWsConnection): void;
}

export interface AirBoardWsSessionInfo {
  getPairCode(): string;

  getSessionId(): string;

  isDrawAllowed(): boolean;

  getCanvasRevision(): number;

  buildStateSnapshot(): string;
}

export class AirBoardUpgradeResult {
  isUpgrade: boolean = false;
  session: AirBoardWsConnection | null = null;
}

export interface AirBoardUpgradeHandler {
  tryUpgrade(request: AirBoardHttpRequest, connection: socket.TCPSocketConnection,
    remainder: Uint8Array): AirBoardUpgradeResult;
}
