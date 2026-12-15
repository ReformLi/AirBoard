import { util } from '@kit.ArkTS';

export class AirBoardQrResult {
  size: number = 0;
  modules: boolean[][] = [];
}

const GF_EXP: number[] = [];
const GF_LOG: number[] = [];

function buildGfTables(): void {
  let x: number = 1;
  for (let i = 0; i < 255; i++) {
    GF_EXP[i] = x;
    GF_LOG[x] = i;
    x <<= 1;
    if ((x & 0x100) !== 0) {
      x ^= 0x11D;
    }
  }
  for (let i = 255; i < 512; i++) {
    GF_EXP[i] = GF_EXP[i - 255];
  }
}

const V_TOTAL: number[] = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346];
const V_EC: number[] = [0, 7, 10, 15, 20, 26, 18, 20, 24, 30, 18];
const V_G1_COUNT: number[] = [0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2];
const V_G1_DATA: number[] = [0, 19, 34, 55, 80, 108, 68, 78, 97, 116, 68];
const V_G2_COUNT: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2];
const V_G2_DATA: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 69];
const ALIGN: number[][] = [
  [], [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]
];

const BCH_G15: number = 0x537;
const BCH_G15_MASK: number = 0x5412;
const BCH_G18: number = 0x1F25;

export class AirBoardQrEncoder {
  static encode(text: string): AirBoardQrResult {
    if (GF_EXP.length === 0) {
      buildGfTables();
    }
    const result: AirBoardQrResult = new AirBoardQrResult();
    const encoder: util.TextEncoder = new util.TextEncoder();
    const bytes: Uint8Array = encoder.encodeInto(text);
    const version: number = AirBoardQrEncoder.chooseVersion(bytes.length);
    if (version < 1) {
      return result;
    }
    const dataCw: number[] = AirBoardQrEncoder.buildDataCodewords(bytes, version);
    const codewords: number[] = AirBoardQrEncoder.interleave(dataCw, version);
    let best: number[][] = [];
    let bestPenalty: number = Number.MAX_SAFE_INTEGER;
    for (let mask = 0; mask < 8; mask++) {
      const m: number[][] = AirBoardQrEncoder.buildMask(version, codewords, mask);
      const p: number = AirBoardQrEncoder.penalty(m);
      if (p < bestPenalty) {
        bestPenalty = p;
        best = m;
      }
    }
    result.size = best.length;
    result.modules = AirBoardQrEncoder.toBooleanMatrix(best);
    return result;
  }

  private static dataCodewordCount(version: number): number {
    return V_G1_COUNT[version] * V_G1_DATA[version] + V_G2_COUNT[version] * V_G2_DATA[version];
  }

  private static chooseVersion(byteLength: number): number {
    for (let v = 1; v <= 10; v++) {
      const header: number = 4 + (v < 10 ? 8 : 16);
      if (header + 8 * byteLength <= AirBoardQrEncoder.dataCodewordCount(v) * 8) {
        return v;
      }
    }
    return 0;
  }

  private static gfMul(a: number, b: number): number {
    if (a === 0 || b === 0) {
      return 0;
    }
    return GF_EXP[GF_LOG[a] + GF_LOG[b]];
  }

  private static polyMul(a: number[], b: number[]): number[] {
    const r: number[] = [];
    const len: number = a.length + b.length - 1;
    for (let i = 0; i < len; i++) {
      r.push(0);
    }
    for (let i = 0; i < a.length; i++) {
      for (let j = 0; j < b.length; j++) {
        r[i + j] ^= AirBoardQrEncoder.gfMul(a[i], b[j]);
      }
    }
    return r;
  }

  private static rsGenerator(n: number): number[] {
    let g: number[] = [1];
    for (let i = 0; i < n; i++) {
      g = AirBoardQrEncoder.polyMul(g, [1, GF_EXP[i]]);
    }
    return g;
  }

  private static rsEncode(data: number[], ecLen: number): number[] {
    const gen: number[] = AirBoardQrEncoder.rsGenerator(ecLen);
    const res: number[] = [];
    for (let i = 0; i < data.length + ecLen; i++) {
      res.push(i < data.length ? data[i] : 0);
    }
    for (let i = 0; i < data.length; i++) {
      const coef: number = res[i];
      if (coef !== 0) {
        for (let j = 0; j < gen.length; j++) {
          res[i + j] ^= AirBoardQrEncoder.gfMul(gen[j], coef);
        }
      }
    }
    const ec: number[] = [];
    for (let i = data.length; i < res.length; i++) {
      ec.push(res[i]);
    }
    return ec;
  }

