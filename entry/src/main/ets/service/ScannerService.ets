import { scanBarcode, scanCore } from '@kit.ScanKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PairingUrlParser, ParsedPairingResult } from '../model/RemoteDevice';

const DOMAIN: number = 0x0001;
const TAG: string = 'ScannerService';
const SCAN_CANCEL_CODE: number = 1000500002;

export interface ScanPairingOutcome {
  cancelled: boolean;
  success: boolean;
  rawValue: string;
  parsed: ParsedPairingResult | null;
  errorMessage: string;
}

export class ScannerService {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Multimedia.Scan.ScanBarcode');
    } catch (_err) {
      return false;
    }
  }

  static async scanPairingQr(context: common.Context): Promise<ScanPairingOutcome> {
    if (!ScannerService.isSupported()) {
      return {
        cancelled: false,
        success: false,
        rawValue: '',
        parsed: null,
        errorMessage: '当前设备不支持系统扫码能力，请改用「粘贴配对链接」'
      };
    }

    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: true
    };

    try {
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
      const rawValue: string = result.originalValue ? result.originalValue.trim() : '';
      if (rawValue.length === 0) {
        return {
          cancelled: false,
          success: false,
          rawValue: '',
          parsed: null,
          errorMessage: '未识别到有效二维码内容'
        };
      }

      const parsed: ParsedPairingResult = PairingUrlParser.parse(rawValue);
      if (!parsed.valid) {
        return {
          cancelled: false,
          success: false,
          rawValue: rawValue,
          parsed: parsed,
          errorMessage: parsed.errorMessage
        };
      }

      return {
        cancelled: false,
        success: true,
        rawValue: rawValue,
        parsed: parsed,
        errorMessage: ''
      };
    } catch (err) {
      const businessErr: BusinessError = err as BusinessError;
      if (businessErr.code === SCAN_CANCEL_CODE) {
        return {
          cancelled: true,
          success: false,
          rawValue: '',
          parsed: null,
          errorMessage: ''
        };
      }
      hilog.error(DOMAIN, TAG, 'ScanKit failed: code=%{public}d, msg=%{public}s',
        businessErr.code ?? -1, businessErr.message ?? 'unknown');
      return {
        cancelled: false,
        success: false,
        rawValue: '',
        parsed: null,
        errorMessage: '当前设备或预览器不支持扫码，请改用「粘贴配对链接」'
      };
    }
  }
}
