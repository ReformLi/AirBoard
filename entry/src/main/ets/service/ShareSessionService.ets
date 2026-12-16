import { resourceManager } from '@kit.LocalizationKit';
import { AirBoardConstants } from '../common/Constants';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardLanAddress } from '../net/LanAddress';
import { AirBoardFrameProvider, AirBoardRouter } from '../net/Router';
import { AirBoardHttpServer } from '../net/HttpServer';
import { AirBoardStaticAssets } from '../net/StaticAssets';
import { AirBoardFrameSource } from '../capture/FrameSource';
import { AirBoardStaticFrameSource } from '../capture/StaticFrameSource';
import { AirBoardScreenFrameSource } from '../capture/ScreenFrameSource';
import { AirBoardPairCode } from '../pair/PairCode';
import { AirBoardWsHub } from '../ws/WsHub';
import {
  AirBoardWsMessage,
  AirBoardWsMessageListener,
  AirBoardWsSessionInfo
} from '../ws/WsTypes';
import { AirBoardWsConnection } from '../ws/WsConnection';
import { AirBoardAnnotationStore } from '../canvas/AnnotationStore';
import {
  AirBoardDrawPoint,
  AirBoardDrawProtocol,
  AirBoardStroke
} from '../protocol/DrawProtocol';

export enum AirBoardErrorCode {
  NONE = 'none',
  NO_NETWORK = 'no_network',
  SERVER = 'server',
  SOURCE = 'source'
}

export class AirBoardStateSnapshot {
  running: boolean = false;
  busy: boolean = false;
  address: string = '';
  port: number = 0;
  frameCount: number = 0;
  pairCode: string = '';
  drawAllowed: boolean = true;
  errorCode: AirBoardErrorCode = AirBoardErrorCode.NONE;
}

export type AirBoardStateCallback = (snapshot: AirBoardStateSnapshot) => void;

export class AirBoardShareSession implements AirBoardFrameProvider, AirBoardWsSessionInfo, AirBoardWsMessageListener {
  private static instance: AirBoardShareSession | null = null;

  static getInstance(): AirBoardShareSession {
    let current: AirBoardShareSession | null = AirBoardShareSession.instance;
    if (current === null) {
      current = new AirBoardShareSession();
      AirBoardShareSession.instance = current;
    }
    return current;
  }

  private assets: AirBoardStaticAssets = new AirBoardStaticAssets();
  private router: AirBoardRouter;
  private server: AirBoardHttpServer = new AirBoardHttpServer();
  private hub: AirBoardWsHub = new AirBoardWsHub();
  private annotations: AirBoardAnnotationStore = new AirBoardAnnotationStore();
  private frameSource: AirBoardFrameSource | null = null;
  private latestFrame: Uint8Array | null = null;
  private lastFrameRequestTs: number = 0;
  private frameCount: number = 0;
  private running: boolean = false;
  private busy: boolean = false;
  private address: string = '';
  private port: number = 0;
  private pairCode: string = '';
  private sessionId: string = '';
  private drawAllowed: boolean = true;
  private errorCode: AirBoardErrorCode = AirBoardErrorCode.NONE;
  private timerId: number = -1;
  private watchdogId: number = -1;
  private listener: AirBoardStateCallback | null = null;

  private constructor() {
    this.router = new AirBoardRouter(this.assets);
    this.router.setFrameProvider(this);
    this.hub.setSessionInfo(this);
    this.hub.setMessageListener(this);
    this.server.setUpgradeHandler(this.hub);
  }

  setResourceManager(manager: resourceManager.ResourceManager): void {
    this.assets.setResourceManager(manager);
  }

  setListener(listener: AirBoardStateCallback | null): void {
    this.listener = listener;
  }

  isRunning(): boolean {
    return this.running;
  }

  getSnapshot(): AirBoardStateSnapshot {
    const snapshot: AirBoardStateSnapshot = new AirBoardStateSnapshot();
    snapshot.running = this.running;
    snapshot.busy = this.busy;
    snapshot.address = this.address;
    snapshot.port = this.port;
    snapshot.frameCount = this.frameCount;
    snapshot.pairCode = this.pairCode;
    snapshot.drawAllowed = this.drawAllowed;
    snapshot.errorCode = this.errorCode;
    return snapshot;
  }

