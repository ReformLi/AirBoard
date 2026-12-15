import { util } from '@kit.ArkTS';
import { socket } from '@kit.NetworkKit';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardSha1 } from '../common/Sha1';
import { AirBoardHttpRequest } from '../net/HttpRequest';
import { AirBoardHttpResponse } from '../net/HttpResponse';
import { AirBoardWsConnection, AirBoardWsConnectionListener } from './WsConnection';
import {
  AirBoardUpgradeHandler,
  AirBoardUpgradeResult,
  AirBoardWsMessage,
  AirBoardWsMessageListener,
  AirBoardWsSessionInfo
} from './WsTypes';

const WS_PATH: string = '/ws';
const WS_ACCEPT_GUID: string = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
const MAX_WS_CONNECTIONS: number = 4;
const WS_HELLO_SEQ: number = 1;
const WS_CLOSE_GOING_AWAY: number = 1001;

interface AirBoardWsRawEnvelope {
  v?: number;
  type?: string;
  seq?: number;
  ts?: number;
  data?: Object;
}

export class AirBoardWsHub implements AirBoardUpgradeHandler, AirBoardWsConnectionListener {
  private sessionInfo: AirBoardWsSessionInfo | null = null;
  private messageListener: AirBoardWsMessageListener | null = null;
  private connections: AirBoardWsConnection[] = [];
  private connectionCounter: number = 0;

  setSessionInfo(info: AirBoardWsSessionInfo): void {
    this.sessionInfo = info;
  }

  setMessageListener(listener: AirBoardWsMessageListener | null): void {
    this.messageListener = listener;
  }

  getConnectionCount(): number {
    return this.connections.length;
  }

  tryUpgrade(request: AirBoardHttpRequest, connection: socket.TCPSocketConnection,
    remainder: Uint8Array): AirBoardUpgradeResult {
    const result: AirBoardUpgradeResult = new AirBoardUpgradeResult();
    if (request.path !== WS_PATH) {
      return result;
    }
    result.isUpgrade = true;
    const upgradeHeader: string = request.getHeader('upgrade').toLowerCase();
    const connectionHeader: string = request.getHeader('connection').toLowerCase();
    const clientKey: string = request.getHeader('sec-websocket-key');
    const version: string = request.getHeader('sec-websocket-version');
    if (upgradeHeader !== 'websocket' || connectionHeader.indexOf('upgrade') < 0 ||
      clientKey.length === 0 || version !== '13') {
      this.rejectHandshake(connection, 400, 'Bad Request', 'invalid websocket handshake');
      return result;
    }
    if (!this.isAuthorized(this.extractPairCode(request))) {
      AirBoardLogger.warn('ws handshake rejected: pairing code mismatch');
      this.rejectHandshake(connection, 401, 'Unauthorized', 'AUTH_FAILED');
      return result;
    }
    if (this.connections.length >= MAX_WS_CONNECTIONS) {
      AirBoardLogger.warn('ws handshake rejected: too many connections');
      this.rejectHandshake(connection, 503, 'Service Unavailable', 'RATE_LIMITED');
      return result;
    }

    this.connectionCounter++;
    const session: AirBoardWsConnection = new AirBoardWsConnection(connection, `client-${this.connectionCounter}`);
    session.setListener(this);
    this.connections.push(session);

    const acceptKey: string = this.buildAcceptKey(clientKey);
    let handshake: string = 'HTTP/1.1 101 Switching Protocols\r\n';
    handshake += 'Upgrade: websocket\r\n';
    handshake += 'Connection: Upgrade\r\n';
    handshake += `Sec-WebSocket-Accept: ${acceptKey}\r\n`;
    handshake += '\r\n';
    const encoder: util.TextEncoder = new util.TextEncoder();
    const handshakeBytes: Uint8Array = encoder.encodeInto(handshake);
    const handshakeBuffer: ArrayBuffer = new ArrayBuffer(handshakeBytes.length);
    new Uint8Array(handshakeBuffer).set(handshakeBytes);

    connection.send({ data: handshakeBuffer })
      .then(() => {
        AirBoardLogger.info(`ws client connected: ${session.id}`);
        session.sendText(this.buildHelloPayload(session.id));
        const info: AirBoardWsSessionInfo | null = this.sessionInfo;
        if (info !== null) {
          session.sendText(info.buildStateSnapshot());
        }
        session.ready = true;
        if (remainder.length > 0) {
          session.feed(remainder);
        }
      })
      .catch(() => {
        AirBoardLogger.warn('failed to complete ws handshake');
        session.notifySocketClosed();
        try {
          connection.close();
        } catch (error) {
          AirBoardLogger.warn('failed to close rejected ws socket');
        }
      });

    result.session = session;
    return result;
  }

  broadcastText(text: string): void {
    for (const connection of this.connections) {
      if (!connection.ready) {
        continue;
      }
      connection.sendText(text);
    }
  }

