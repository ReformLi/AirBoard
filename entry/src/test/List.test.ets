import localUnitTest from './LocalUnit.test';
import httpRequestParserTest from './HttpRequestParser.test';

export default function testsuite() {
  localUnitTest();
  httpRequestParserTest();
}
