import { describe, it, expect } from '@ohos/hypium';
import { AirBoardHttpRequest } from '../main/ets/net/HttpRequest';

export default function httpRequestParserTest() {
  describe('httpRequestParserTest', () => {
    it('parsesGetRequestWithQueryAndHeaders', 0, () => {
      const raw: string = 'GET /frame.jpg?t=123 HTTP/1.1\r\nHost: 10.0.2.15:8080\r\nAccept: image/jpeg\r\n\r\n';
      const request: AirBoardHttpRequest | null = AirBoardHttpRequest.parseHeaderText(raw);
      expect(request !== null).assertTrue();
      if (request !== null) {
        expect(request.method).assertEqual('GET');
        expect(request.path).assertEqual('/frame.jpg');
        expect(request.query).assertEqual('t=123');
        expect(request.version).assertEqual('HTTP/1.1');
        expect(request.getHeader('host')).assertEqual('10.0.2.15:8080');
        expect(request.getHeader('accept')).assertEqual('image/jpeg');
      }
    });

    it('parsesRootPathWithoutQuery', 0, () => {
      const raw: string = 'GET / HTTP/1.1\nHost: localhost\n\n';
      const request: AirBoardHttpRequest | null = AirBoardHttpRequest.parseHeaderText(raw);
      expect(request !== null).assertTrue();
      if (request !== null) {
        expect(request.path).assertEqual('/');
        expect(request.query).assertEqual('');
      }
    });

    it('rejectsMalformedRequestLine', 0, () => {
      const request: AirBoardHttpRequest | null = AirBoardHttpRequest.parseHeaderText('BADLINE\r\n\r\n');
      expect(request === null).assertTrue();
    });

    it('rejectsNonHttpVersion', 0, () => {
      const request: AirBoardHttpRequest | null = AirBoardHttpRequest.parseHeaderText('GET /abc 1.1\r\n\r\n');
      expect(request === null).assertTrue();
    });
  });
}
