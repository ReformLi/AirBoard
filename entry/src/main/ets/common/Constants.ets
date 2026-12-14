export class AirBoardConstants {
  static readonly SERVER_PORT_START: number = 8080;
  static readonly SERVER_PORT_END: number = 8090;
  static readonly SERVER_ADDRESS: string = '0.0.0.0';
  static readonly SERVER_FAMILY_IPV4: number = 1;
  static readonly REQUEST_READ_TIMEOUT_MS: number = 5000;
  static readonly MAX_REQUEST_BYTES: number = 16384;
  static readonly FRAME_INTERVAL_MS: number = 300;
  static readonly FRAME_DEMAND_WINDOW_MS: number = 3000;
  static readonly FRAME_WATCHDOG_MS: number = 8000;
  static readonly DEFAULT_FRAME_QUALITY: number = 70;
  static readonly DEFAULT_FRAME_WIDTH: number = 720;
  static readonly DEFAULT_FRAME_HEIGHT: number = 1280;
  static readonly RAW_INDEX_HTML: string = 'www/index.html';
  static readonly RAW_PLACEHOLDER_JPEG: string = 'www/placeholder.jpg';
  static readonly ROUTE_INDEX: string = '/';
  static readonly ROUTE_INDEX_HTML: string = '/index.html';
  static readonly ROUTE_PLACEHOLDER: string = '/placeholder.jpg';
  static readonly ROUTE_FRAME: string = '/frame.jpg';
  static readonly ROUTE_STATUS: string = '/status';
}