  async start(): Promise<void> {
    if (this.running || this.busy) {
      return;
    }
    this.busy = true;
    this.errorCode = AirBoardErrorCode.NONE;
    this.emit();

    const source: AirBoardFrameSource | null = await this.createFrameSource();
    if (source === null) {
      AirBoardLogger.error('no frame source available');
      this.failStart(AirBoardErrorCode.SOURCE);
      return;
    }
    const firstFrame: Uint8Array | null = await this.readFirstFrame(source);
    if (firstFrame === null && source.name === 'static-frame-source') {
      AirBoardLogger.error('frame source returned no frame');
      await this.stopSource(source);
      this.failStart(AirBoardErrorCode.SOURCE);
      return;
    }

    const localIp: string = await AirBoardLanAddress.getLocalIpv4();
    if (localIp.length === 0) {
      AirBoardLogger.warn('no local ipv4, sharing cannot start');
      await this.stopSource(source);
      this.failStart(AirBoardErrorCode.NO_NETWORK);
      return;
    }

    let boundPort: number = 0;
    try {
      boundPort = await this.server.start(this.router);
    } catch (error) {
      AirBoardLogger.error('failed to start http server');
      await this.stopSource(source);
      this.failStart(AirBoardErrorCode.SERVER);
      return;
    }

    this.frameSource = source;
    this.latestFrame = firstFrame;
    this.frameCount = firstFrame === null ? 0 : 1;
    this.port = boundPort;
    this.address = `http://${localIp}:${boundPort}`;
    this.pairCode = AirBoardPairCode.generate();
    this.sessionId = this.generateSessionId();
    this.drawAllowed = true;
    this.annotations.reset();
    this.running = true;
    this.busy = false;
    this.lastFrameRequestTs = 0;
    this.startFrameTimer();
    if (firstFrame === null) {
      this.startFrameWatchdog();
    }
    AirBoardLogger.info(`sharing started at ${this.address}, pair code ${this.pairCode}`);
    this.emit();
  }

  async stop(): Promise<void> {
    this.stopFrameTimer();
    this.stopFrameWatchdog();
    this.hub.closeAll(1001, 'sharing stopped');
    const source: AirBoardFrameSource | null = this.frameSource;
    this.frameSource = null;
    this.running = false;
    this.busy = false;
    this.latestFrame = null;
    this.frameCount = 0;
    this.pairCode = '';
    this.sessionId = '';
    this.annotations.reset();
    this.errorCode = AirBoardErrorCode.NONE;
    this.emit();
    if (source !== null) {
      await this.stopSource(source);
    }
    AirBoardLogger.info('sharing stopped');
  }

  getPairCode(): string {
    return this.pairCode;
  }

  getSessionId(): string {
    return this.sessionId;
  }

  isDrawAllowed(): boolean {
    return this.drawAllowed;
  }

  getCanvasRevision(): number {
    return this.annotations.getRevision();
  }

  getAnnotationStore(): AirBoardAnnotationStore {
    return this.annotations;
  }

  buildStateSnapshot(): string {
    const strokes: AirBoardStroke[] = this.annotations.getStrokes();
    let items: string = '';
    for (let i = 0; i < strokes.length; i++) {
      const stroke: AirBoardStroke = strokes[i];
      if (i > 0) {
        items += ',';
      }
      let pointText: string = '';
      for (let p = 0; p < stroke.points.length; p++) {
        if (p > 0) {
          pointText += ',';
        }
        pointText += `{"x":${stroke.points[p].x},"y":${stroke.points[p].y}}`;
      }
      items += `{"strokeId":"${stroke.id}","from":"${stroke.from}","tool":"${stroke.tool}",` +
        `"color":"${stroke.color}","lineWidth":${stroke.lineWidth},"refWidth":${stroke.refWidth},` +
        `"points":[${pointText}]}`;
    }
    return `{"v":1,"type":"state_snapshot","seq":0,"ts":${Date.now()},"data":{` +
      `"rev":${this.annotations.getRevision()},"strokes":[${items}]}}`;
  }

  setDrawAllowed(allowed: boolean): void {
    if (this.drawAllowed === allowed) {
      return;
    }
    this.drawAllowed = allowed;
    const allowedText: string = allowed ? 'true' : 'false';
    this.hub.broadcastText(`{"v":1,"type":"permission_update","seq":0,"ts":${Date.now()},` +
      `"data":{"canDraw":${allowedText}}}`);
    AirBoardLogger.info(`browser drawing ${allowed ? 'enabled' : 'disabled'}`);
    this.emit();
  }

  onWsMessage(connection: AirBoardWsConnection, message: AirBoardWsMessage): void {
    if (message.type === 'draw_start') {
      this.handleDrawStart(connection, message);
      return;
    }
    if (message.type === 'draw_move') {
      this.handleDrawMove(connection, message);
      return;
    }
    if (message.type === 'draw_end') {
      this.handleDrawEnd(connection, message);
      return;
    }
    if (message.type === 'clear_all') {
      this.handleClearAll(connection);
      return;
    }
    if (message.type === 'undo') {
      this.handleUndo(connection, message);
    }
  }

  onWsClosed(connection: AirBoardWsConnection): void {
    AirBoardLogger.info(`browser connection closed: ${connection.id}`);
  }

  getWsConnectionCount(): number {
    return this.hub.getConnectionCount();
  }

