export interface AirBoardRawPoint {
  x?: number;
  y?: number;
}

export interface AirBoardRawDrawStart {
  strokeId?: string;
  tool?: string;
  color?: string;
  lineWidth?: number;
  refWidth?: number;
  point?: AirBoardRawPoint;
}

export interface AirBoardRawDrawMove {
  strokeId?: string;
  points?: AirBoardRawPoint[];
}

export interface AirBoardRawStrokeRef {
  strokeId?: string;
}

export class AirBoardDrawPoint {
  x: number = 0;
  y: number = 0;
}

export class AirBoardStroke {
  id: string = '';
  from: string = '';
  tool: string = 'pen';
  color: string = '#FF3B30';
  lineWidth: number = 4;
  refWidth: number = 1080;
  points: AirBoardDrawPoint[] = [];
}

const DEFAULT_COLOR: string = '#FF3B30';
const DEFAULT_LINE_WIDTH: number = 4;
const DEFAULT_REF_WIDTH: number = 1080;
const MIN_LINE_WIDTH: number = 1;
const MAX_LINE_WIDTH: number = 64;

export class AirBoardDrawProtocol {
  static parseStart(payload: Object): AirBoardStroke | null {
    const raw: AirBoardRawDrawStart = payload as AirBoardRawDrawStart;
    if (typeof raw.strokeId !== 'string' || raw.strokeId.length === 0) {
      return null;
    }
    const point: AirBoardDrawPoint | null = AirBoardDrawProtocol.toPoint(raw.point);
    if (point === null) {
      return null;
    }
    const stroke: AirBoardStroke = new AirBoardStroke();
    stroke.id = AirBoardDrawProtocol.sanitize(raw.strokeId);
    stroke.tool = typeof raw.tool === 'string' ? AirBoardDrawProtocol.sanitize(raw.tool) : 'pen';
    stroke.color = typeof raw.color === 'string' ? AirBoardDrawProtocol.sanitize(raw.color) : DEFAULT_COLOR;
    stroke.lineWidth = typeof raw.lineWidth === 'number' ?
      AirBoardDrawProtocol.clamp(raw.lineWidth, MIN_LINE_WIDTH, MAX_LINE_WIDTH) : DEFAULT_LINE_WIDTH;
    stroke.refWidth = typeof raw.refWidth === 'number' && raw.refWidth > 0 ? raw.refWidth : DEFAULT_REF_WIDTH;
    stroke.points = [point];
    return stroke;
  }

  static parsePoints(payload: Object): AirBoardDrawPoint[] | null {
    const raw: AirBoardRawDrawMove = payload as AirBoardRawDrawMove;
    const rawPoints: AirBoardRawPoint[] | undefined = raw.points;
    if (rawPoints === undefined || !Array.isArray(rawPoints) || rawPoints.length === 0) {
      return null;
    }
    const points: AirBoardDrawPoint[] = [];
    for (const rawPoint of rawPoints) {
      const point: AirBoardDrawPoint | null = AirBoardDrawProtocol.toPoint(rawPoint);
      if (point === null) {
        return null;
      }
      points.push(point);
    }
    return points;
  }

  static parseStrokeId(payload: Object): string {
    const raw: AirBoardRawStrokeRef = payload as AirBoardRawStrokeRef;
    if (typeof raw.strokeId !== 'string' || raw.strokeId.length === 0) {
      return '';
    }
    return AirBoardDrawProtocol.sanitize(raw.strokeId);
  }

  static sanitize(text: string): string {
    let result: string = '';
    for (let i = 0; i < text.length && result.length < 64; i++) {
      const char: string = text.charAt(i);
      if (char === '"' || char === '\\') {
        continue;
      }
      const code: number = text.charCodeAt(i);
      if (code < 32) {
        continue;
      }
      result += char;
    }
    return result;
  }

  private static toPoint(raw: AirBoardRawPoint | undefined): AirBoardDrawPoint | null {
    if (raw === undefined) {
      return null;
    }
    const x: number | undefined = raw.x;
    const y: number | undefined = raw.y;
    if (typeof x !== 'number' || typeof y !== 'number') {
      return null;
    }
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      return null;
    }
    const point: AirBoardDrawPoint = new AirBoardDrawPoint();
    point.x = AirBoardDrawProtocol.clamp(x, 0, 1);
    point.y = AirBoardDrawProtocol.clamp(y, 0, 1);
    return point;
  }

  private static clamp(value: number, min: number, max: number): number {
    if (value < min) {
      return min;
    }
    if (value > max) {
      return max;
    }
    return value;
  }
}
