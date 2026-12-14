import { socket } from '@kit.NetworkKit';
import { AirBoardBytes } from '../common/BytesUtil';
import { AirBoardConstants } from '../common/Constants';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardHttpParseResult, AirBoardHttpParseState, AirBoardHttpRequest } from './HttpRequest';
import { AirBoardHttpResponse } from './HttpResponse';
import { AirBoardRequestHandler } from './Router';
import { AirBoardWsConnection } from '../ws/WsConnection';
import { AirBoardUpgradeHandler, AirBoardUpgradeResult } from '../ws/WsTypes';

export class AirBoardHttpServer {
  private server: socket.TCPSocketServer | null = null;
  private handler: AirBoardRequestHandler | null = null;
  private upgradeHandler: AirBoardUpgradeHandler | null = null;
  private connections: socket.TCPSocketConnection[] = [];
  private boundPort: number = 0;

  setUpgradeHandler(handler: AirBoardUpgradeHandler | null): void {
    this.upgradeHandler = handler;
  }

  getPort(): number {
    return this.boundPort;
  }

  isListening(): boolean {
    return this.server !== null && this.boundPort > 0;
  }

  async start(handler: AirBoardRequestHandler): Promise<number> {
    this.handler = handler;
    if (this.server !== null && this.boundPort > 0) {
      return this.boundPort;
    }
    for (let port = AirBoardConstants.SERVER_PORT_START; port <= AirBoardConstants.SERVER_PORT_END; port++) {
      const candidate: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
      const listenAddress: socket.NetAddress = {
        address: AirBoardConstants.SERVER_ADDRESS,
        port: port,
        family: AirBoardConstants.SERVER_FAMILY_IPV4
      };
      try {
        await candidate.listen(listenAddress);
        this.server = candidate;
        this.boundPort = port;
        candidate.on('connect', (connection: socket.TCPSocketConnection) => {
          this.onConnection(connection);
        });
        AirBoardLogger.info(`http server listening on port ${port}`);
        return port;
      } catch (error) {
        AirBoardLogger.warn(`port ${port} is unavailable, trying next one`);
      }
    }
    throw new Error('no available port for airboard http server');
  }

  async stop(): Promise<void> {
    const current: socket.TCPSocketServer | null = this.server;
    const pending: socket.TCPSocketConnection[] = this.connections;
    this.connections = [];
    this.server = null;
    this.boundPort = 0;
    if (current !== null) {
      try {
        current.off('connect');
      } catch (error) {
        AirBoardLogger.warn('failed to detach connect listener');
      }
    }
    for (const connection of pending) {
      try {
        connection.close();
      } catch (error) {
        AirBoardLogger.warn('failed to close pending connection');
      }
    }
  }

  private onConnection(connection: socket.TCPSocketConnection): void {
    this.connections.push(connection);
    let buffer: Uint8Array = new Uint8Array(0);
    let handled: boolean = false;
    let wsSession: AirBoardWsConnection | null = null;
    const timerId: number = setTimeout(() => {
      if (!handled) {
        handled = true;
        this.closeConnection(connection);
      }
    }, AirBoardConstants.REQUEST_READ_TIMEOUT_MS);

    const clearTimer = (): void => {
      clearTimeout(timerId);
    };

    connection.on('message', (info: socket.SocketMessageInfo) => {
      if (wsSession !== null) {
        wsSession.feed(new Uint8Array(info.message));
        return;
      }
      if (handled) {
        return;
      }
      buffer = AirBoardBytes.concat(buffer, new Uint8Array(info.message));
      if (buffer.length > AirBoardConstants.MAX_REQUEST_BYTES) {
        handled = true;
        clearTimer();
        this.sendAndClose(connection, AirBoardHttpResponse.text(431, 'Request Header Fields Too Large', 'Too large'));
        return;
      }
      const parsed: AirBoardHttpParseResult = AirBoardHttpRequest.parse(buffer);
      if (parsed.state === AirBoardHttpParseState.INCOMPLETE) {
        return;
      }
      handled = true;
      clearTimer();
      const request: AirBoardHttpRequest | null = parsed.request;
      if (parsed.state === AirBoardHttpParseState.MALFORMED || request === null) {
        this.sendAndClose(connection, AirBoardHttpResponse.text(400, 'Bad Request', 'Bad Request'));
        return;
      }
      const upgradeHandler: AirBoardUpgradeHandler | null = this.upgradeHandler;
      if (upgradeHandler !== null) {
        const remainder: Uint8Array = buffer.subarray(parsed.consumed);
        const upgrade: AirBoardUpgradeResult = upgradeHandler.tryUpgrade(request, connection, remainder);
        if (upgrade.isUpgrade) {
          wsSession = upgrade.session;
          return;
        }
      }
      this.dispatch(connection, request);
    });

    connection.on('close', () => {
      handled = true;
      clearTimer();
      if (wsSession !== null) {
        wsSession.notifySocketClosed();
      }
      this.removeConnection(connection);
    });
  }

  private async dispatch(connection: socket.TCPSocketConnection, request: AirBoardHttpRequest): Promise<void> {
    const handler: AirBoardRequestHandler | null = this.handler;
    let response: AirBoardHttpResponse;
    if (handler === null) {
      response = AirBoardHttpResponse.text(503, 'Service Unavailable', 'Server is not ready');
    } else {
      try {
        response = await handler.handle(request);
      } catch (error) {
        AirBoardLogger.error(`request handling failed: ${request.method} ${request.path}`);
        response = AirBoardHttpResponse.text(500, 'Internal Server Error', 'Internal Server Error');
      }
    }
    AirBoardLogger.info(`served ${request.method} ${request.path} -> ${response.status}`);
    this.sendAndClose(connection, response);
  }

  private sendAndClose(connection: socket.TCPSocketConnection, response: AirBoardHttpResponse): void {
    const payload: ArrayBuffer = response.toArrayBuffer();
    connection.send({ data: payload })
      .then(() => {
        this.closeConnection(connection);
      })
      .catch(() => {
        AirBoardLogger.warn('failed to send http response');
        this.closeConnection(connection);
      });
  }

  private closeConnection(connection: socket.TCPSocketConnection): void {
    this.removeConnection(connection);
    try {
      connection.off('message');
      connection.close();
    } catch (error) {
      AirBoardLogger.warn('failed to close connection');
    }
  }

  private removeConnection(connection: socket.TCPSocketConnection): void {
    const index: number = this.connections.indexOf(connection);
    if (index >= 0) {
      this.connections.splice(index, 1);
    }
  }
}