  private handleDrawStart(connection: AirBoardWsConnection, message: AirBoardWsMessage): void {
    if (!this.drawAllowed) {
      this.hub.sendError(connection, 'READONLY', 'browser drawing disabled by host');
      return;
    }
    const stroke: AirBoardStroke | null = AirBoardDrawProtocol.parseStart(message.payload);
    if (stroke === null) {
      this.hub.sendError(connection, 'INVALID_PAYLOAD', 'invalid draw_start');
      return;
    }
    stroke.from = connection.id;
    this.annotations.begin(stroke);
    this.hub.broadcastTextExcept(this.buildStartRelay(connection, stroke), connection);
  }

  private handleDrawMove(connection: AirBoardWsConnection, message: AirBoardWsMessage): void {
    if (!this.drawAllowed) {
      return;
    }
    const strokeId: string = AirBoardDrawProtocol.parseStrokeId(message.payload);
    const points: AirBoardDrawPoint[] | null = AirBoardDrawProtocol.parsePoints(message.payload);
    if (strokeId.length === 0 || points === null) {
      this.hub.sendError(connection, 'INVALID_PAYLOAD', 'invalid draw_move');
      return;
    }
    const appended: boolean = this.annotations.append(connection.id, strokeId, points);
    if (!appended) {
      AirBoardLogger.warn(`draw_move without matching stroke: ${strokeId}`);
      return;
    }
    this.hub.broadcastTextExcept(this.buildMoveRelay(connection, strokeId, points), connection);
  }

  private handleDrawEnd(connection: AirBoardWsConnection, message: AirBoardWsMessage): void {
    if (!this.drawAllowed) {
      return;
    }
    const strokeId: string = AirBoardDrawProtocol.parseStrokeId(message.payload);
    if (strokeId.length === 0) {
      this.hub.sendError(connection, 'INVALID_PAYLOAD', 'invalid draw_end');
      return;
    }
    this.annotations.end(connection.id, strokeId);
    this.hub.broadcastTextExcept(this.buildEndRelay(connection, strokeId), connection);
  }

  private handleUndo(connection: AirBoardWsConnection, message: AirBoardWsMessage): void {
    if (!this.drawAllowed) {
      this.hub.sendError(connection, 'READONLY', 'browser drawing disabled by host');
      return;
    }
    const requestedId: string = AirBoardDrawProtocol.parseStrokeId(message.payload);
    const removed: AirBoardStroke | null = requestedId.length > 0 ?
      this.annotations.remove(connection.id, requestedId) :
      this.annotations.removeLastFrom(connection.id);
    if (removed === null) {
      return;
    }
    this.hub.broadcastTextExcept(this.buildUndoRelay(connection, removed.id), connection);
    AirBoardLogger.info(`stroke undone by ${connection.id}: ${removed.id}`);
  }

  private handleClearAll(connection: AirBoardWsConnection): void {
    if (!this.drawAllowed) {
      this.hub.sendError(connection, 'READONLY', 'browser drawing disabled by host');
      return;
    }
    this.annotations.clear();
    const revision: number = this.annotations.getRevision();
    const ack: string = `{"v":1,"type":"clear_ack","seq":0,"ts":${Date.now()},` +
      `"data":{"rev":${revision}}}`;
    this.hub.broadcastText(ack);
    this.emit();
    AirBoardLogger.info(`canvas cleared by ${connection.id}, rev=${revision}`);
  }

  private buildStartRelay(connection: AirBoardWsConnection, stroke: AirBoardStroke): string {
    const first: AirBoardDrawPoint = stroke.points[0];
    return `{"v":1,"type":"draw_relay","seq":0,"ts":${Date.now()},"data":{` +
      `"from":"${connection.id}","origin":"draw_start","strokeId":"${stroke.id}",` +
      `"tool":"${stroke.tool}","color":"${stroke.color}","lineWidth":${stroke.lineWidth},` +
      `"refWidth":${stroke.refWidth},"point":{"x":${first.x},"y":${first.y}}}}`;
  }

  private buildMoveRelay(connection: AirBoardWsConnection, strokeId: string,
    points: AirBoardDrawPoint[]): string {
    let pointText: string = '';
    for (let i = 0; i < points.length; i++) {
      if (i > 0) {
        pointText += ',';
      }
      pointText += `{"x":${points[i].x},"y":${points[i].y}}`;
    }
    return `{"v":1,"type":"draw_relay","seq":0,"ts":${Date.now()},"data":{` +
      `"from":"${connection.id}","origin":"draw_move","strokeId":"${strokeId}",` +
      `"points":[${pointText}]}}`;
  }

  private buildEndRelay(connection: AirBoardWsConnection, strokeId: string): string {
    return `{"v":1,"type":"draw_relay","seq":0,"ts":${Date.now()},"data":{` +
      `"from":"${connection.id}","origin":"draw_end","strokeId":"${strokeId}"}}`;
  }

