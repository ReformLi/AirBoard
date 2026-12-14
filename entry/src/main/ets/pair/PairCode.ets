export class AirBoardPairCode {
  static readonly LENGTH: number = 6;

  static generate(): string {
    const value: number = Math.floor(Math.random() * 1000000);
    return value.toString().padStart(AirBoardPairCode.LENGTH, '0');
  }

  static isValidFormat(code: string): boolean {
    if (code.length !== AirBoardPairCode.LENGTH) {
      return false;
    }
    for (let i = 0; i < code.length; i++) {
      const charCode: number = code.charCodeAt(i);
      if (charCode < 48 || charCode > 57) {
        return false;
      }
    }
    return true;
  }
}
