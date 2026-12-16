import { AirBoardDrawPoint, AirBoardStroke } from '../protocol/DrawProtocol';

const DEFAULT_REF_WIDTH: number = 1080;
const MIN_LINE_WIDTH: number = 1;
const ARROW_HEAD_MIN_LENGTH: number = 10;
const ARROW_HEAD_WIDTH_FACTOR: number = 4;
const ARROW_SPREAD_RADIAN: number = Math.PI / 7;
const FULL_CIRCLE_RADIAN: number = Math.PI * 2;

export class AirBoardAnnotationRenderer {
  static render(target: CanvasRenderer, strokes: AirBoardStroke[], width: number, height: number): void {
    if (width <= 0 || height <= 0) {
      return;
    }
    target.globalCompositeOperation = 'source-over';
    for (const stroke of strokes) {
      AirBoardAnnotationRenderer.drawStroke(target, stroke, width, height);
    }
    target.globalCompositeOperation = 'source-over';
  }

  private static drawStroke(target: CanvasRenderer, stroke: AirBoardStroke,
    width: number, height: number): void {
    const points: AirBoardDrawPoint[] = stroke.points;
    if (points.length === 0) {
      return;
    }
    const refWidth: number = stroke.refWidth > 0 ? stroke.refWidth : DEFAULT_REF_WIDTH;
    const lineWidth: number = Math.max(MIN_LINE_WIDTH, stroke.lineWidth * width / refWidth);
    target.lineWidth = lineWidth;
    target.lineCap = 'round';
    target.lineJoin = 'round';
    target.strokeStyle = stroke.color;
    target.fillStyle = stroke.color;
    target.globalCompositeOperation = stroke.tool === 'eraser' ? 'destination-out' : 'source-over';

    if (stroke.tool === 'rect' || stroke.tool === 'ellipse' || stroke.tool === 'arrow') {
      AirBoardAnnotationRenderer.drawShape(target, stroke, width, height, lineWidth);
      return;
    }

    if (points.length === 1) {
      target.beginPath();
      target.arc(points[0].x * width, points[0].y * height, lineWidth / 2, 0, FULL_CIRCLE_RADIAN);
      target.fill();
      return;
    }
    target.beginPath();
    target.moveTo(points[0].x * width, points[0].y * height);
    for (let i = 1; i < points.length; i++) {
      target.lineTo(points[i].x * width, points[i].y * height);
    }
    target.stroke();
  }

  private static drawShape(target: CanvasRenderer, stroke: AirBoardStroke,
    width: number, height: number, lineWidth: number): void {
    const points: AirBoardDrawPoint[] = stroke.points;
    const first: AirBoardDrawPoint = points[0];
    const last: AirBoardDrawPoint = points[points.length - 1];
    const x1: number = first.x * width;
    const y1: number = first.y * height;
    const x2: number = last.x * width;
    const y2: number = last.y * height;

    if (stroke.tool === 'rect') {
      const left: number = Math.min(x1, x2);
      const top: number = Math.min(y1, y2);
      target.strokeRect(left, top, Math.abs(x2 - x1), Math.abs(y2 - y1));
      return;
    }
    if (stroke.tool === 'ellipse') {
      const centerX: number = (x1 + x2) / 2;
      const centerY: number = (y1 + y2) / 2;
      const radiusX: number = Math.abs(x2 - x1) / 2;
      const radiusY: number = Math.abs(y2 - y1) / 2;
      target.beginPath();
      target.ellipse(centerX, centerY, radiusX, radiusY, 0, 0, FULL_CIRCLE_RADIAN);
      target.stroke();
      return;
    }

    target.beginPath();
    target.moveTo(x1, y1);
    target.lineTo(x2, y2);
    target.stroke();
    const angle: number = Math.atan2(y2 - y1, x2 - x1);
    const headLength: number = Math.max(ARROW_HEAD_MIN_LENGTH, lineWidth * ARROW_HEAD_WIDTH_FACTOR);
    target.beginPath();
    target.moveTo(x2, y2);
    target.lineTo(x2 - headLength * Math.cos(angle - ARROW_SPREAD_RADIAN),
      y2 - headLength * Math.sin(angle - ARROW_SPREAD_RADIAN));
    target.moveTo(x2, y2);
    target.lineTo(x2 - headLength * Math.cos(angle + ARROW_SPREAD_RADIAN),
      y2 - headLength * Math.sin(angle + ARROW_SPREAD_RADIAN));
    target.stroke();
  }
}
