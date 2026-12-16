import { AirBoardStroke } from '../protocol/DrawProtocol';

export interface AirBoardFrameSource {
  readonly name: string;

  start(): Promise<void>;

  stop(): Promise<void>;

  readFrame(): Promise<Uint8Array | null>;

  isActive(): boolean;
}

export interface AirBoardStrokeOverlay {
  getStrokes(): AirBoardStroke[];

  getChangeToken(): number;
}
