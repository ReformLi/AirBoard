import { pasteboard } from '@kit.BasicServicesKit';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardErrorCode, AirBoardShareSession, AirBoardStateSnapshot } from '../service/ShareSessionService';
import { AirBoardDrawPoint, AirBoardStroke } from '../protocol/DrawProtocol';

@Entry
@Component
struct Index {
  @State private running: boolean = false;
  @State private busy: boolean = false;
  @State private displayAddress: string = '';
  @State private frameCount: number = 0;
  @State private pairCode: string = '';
  @State private drawAllowed: boolean = true;
  @State private errorCode: AirBoardErrorCode = AirBoardErrorCode.NONE;
  private session: AirBoardShareSession = AirBoardShareSession.getInstance();
  private canvasContext: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private canvasReady: boolean = false;

  aboutToAppear(): void {
    const hostContext = this.getUIContext().getHostContext();
    if (hostContext !== undefined) {
      this.session.setResourceManager(hostContext.resourceManager);
    }
    this.session.setListener((snapshot: AirBoardStateSnapshot) => {
      this.running = snapshot.running;
      this.busy = snapshot.busy;
      this.displayAddress = snapshot.address;
      this.frameCount = snapshot.frameCount;
      this.pairCode = snapshot.pairCode;
      this.drawAllowed = snapshot.drawAllowed;
      this.errorCode = snapshot.errorCode;
    });
    this.session.getAnnotationStore().setListener(() => {
      this.redraw();
    });
    this.applySnapshot(this.session.getSnapshot());
    this.redraw();
  }

  aboutToDisappear(): void {
    this.session.setListener(null);
    this.session.getAnnotationStore().setListener(null);
  }

