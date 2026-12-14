export class AirBoardBytes {
  static concat(first: Uint8Array, second: Uint8Array): Uint8Array {
    const merged: Uint8Array = new Uint8Array(first.length + second.length);
    merged.set(first, 0);
    merged.set(second, first.length);
    return merged;
  }

  static indexOfSequence(source: Uint8Array, pattern: number[]): number {
    if (pattern.length === 0 || source.length < pattern.length) {
      return -1;
    }
    const limit: number = source.length - pattern.length;
    for (let i = 0; i <= limit; i++) {
      let matched: boolean = true;
      for (let j = 0; j < pattern.length; j++) {
        if (source[i + j] !== pattern[j]) {
          matched = false;
          break;
        }
      }
      if (matched) {
        return i;
      }
    }
    return -1;
  }
}
