import { pasteboard } from '@kit.BasicServicesKit';
import { AirBoardLogger } from '../common/Logger';
import { AirBoardQrEncoder, AirBoardQrResult } from '../common/QrEncoder';
import { AirBoardErrorCode, AirBoardShareSession, AirBoardStateSnapshot } from '../service/ShareSessionService';
import { AirBoardStroke } from '../protocol/DrawProtocol';
import { AirBoardAnnotationRenderer } from '../canvas/AnnotationRenderer';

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
  @State private showQr: boolean = false;
  @State private qrModules: boolean[][] = [];
  private qrContent: string = '';
  private qrCanvasReady: boolean = false;
  private qrCanvasContext: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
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
      this.syncQrState();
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
        Row() {
          Text($r('app.string.address_label'))
            .fontSize(13)
            .fontColor('#6B7385')
          Blank()
          if (this.running) {
            Row() {
              Text($r('app.string.view_url'))
                .fontSize(12)
                .fontColor(!this.showQr ? '#FFFFFF' : '#6B7385')
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(6)
                .backgroundColor(!this.showQr ? '#1F6FEB' : '#00000000')
                .onClick(() => {
                  this.showQr = false;
                })
              Text($r('app.string.view_qr'))
                .fontSize(12)
                .fontColor(this.showQr ? '#FFFFFF' : '#6B7385')
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(6)
                .backgroundColor(this.showQr ? '#1F6FEB' : '#00000000')
                .onClick(() => {
                  this.enterQrMode();
                })
            }
            .padding(2)
            .borderRadius(8)
            .backgroundColor('#F0F2F5')
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.running) {
          Stack() {
            if (this.showQr) {
              if (this.qrModules.length > 0) {
                Canvas(this.qrCanvasContext)
                  .width(160)
                  .height(160)
                  .onReady(() => {
                    this.qrCanvasReady = true;
                    this.drawQr();
                  })
              } else {
                Text($r('app.string.qr_failed'))
                  .fontSize(13)
                  .fontColor('#8A92A3')
              }
            } else {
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
                  .fontColor('#1F6FEB')
                  .onClick(() => {
                    this.copyAddress();
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.SpaceBetween)
            }
          }
          .width('100%')
          .height(176)
          .alignContent(Alignment.Center)
        } else {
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
        }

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
        Text(this.hintText())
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
    this.syncQrState();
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

  private hintText(): Resource {
    return this.running && this.showQr ? $r('app.string.hint_scan') : $r('app.string.hint_browser');
  }

  private enterQrMode(): void {
    this.showQr = true;
  }

  private syncQrState(): void {
    if (!this.running || this.displayAddress.length === 0 || this.pairCode.length === 0) {
      this.showQr = false;
      if (this.qrContent.length > 0) {
        this.qrContent = '';
        this.qrModules = [];
      }
      return;
    }
    const content: string = `${this.displayAddress}/?code=${this.pairCode}`;
    if (content === this.qrContent) {
      return;
    }
    this.qrContent = content;
    const result: AirBoardQrResult = AirBoardQrEncoder.encode(content);
    this.qrModules = result.modules;
    this.drawQr();
  }

  private drawQr(): void {
    if (!this.qrCanvasReady || this.qrModules.length === 0) {
      return;
    }
    const context: CanvasRenderingContext2D = this.qrCanvasContext;
    const width: number = context.width;
    const height: number = context.height;
    if (width <= 0 || height <= 0) {
      return;
    }
    const count: number = this.qrModules.length;
    const quiet: number = 4;
    const total: number = count + quiet * 2;
    const moduleSize: number = Math.floor(Math.min(width, height) / total);
    const offsetX: number = (width - moduleSize * total) / 2;
    const offsetY: number = (height - moduleSize * total) / 2;
    context.fillStyle = '#FFFFFF';
    context.fillRect(0, 0, width, height);
    context.fillStyle = '#000000';
    for (let row = 0; row < count; row++) {
      for (let col = 0; col < count; col++) {
        if (this.qrModules[row][col]) {
          context.fillRect(offsetX + (col + quiet) * moduleSize, offsetY + (row + quiet) * moduleSize,
            moduleSize, moduleSize);
        }
      }
    }
  }

  private redraw(): void {
    if (!this.canvasReady) {
      return;
    }
    const context: CanvasRenderingContext2D = this.canvasContext;
    const width: number = context.width;
    const height: number = context.height;
    context.clearRect(0, 0, width, height);
    const strokes: AirBoardStroke[] = this.session.getAnnotationStore().getStrokes();
    AirBoardAnnotationRenderer.render(context, strokes, width, height);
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