  build() {
    Stack() {
      Column({ space: 18 }) {
      Column({ space: 6 }) {
        Text($r('app.string.app_title'))
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor('#12151C')
        Text($r('app.string.app_subtitle'))
          .fontSize(13)
          .fontColor('#6B7385')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Column({ space: 10 }) {
        Text($r('app.string.address_label'))
          .fontSize(13)
          .fontColor('#6B7385')
        Row() {
          Text(this.addressText())
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1F6FEB')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text($r('app.string.address_copy'))
            .fontSize(13)
            .fontColor(this.displayAddress.length > 0 ? '#1F6FEB' : '#B4BAC6')
            .visibility(this.displayAddress.length > 0 ? Visibility.Visible : Visibility.None)
            .onClick(() => {
              this.copyAddress();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        Row() {
          Text($r('app.string.pair_code_label'))
            .fontSize(13)
            .fontColor('#6B7385')
          Text(this.pairCodeText())
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#12151C')
            .letterSpacing(3)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        Text($r('app.string.hint_browser'))
          .fontSize(12)
          .fontColor('#8A92A3')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(18)
      .borderRadius(16)
      .backgroundColor(Color.White)

      Text(this.errorMessage())
        .fontSize(13)
        .fontColor('#E84026')
        .visibility(this.hasError() ? Visibility.Visible : Visibility.None)
        .width('100%')

      Row() {
        Text($r('app.string.allow_draw_label'))
          .fontSize(13)
          .fontColor('#6B7385')
        Toggle({ type: ToggleType.Switch, isOn: this.drawAllowed })
          .selectedColor('#1F6FEB')
          .enabled(this.running)
          .onChange((isOn: boolean) => {
            this.drawAllowed = isOn;
            this.session.setDrawAllowed(isOn);
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      Button(this.running ? $r('app.string.button_stop') : $r('app.string.button_start'))
        .width('100%')
        .height(52)
        .fontSize(17)
        .borderRadius(26)
        .backgroundColor(this.running ? '#3A4152' : '#1F6FEB')
        .enabled(!this.busy)
        .onClick(() => {
          this.toggleSharing();
        })

      Row() {
        Text(this.statusText())
          .fontSize(13)
          .fontColor('#6B7385')
        Row({ space: 4 }) {
          Text($r('app.string.frames_label'))
            .fontSize(13)
            .fontColor('#6B7385')
          Text(this.frameCount.toString())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#12151C')
          Text($r('app.string.frames_unit'))
            .fontSize(13)
            .fontColor('#6B7385')
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 24, right: 24, top: 48, bottom: 32 })
    .backgroundColor('#F5F6F8')

    Canvas(this.canvasContext)
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .onReady(() => {
        this.canvasReady = true;
        this.redraw();
      })
  }
  .width('100%')
  .height('100%')
  }

  private applySnapshot(snapshot: AirBoardStateSnapshot): void {
    this.running = snapshot.running;
    this.busy = snapshot.busy;
    this.displayAddress = snapshot.address;
    this.frameCount = snapshot.frameCount;
    this.pairCode = snapshot.pairCode;
    this.drawAllowed = snapshot.drawAllowed;
    this.errorCode = snapshot.errorCode;
  }

  private toggleSharing(): void {
    if (this.running) {
      this.session.stop();
    } else {
      this.session.start();
    }
  }

  private addressText(): string {
    return this.displayAddress.length > 0 ? this.displayAddress : '---.---.---.---:----';
  }

  private pairCodeText(): string {
    return this.pairCode.length > 0 ? this.pairCode : '------';
  }

  private redraw(): void {
    if (!this.canvasReady) {
      return;
    }
    const context: CanvasRenderingContext2D = this.canvasContext;
    const width: number = context.width;
    const height: number = context.height;
    context.globalCompositeOperation = 'source-over';
    context.clearRect(0, 0, width, height);
    const strokes: AirBoardStroke[] = this.session.getAnnotationStore().getStrokes();
    for (const stroke of strokes) {
      this.drawStroke(context, stroke, width, height);
    }
    context.globalCompositeOperation = 'source-over';
  }

  private drawStroke(context: CanvasRenderingContext2D, stroke: AirBoardStroke,
    width: number, height: number): void {
    const points: AirBoardDrawPoint[] = stroke.points;
    if (points.length === 0 || width <= 0 || height <= 0) {
      return;
    }
    const refWidth: number = stroke.refWidth > 0 ? stroke.refWidth : 1080;
    const lineWidth: number = Math.max(1, stroke.lineWidth * width / refWidth);
    context.lineWidth = lineWidth;
    context.lineCap = 'round';
    context.lineJoin = 'round';
    context.strokeStyle = stroke.color;
    context.fillStyle = stroke.color;
    context.globalCompositeOperation = stroke.tool === 'eraser' ? 'destination-out' : 'source-over';

    if (stroke.tool === 'rect' || stroke.tool === 'ellipse' || stroke.tool === 'arrow') {
      this.drawShape(context, stroke, width, height, lineWidth);
      return;
    }

    if (points.length === 1) {
      context.beginPath();
      context.arc(points[0].x * width, points[0].y * height, lineWidth / 2, 0, Math.PI * 2);
      context.fill();
      return;
    }
    context.beginPath();
    context.moveTo(points[0].x * width, points[0].y * height);
    for (let i = 1; i < points.length; i++) {
      context.lineTo(points[i].x * width, points[i].y * height);
    }
    context.stroke();
  }

  private drawShape(context: CanvasRenderingContext2D, stroke: AirBoardStroke,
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
      context.strokeRect(left, top, Math.abs(x2 - x1), Math.abs(y2 - y1));
      return;
    }
    if (stroke.tool === 'ellipse') {
      const centerX: number = (x1 + x2) / 2;
      const centerY: number = (y1 + y2) / 2;
      const radiusX: number = Math.abs(x2 - x1) / 2;
      const radiusY: number = Math.abs(y2 - y1) / 2;
      context.beginPath();
      context.ellipse(centerX, centerY, radiusX, radiusY, 0, 0, Math.PI * 2);
      context.stroke();
      return;
    }

    context.beginPath();
    context.moveTo(x1, y1);
    context.lineTo(x2, y2);
    context.stroke();
    const angle: number = Math.atan2(y2 - y1, x2 - x1);
    const headLength: number = Math.max(10, lineWidth * 4);
    const spread: number = Math.PI / 7;
    context.beginPath();
    context.moveTo(x2, y2);
    context.lineTo(x2 - headLength * Math.cos(angle - spread), y2 - headLength * Math.sin(angle - spread));
    context.moveTo(x2, y2);
    context.lineTo(x2 - headLength * Math.cos(angle + spread), y2 - headLength * Math.sin(angle + spread));
    context.stroke();
  }

  private async copyAddress(): Promise<void> {
    if (this.displayAddress.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData =
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.displayAddress);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.address_copied') });
    } catch (error) {
      AirBoardLogger.warn('failed to copy sharing address to pasteboard');
    }
  }

  private hasError(): boolean {
    return this.errorCode !== AirBoardErrorCode.NONE;
  }

  private statusText(): Resource {
    if (this.hasError()) {
      return this.errorMessage();
    }
    if (this.busy) {
      return $r('app.string.status_starting');
    }
    if (this.running) {
      return $r('app.string.status_running');
    }
    return this.displayAddress.length > 0 ? $r('app.string.status_stopped') : $r('app.string.status_idle');
  }

  private errorMessage(): Resource {
    if (this.errorCode === AirBoardErrorCode.NO_NETWORK) {
      return $r('app.string.status_error_network');
    }
    if (this.errorCode === AirBoardErrorCode.SOURCE) {
      return $r('app.string.status_error_source');
    }
    if (this.errorCode === AirBoardErrorCode.SERVER) {
      return $r('app.string.status_error_server');
    }
    return $r('app.string.status_idle');
  }
}