  private static buildDataCodewords(bytes: Uint8Array, version: number): number[] {
    const countBits: number = version < 10 ? 8 : 16;
    const bits: number[] = [];
    AirBoardQrEncoder.pushBits(bits, 0b0100, 4);
    AirBoardQrEncoder.pushBits(bits, bytes.length, countBits);
    for (let i = 0; i < bytes.length; i++) {
      AirBoardQrEncoder.pushBits(bits, bytes[i], 8);
    }
    const capacity: number = AirBoardQrEncoder.dataCodewordCount(version) * 8;
    const term: number = Math.min(4, capacity - bits.length);
    for (let i = 0; i < term; i++) {
      bits.push(0);
    }
    while (bits.length % 8 !== 0) {
      bits.push(0);
    }
    const cw: number[] = [];
    for (let i = 0; i < bits.length; i += 8) {
      let b: number = 0;
      for (let k = 0; k < 8; k++) {
        b = (b << 1) | bits[i + k];
      }
      cw.push(b);
    }
    const pads: number[] = [0xEC, 0x11];
    let pi: number = 0;
    const target: number = AirBoardQrEncoder.dataCodewordCount(version);
    while (cw.length < target) {
      cw.push(pads[pi]);
      pi ^= 1;
    }
    return cw;
  }

  private static pushBits(bits: number[], value: number, len: number): void {
    for (let i = len - 1; i >= 0; i--) {
      bits.push((value >> i) & 1);
    }
  }

  private static interleave(dataCw: number[], version: number): number[] {
    const ecLen: number = V_EC[version];
    const blockData: number[][] = [];
    const blockEc: number[][] = [];
    let offset: number = 0;
    offset = AirBoardQrEncoder.appendBlocks(blockData, blockEc, dataCw, offset,
      V_G1_COUNT[version], V_G1_DATA[version], ecLen);
    offset = AirBoardQrEncoder.appendBlocks(blockData, blockEc, dataCw, offset,
      V_G2_COUNT[version], V_G2_DATA[version], ecLen);
    let maxData: number = 0;
    for (let b = 0; b < blockData.length; b++) {
      if (blockData[b].length > maxData) {
        maxData = blockData[b].length;
      }
    }
    const out: number[] = [];
    for (let i = 0; i < maxData; i++) {
      for (let b = 0; b < blockData.length; b++) {
        if (i < blockData[b].length) {
          out.push(blockData[b][i]);
        }
      }
    }
    for (let i = 0; i < ecLen; i++) {
      for (let b = 0; b < blockEc.length; b++) {
        out.push(blockEc[b][i]);
      }
    }
    return out;
  }

  private static appendBlocks(blockData: number[][], blockEc: number[][], dataCw: number[],
    start: number, count: number, dataLen: number, ecLen: number): number {
    let offset: number = start;
    for (let b = 0; b < count; b++) {
      const data: number[] = [];
      for (let i = 0; i < dataLen; i++) {
        data.push(dataCw[offset]);
        offset++;
      }
      blockData.push(data);
      blockEc.push(AirBoardQrEncoder.rsEncode(data, ecLen));
    }
    return offset;
  }

  private static bchDigit(data: number): number {
    let digit: number = 0;
    let value: number = data;
    while (value !== 0) {
      digit++;
      value >>>= 1;
    }
    return digit;
  }

  private static bchTypeInfo(data: number): number {
    let d: number = data << 10;
    while (AirBoardQrEncoder.bchDigit(d) - AirBoardQrEncoder.bchDigit(BCH_G15) >= 0) {
      d ^= (BCH_G15 << (AirBoardQrEncoder.bchDigit(d) - AirBoardQrEncoder.bchDigit(BCH_G15)));
    }
    return ((data << 10) | d) ^ BCH_G15_MASK;
  }

  private static bchTypeNumber(version: number): number {
    let d: number = version << 12;
    while (AirBoardQrEncoder.bchDigit(d) - AirBoardQrEncoder.bchDigit(BCH_G18) >= 0) {
      d ^= (BCH_G18 << (AirBoardQrEncoder.bchDigit(d) - AirBoardQrEncoder.bchDigit(BCH_G18)));
    }
    return (version << 12) | d;
  }

