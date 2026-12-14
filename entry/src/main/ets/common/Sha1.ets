export class AirBoardSha1 {
  private static readonly BLOCK_SIZE: number = 64;

  static digest(message: Uint8Array): Uint8Array {
    const blockCount: number = Math.floor((message.length + 9 + AirBoardSha1.BLOCK_SIZE - 1) /
      AirBoardSha1.BLOCK_SIZE);
    const padded: Uint8Array = new Uint8Array(blockCount * AirBoardSha1.BLOCK_SIZE);
    padded.set(message, 0);
    padded[message.length] = 0x80;

    const bitLength: number = message.length * 8;
    const lengthOffset: number = padded.length - 8;
    const high: number = Math.floor(bitLength / 0x100000000);
    const low: number = bitLength % 0x100000000;
    padded[lengthOffset] = (high >>> 24) & 0xFF;
    padded[lengthOffset + 1] = (high >>> 16) & 0xFF;
    padded[lengthOffset + 2] = (high >>> 8) & 0xFF;
    padded[lengthOffset + 3] = high & 0xFF;
    padded[lengthOffset + 4] = (low >>> 24) & 0xFF;
    padded[lengthOffset + 5] = (low >>> 16) & 0xFF;
    padded[lengthOffset + 6] = (low >>> 8) & 0xFF;
    padded[lengthOffset + 7] = low & 0xFF;

    const state: number[] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    const words: number[] = new Array<number>(80).fill(0);

    for (let offset = 0; offset < padded.length; offset += AirBoardSha1.BLOCK_SIZE) {
      for (let i = 0; i < 16; i++) {
        const base: number = offset + i * 4;
        words[i] = (((padded[base] << 24) | (padded[base + 1] << 16) |
          (padded[base + 2] << 8) | padded[base + 3]) >>> 0);
      }
      for (let i = 16; i < 80; i++) {
        words[i] = AirBoardSha1.rotateLeft(words[i - 3] ^ words[i - 8] ^ words[i - 14] ^ words[i - 16], 1);
      }

      let a: number = state[0];
      let b: number = state[1];
      let c: number = state[2];
      let d: number = state[3];
      let e: number = state[4];

      for (let i = 0; i < 80; i++) {
        let f: number = 0;
        let k: number = 0;
        if (i < 20) {
          f = (b & c) | ((~b) & d);
          k = 0x5A827999;
        } else if (i < 40) {
          f = b ^ c ^ d;
          k = 0x6ED9EBA1;
        } else if (i < 60) {
          f = (b & c) | (b & d) | (c & d);
          k = 0x8F1BBCDC;
        } else {
          f = b ^ c ^ d;
          k = 0xCA62C1D6;
        }
        const temp: number = (AirBoardSha1.rotateLeft(a, 5) + f + e + k + words[i]) >>> 0;
        e = d;
        d = c;
        c = AirBoardSha1.rotateLeft(b, 30);
        b = a;
        a = temp;
      }

      state[0] = (state[0] + a) >>> 0;
      state[1] = (state[1] + b) >>> 0;
      state[2] = (state[2] + c) >>> 0;
      state[3] = (state[3] + d) >>> 0;
      state[4] = (state[4] + e) >>> 0;
    }

    const output: Uint8Array = new Uint8Array(20);
    for (let i = 0; i < 5; i++) {
      const value: number = state[i];
      output[i * 4] = (value >>> 24) & 0xFF;
      output[i * 4 + 1] = (value >>> 16) & 0xFF;
      output[i * 4 + 2] = (value >>> 8) & 0xFF;
      output[i * 4 + 3] = value & 0xFF;
    }
    return output;
  }

  private static rotateLeft(value: number, bits: number): number {
    return ((value << bits) | (value >>> (32 - bits))) >>> 0;
  }
}