  private buildUndoRelay(connection: AirBoardWsConnection, strokeId: string): string {
    return `{"v":1,"type":"draw_relay","seq":0,"ts":${Date.now()},"data":{` +
      `"from":"${connection.id}","origin":"undo","strokeId":"${strokeId}"}}`;
  }

  private generateSessionId(): string {
    let id: string = '';
    for (let i = 0; i < 8; i++) {
      id += Math.floor(Math.random() * 16).toString(16);
    }
    return id;
  }

  getLatestFrame(): Uint8Array | null {
    return this.latestFrame;
  }

  buildStatusPayload(): string {
    const runningText: string = this.running ? 'true' : 'false';
    return `{"running":${runningText},"frames":${this.frameCount},"port":${this.port},"address":"${this.address}"}`;
  }

  notifyFrameRequested(): void {
    this.lastFrameRequestTs = Date.now();
  }

  private async createFrameSource(): Promise<AirBoardFrameSource | null> {
    const screenSource: AirBoardScreenFrameSource = new AirBoardScreenFrameSource(this.annotations);
    try {
      await screenSource.start();
      return screenSource;
    } catch (error) {
      AirBoardLogger.warn('screen frame source unavailable, falling back to placeholder');
    }
    const fallback: AirBoardStaticFrameSource = new AirBoardStaticFrameSource(this.assets, this.annotations);
    try {
      await fallback.start();
      return fallback;
    } catch (error) {
      AirBoardLogger.error('static frame source failed to start');
      return null;
    }
  }

  private async readFirstFrame(source: AirBoardFrameSource): Promise<Uint8Array | null> {
    try {
      return await source.readFrame();
    } catch (error) {
      AirBoardLogger.warn('failed to read the first frame');
      return null;
    }
  }

  private startFrameWatchdog(): void {
    this.stopFrameWatchdog();
    this.watchdogId = setTimeout(() => {
      this.handleNoFrameTimeout();
    }, AirBoardConstants.FRAME_WATCHDOG_MS);
  }

  private stopFrameWatchdog(): void {
    if (this.watchdogId >= 0) {
      clearTimeout(this.watchdogId);
      this.watchdogId = -1;
    }
  }

  private async handleNoFrameTimeout(): Promise<void> {
    this.watchdogId = -1;
    const current: AirBoardFrameSource | null = this.frameSource;
    if (!this.running || this.frameCount > 0 || current === null) {
      return;
    }
    if (current.name !== 'screen-frame-source') {
      return;
    }
    AirBoardLogger.warn('no screen frame captured in time, falling back to placeholder frame');
    this.frameSource = null;
    await this.stopSource(current);
    const fallback: AirBoardStaticFrameSource = new AirBoardStaticFrameSource(this.assets, this.annotations);
    try {
      await fallback.start();
    } catch (error) {
      AirBoardLogger.error('placeholder frame source failed to start');
      this.errorCode = AirBoardErrorCode.SOURCE;
      this.emit();
      return;
    }
    this.frameSource = fallback;
    const frame: Uint8Array | null = await fallback.readFrame();
    this.latestFrame = frame;
    this.frameCount = frame === null ? 0 : 1;
    this.errorCode = AirBoardErrorCode.SOURCE;
    this.emit();
  }

  private failStart(code: AirBoardErrorCode): void {
    this.errorCode = code;
    this.busy = false;
    this.running = false;
    this.emit();
  }

  private async stopSource(source: AirBoardFrameSource): Promise<void> {
    try {
      await source.stop();
    } catch (error) {
      AirBoardLogger.warn('failed to stop frame source');
    }
  }

  private startFrameTimer(): void {
    this.stopFrameTimer();
    this.timerId = setInterval(() => {
      this.pullFrame();
    }, AirBoardConstants.FRAME_INTERVAL_MS);
  }

  private stopFrameTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private async pullFrame(): Promise<void> {
    const source: AirBoardFrameSource | null = this.frameSource;
    if (!this.running || source === null) {
      return;
    }
    const idleMs: number = Date.now() - this.lastFrameRequestTs;
    if (idleMs > AirBoardConstants.FRAME_DEMAND_WINDOW_MS) {
      return;
    }
    let frame: Uint8Array | null = null;
    try {
      frame = await source.readFrame();
    } catch (error) {
      AirBoardLogger.warn('failed to read frame from source');
      return;
    }
    if (frame === null) {
      return;
    }
    this.latestFrame = frame;
    this.frameCount++;
    this.stopFrameWatchdog();
    this.emit();
  }

  private emit(): void {
    const listener: AirBoardStateCallback | null = this.listener;
    if (listener === null) {
      return;
    }
    listener(this.getSnapshot());
  }
}