  private static getMask(pattern: number, i: number, j: number): boolean {
    switch (pattern) {
      case 0:
        return (i + j) % 2 === 0;
      case 1:
        return i % 2 === 0;
      case 2:
        return j % 3 === 0;
      case 3:
        return (i + j) % 3 === 0;
      case 4:
        return (Math.floor(i / 2) + Math.floor(j / 3)) % 2 === 0;
      case 5:
        return ((i * j) % 2 + (i * j) % 3) === 0;
      case 6:
        return (((i * j) % 2 + (i * j) % 3) % 2) === 0;
      default:
        return (((i * j) % 3 + (i + j) % 2) % 2) === 0;
    }
  }

  private static newMatrix(size: number): number[][] {
    const m: number[][] = [];
    for (let r = 0; r < size; r++) {
      const row: number[] = [];
      for (let c = 0; c < size; c++) {
        row.push(-1);
      }
      m.push(row);
    }
    return m;
  }

  private static placeFinder(m: number[][], r: number, c: number): void {
    const size: number = m.length;
    for (let dr = -1; dr <= 7; dr++) {
      for (let dc = -1; dc <= 7; dc++) {
        const rr: number = r + dr;
        const cc: number = c + dc;
        if (rr < 0 || cc < 0 || rr >= size || cc >= size) {
          continue;
        }
        const inFinder: boolean = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
        let dark: boolean = false;
        if (inFinder) {
          dark = (dr === 0 || dr === 6 || dc === 0 || dc === 6) ||
            (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4);
        }
        m[rr][cc] = dark ? 1 : 0;
      }
    }
  }

  private static placeFunctionPatterns(m: number[][], version: number): void {
    const size: number = m.length;
    AirBoardQrEncoder.placeFinder(m, 0, 0);
    AirBoardQrEncoder.placeFinder(m, 0, size - 7);
    AirBoardQrEncoder.placeFinder(m, size - 7, 0);
    for (let i = 8; i < size - 8; i++) {
      const dark: number = i % 2 === 0 ? 1 : 0;
      m[6][i] = dark;
      m[i][6] = dark;
    }
    const pos: number[] = ALIGN[version];
    for (let a = 0; a < pos.length; a++) {
      for (let b = 0; b < pos.length; b++) {
        const r: number = pos[a];
        const c: number = pos[b];
        if (r <= 7 && c <= 7) {
          continue;
        }
        if (r <= 7 && c >= size - 8) {
          continue;
        }
        if (r >= size - 8 && c <= 7) {
          continue;
        }
        for (let dr = -2; dr <= 2; dr++) {
          for (let dc = -2; dc <= 2; dc++) {
            const dark: number = Math.max(Math.abs(dr), Math.abs(dc)) !== 1 ? 1 : 0;
            m[r + dr][c + dc] = dark;
          }
        }
      }
    }
  }

  private static placeTypeInfo(m: number[][], mask: number): void {
    const size: number = m.length;
    const data: number = (0b01 << 3) | mask;
    const bits: number = AirBoardQrEncoder.bchTypeInfo(data);
    for (let i = 0; i < 15; i++) {
      const mod: number = ((bits >> i) & 1) === 1 ? 1 : 0;
      if (i < 6) {
        m[i][8] = mod;
      } else if (i < 8) {
        m[i + 1][8] = mod;
      } else {
        m[size - 15 + i][8] = mod;
      }
    }
    for (let i = 0; i < 15; i++) {
      const mod: number = ((bits >> i) & 1) === 1 ? 1 : 0;
      if (i < 8) {
        m[8][size - i - 1] = mod;
      } else if (i < 9) {
        m[8][15 - i] = mod;
      } else {
        m[8][15 - i - 1] = mod;
      }
    }
    m[size - 8][8] = 1;
  }

  private static placeTypeNumber(m: number[][], version: number): void {
    if (version < 7) {
      return;
    }
    const size: number = m.length;
    const bits: number = AirBoardQrEncoder.bchTypeNumber(version);
    for (let i = 0; i < 18; i++) {
      const mod: number = ((bits >> i) & 1) === 1 ? 1 : 0;
      m[Math.floor(i / 3)][i % 3 + size - 11] = mod;
    }
    for (let i = 0; i < 18; i++) {
      const mod: number = ((bits >> i) & 1) === 1 ? 1 : 0;
      m[i % 3 + size - 11][Math.floor(i / 3)] = mod;
    }
  }

