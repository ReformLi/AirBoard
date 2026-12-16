import { AirBoardDrawPoint, AirBoardStroke } from '../protocol/DrawProtocol';
import { AirBoardStrokeOverlay } from '../capture/FrameSource';

export class AirBoardAnnotationStore implements AirBoardStrokeOverlay {
  private strokes: AirBoardStroke[] = [];
  private revision: number = 0;
  private changeToken: number = 0;
  private listener: (() => void) | null = null;

  setListener(listener: (() => void) | null): void {
    this.listener = listener;
  }

  getStrokes(): AirBoardStroke[] {
    return this.strokes;
  }

  getRevision(): number {
    return this.revision;
  }

  getChangeToken(): number {
    return this.changeToken;
  }

  begin(stroke: AirBoardStroke): void {
    this.strokes.push(stroke);
    this.notify();
  }

  append(from: string, strokeId: string, points: AirBoardDrawPoint[]): boolean {
    const stroke: AirBoardStroke | null = this.find(from, strokeId);
    if (stroke === null) {
      return false;
    }
    const isShape: boolean = stroke.tool === 'rect' || stroke.tool === 'arrow' || stroke.tool === 'ellipse';
    if (isShape) {
      const endPoint: AirBoardDrawPoint = points[points.length - 1];
      if (stroke.points.length >= 2) {
        stroke.points[1] = endPoint;
      } else {
        stroke.points.push(endPoint);
      }
    } else {
      for (const point of points) {
        stroke.points.push(point);
      }
    }
    this.notify();
    return true;
  }

  end(from: string, strokeId: string): boolean {
    const stroke: AirBoardStroke | null = this.find(from, strokeId);
    if (stroke === null) {
      return false;
    }
    this.notify();
    return true;
  }

  clear(): void {
    this.strokes = [];
    this.revision++;
    this.notify();
  }

  remove(from: string, strokeId: string): AirBoardStroke | null {
    for (let i = this.strokes.length - 1; i >= 0; i--) {
      const stroke: AirBoardStroke = this.strokes[i];
      if (stroke.id === strokeId && stroke.from === from) {
        this.strokes.splice(i, 1);
        this.notify();
        return stroke;
      }
    }
    return null;
  }

  removeLastFrom(from: string): AirBoardStroke | null {
    for (let i = this.strokes.length - 1; i >= 0; i--) {
      const stroke: AirBoardStroke = this.strokes[i];
      if (stroke.from === from) {
        this.strokes.splice(i, 1);
        this.notify();
        return stroke;
      }
    }
    return null;
  }

  reset(): void {
    this.strokes = [];
    this.revision = 0;
    this.notify();
  }

  private find(from: string, strokeId: string): AirBoardStroke | null {
    for (const stroke of this.strokes) {
      if (stroke.id === strokeId && stroke.from === from) {
        return stroke;
      }
    }
    return null;
  }

  private notify(): void {
    this.changeToken++;
    const listener: (() => void) | null = this.listener;
    if (listener !== null) {
      listener();
    }
  }
}
