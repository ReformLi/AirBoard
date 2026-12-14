import { AirBoardDrawPoint, AirBoardStroke } from '../protocol/DrawProtocol';

export class AirBoardAnnotationStore {
  private strokes: AirBoardStroke[] = [];
  private revision: number = 0;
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

  begin(stroke: AirBoardStroke): void {
    this.strokes.push(stroke);
    this.notify();
  }

  append(from: string, strokeId: string, points: AirBoardDrawPoint[]): boolean {
    const stroke: AirBoardStroke | null = this.find(from, strokeId);
    if (stroke === null) {
      return false;
    }
    for (const point of points) {
      stroke.points.push(point);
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
    const listener: (() => void) | null = this.listener;
    if (listener !== null) {
      listener();
    }
  }
}