  private static mapData(m: number[][], codewords: number[], mask: number): void {
    const size: number = m.length;
    let inc: number = -1;
    let row: number = size - 1;
    let bitIndex: number = 7;
    let byteIndex: number = 0;
    for (let col = size - 1; col > 0; col -= 2) {
      if (col === 6) {
        col--;
      }
      let going: boolean = true;
      while (going) {
        for (let c = 0; c < 2; c++) {
          if (m[row][col - c] === -1) {
            let dark: boolean = false;
            if (byteIndex < codewords.length) {
              dark = ((codewords[byteIndex] >>> bitIndex) & 1) === 1;
            }
            if (AirBoardQrEncoder.getMask(mask, row, col - c)) {
              dark = !dark;
            }
            m[row][col - c] = dark ? 1 : 0;
            bitIndex--;
            if (bitIndex === -1) {
              byteIndex++;
              bitIndex = 7;
            }
          }
        }
        row += inc;
        if (row < 0 || row >= size) {
          row -= inc;
          inc = -inc;
          going = false;
        }
      }
    }
  }

  private static penalty(m: number[][]): number {
    const size: number = m.length;
    let lost: number = 0;
    for (let row = 0; row < size; row++) {
      for (let col = 0; col < size; col++) {
        let same: number = 0;
        const dark: boolean = m[row][col] === 1;
        for (let r = -1; r <= 1; r++) {
          if (row + r < 0 || row + r >= size) {
            continue;
          }
          for (let c = -1; c <= 1; c++) {
            if (col + c < 0 || col + c >= size) {
              continue;
            }
            if (r === 0 && c === 0) {
              continue;
            }
            if (dark === (m[row + r][col + c] === 1)) {
              same++;
            }
          }
        }
        if (same > 5) {
          lost += 3 + same - 5;
        }
      }
    }
    for (let row = 0; row < size - 1; row++) {
      for (let col = 0; col < size - 1; col++) {
        let count: number = 0;
        if (m[row][col] === 1) count++;
        if (m[row + 1][col] === 1) count++;
        if (m[row][col + 1] === 1) count++;
        if (m[row + 1][col + 1] === 1) count++;
        if (count === 0 || count === 4) {
          lost += 3;
        }
      }
    }
    for (let row = 0; row < size; row++) {
      for (let col = 0; col < size - 6; col++) {
        if (m[row][col] === 1 && m[row][col + 1] === 0 && m[row][col + 2] === 1 &&
          m[row][col + 3] === 1 && m[row][col + 4] === 1 && m[row][col + 5] === 0 &&
          m[row][col + 6] === 1) {
          lost += 40;
        }
      }
    }
    for (let col = 0; col < size; col++) {
      for (let row = 0; row < size - 6; row++) {
        if (m[row][col] === 1 && m[row + 1][col] === 0 && m[row + 2][col] === 1 &&
          m[row + 3][col] === 1 && m[row + 4][col] === 1 && m[row + 5][col] === 0 &&
          m[row + 6][col] === 1) {
          lost += 40;
        }
      }
    }
    let darkCount: number = 0;
    for (let row = 0; row < size; row++) {
      for (let col = 0; col < size; col++) {
        if (m[row][col] === 1) {
          darkCount++;
        }
      }
    }
    const ratio: number = Math.abs((100 * darkCount) / size / size - 50) / 5;
    lost += ratio * 10;
    return lost;
  }

  private static buildMask(version: number, codewords: number[], mask: number): number[][] {
    const size: number = 17 + 4 * version;
    const m: number[][] = AirBoardQrEncoder.newMatrix(size);
    AirBoardQrEncoder.placeFunctionPatterns(m, version);
    AirBoardQrEncoder.placeTypeInfo(m, mask);
    AirBoardQrEncoder.placeTypeNumber(m, version);
    AirBoardQrEncoder.mapData(m, codewords, mask);
    return m;
  }

  private static toBooleanMatrix(m: number[][]): boolean[][] {
    const rows: boolean[][] = [];
    for (let r = 0; r < m.length; r++) {
      const row: boolean[] = [];
      for (let c = 0; c < m[r].length; c++) {
        row.push(m[r][c] === 1);
      }
      rows.push(row);
    }
    return rows;
  }
}