  broadcastTextExcept(text: string, excluded: AirBoardWsConnection): void {
    for (const connection of this.connections) {
      if (connection !== excluded && connection.ready) {
        connection.sendText(text);
      }
    }
  }

  closeAll(code: number, reason: string): void {
    const pending: AirBoardWsConnection[] = this.connections;
    this.connections = [];
    for (const connection of pending) {
      connection.close(code, reason);
    }
  }

  onText(connection: AirBoardWsConnection, text: string): void {
    let envelope: AirBoardWsRawEnvelope | null = null;
    try {
      envelope = JSON.parse(text) as AirBoardWsRawEnvelope;
    } catch (error) {
      this.sendError(connection, 'INVALID_PAYLOAD', 'malformed json');
      return;
    }
    if (envelope === null) {
      this.sendError(connection, 'INVALID_PAYLOAD', 'empty message');
      return;
    }
    const type: string | undefined = envelope.type;
    if (type === undefined || type.length === 0) {
      this.sendError(connection, 'INVALID_PAYLOAD', 'missing type');
      return;
    }
    if (type === 'pong') {
      return;
    }
    const message: AirBoardWsMessage = new AirBoardWsMessage();
    message.type = type;
    message.seq = envelope.seq ?? 0;
    message.ts = envelope.ts ?? 0;
    message.raw = text;
    const payload: Object | undefined = envelope.data;
    message.payload = payload === undefined ? new Object() : payload;
    AirBoardLogger.info(`ws <- ${type} seq=${message.seq} from ${connection.id}`);
    const listener: AirBoardWsMessageListener | null = this.messageListener;
    if (listener === null) {
      AirBoardLogger.info(`ws message without listener: ${type}`);
      return;
    }
    listener.onWsMessage(connection, message);
  }

  onClosed(connection: AirBoardWsConnection): void {
    const index: number = this.connections.indexOf(connection);
    if (index >= 0) {
      this.connections.splice(index, 1);
    }
    AirBoardLogger.info(`ws client disconnected: ${connection.id}`);
    const listener: AirBoardWsMessageListener | null = this.messageListener;
    if (listener !== null) {
      listener.onWsClosed(connection);
    }
  }

  sendError(connection: AirBoardWsConnection, code: string, detail: string): void {
    const payload: string = `{"v":1,"type":"error","seq":0,"ts":${Date.now()},` +
      `"data":{"code":"${code}","message":"${detail}"}}`;
    connection.sendText(payload);
  }

  private buildHelloPayload(clientId: string): string {
    const info: AirBoardWsSessionInfo | null = this.sessionInfo;
    const sessionId: string = info === null ? '' : info.getSessionId();
    const canDraw: boolean = info === null ? true : info.isDrawAllowed();
    const rev: number = info === null ? 0 : info.getCanvasRevision();
    return `{"v":1,"type":"hello","seq":${WS_HELLO_SEQ},"ts":${Date.now()},` +
      `"data":{"sessionId":"${sessionId}","clientId":"${clientId}","canDraw":${canDraw},` +
      `"rev":${rev},"frameUrl":"/frame.jpg"}}`;
  }

  private buildAcceptKey(clientKey: string): string {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const source: Uint8Array = encoder.encodeInto(clientKey + WS_ACCEPT_GUID);
    const digest: Uint8Array = AirBoardSha1.digest(source);
    const helper: util.Base64Helper = new util.Base64Helper();
    return helper.encodeToStringSync(digest);
  }

  private extractPairCode(request: AirBoardHttpRequest): string {
    const headerCode: string = request.getHeader('x-airboard-code');
    if (headerCode.length > 0) {
      return headerCode.trim();
    }
    const query: string = request.query;
    if (query.length === 0) {
      return '';
    }
    const pairs: string[] = query.split('&');
    for (const pair of pairs) {
      const index: number = pair.indexOf('=');
      if (index <= 0) {
        continue;
      }
      const name: string = pair.substring(0, index);
      if (name === 'code') {
        return pair.substring(index + 1).trim();
      }
    }
    return '';
  }

  private isAuthorized(code: string): boolean {
    const info: AirBoardWsSessionInfo | null = this.sessionInfo;
    if (info === null) {
      return false;
    }
    const expected: string = info.getPairCode();
    if (expected.length === 0 || code.length !== expected.length) {
      return false;
    }
    let diff: number = 0;
    for (let i = 0; i < expected.length; i++) {
      diff |= expected.charCodeAt(i) ^ code.charCodeAt(i);
    }
    return diff === 0;
  }

  private rejectHandshake(connection: socket.TCPSocketConnection, status: number, reason: string,
    message: string): void {
    const response: AirBoardHttpResponse = AirBoardHttpResponse.text(status, reason, message);
    const payload: ArrayBuffer = response.toArrayBuffer();
    connection.send({ data: payload })
      .then(() => {
        connection.close();
      })
      .catch(() => {
        try {
          connection.close();
        } catch (error) {
          AirBoardLogger.warn('failed to close rejected handshake socket');
        }
      });
  }
}
