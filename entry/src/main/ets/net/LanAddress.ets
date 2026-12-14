import { connection } from '@kit.NetworkKit';
import { AirBoardLogger } from '../common/Logger';

export class AirBoardLanAddress {
  static async getLocalIpv4(): Promise<string> {
    try {
      const handle: connection.NetHandle = await connection.getDefaultNet();
      if (handle.netId === 0) {
        AirBoardLogger.warn('no default network available');
        return '';
      }
      const properties: connection.ConnectionProperties = await connection.getConnectionProperties(handle);
      for (const link of properties.linkAddresses) {
        const family: number = link.address.family ?? 0;
        const ip: string = link.address.address ?? '';
        if (family === 1 && !ip.startsWith('127.') && ip.length > 0) {
          return ip;
        }
      }
      AirBoardLogger.warn('no ipv4 address found on default network');
      return '';
    } catch (error) {
      AirBoardLogger.warn('failed to read local network address');
      return '';
    }
  }
}
