export enum DeviceKind {
  REMOTE_CONTROL = 'remote_control',
  CLI_HUB = 'cli_hub',
  CUSTOM = 'custom'
}

export enum DarkModePreference {
  SYSTEM = 'system',
  DARK = 'dark',
  LIGHT = 'light'
}

export const OFFICIAL_DASHBOARD_URL: string = 'https://antigravity.google.com';
export const DEFAULT_DEVICE_ID: string = 'official-dashboard';

// Standard Chrome UA without "; wv" marker so Google Sign-In works cleanly in ArkWeb.
export const CHROME_MOBILE_UA: string =
  'Mozilla/5.0 (Linux; Android 15; Pixel 9 Pro) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Mobile Safari/537.36';

export const CHROME_DESKTOP_UA: string =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36';

export interface RemoteDeviceRecord {
  id: string;
  name: string;
  url: string;
  kind: string;
  pinned: boolean;
  builtIn: boolean;
  desktopUA: boolean;
  lastConnectedAt: number;
  notes: string;
}

export class RemoteDevice {
  id: string;
  name: string;
  url: string;
  kind: DeviceKind;
  pinned: boolean;
  builtIn: boolean;
  desktopUA: boolean;
  lastConnectedAt: number;
  notes: string;

  constructor(
    id: string,
    name: string,
    url: string,
    kind: DeviceKind,
    pinned: boolean = false,
    builtIn: boolean = false,
    desktopUA: boolean = false,
    lastConnectedAt: number = 0,
    notes: string = ''
  ) {
    this.id = id;
    this.name = name;
    this.url = url;
    this.kind = kind;
    this.pinned = pinned;
    this.builtIn = builtIn;
    this.desktopUA = desktopUA;
    this.lastConnectedAt = lastConnectedAt;
    this.notes = notes;
  }

  toRecord(): RemoteDeviceRecord {
    return {
      id: this.id,
      name: this.name,
      url: this.url,
      kind: this.kind,
      pinned: this.pinned,
      builtIn: this.builtIn,
      desktopUA: this.desktopUA,
      lastConnectedAt: this.lastConnectedAt,
      notes: this.notes
    };
  }

  static fromRecord(record: RemoteDeviceRecord): RemoteDevice {
    let kind: DeviceKind = DeviceKind.CUSTOM;
    if (record.kind === DeviceKind.REMOTE_CONTROL) {
      kind = DeviceKind.REMOTE_CONTROL;
    } else if (record.kind === DeviceKind.CLI_HUB) {
      kind = DeviceKind.CLI_HUB;
    }
    return new RemoteDevice(
      record.id,
      record.name,
      record.url,
      kind,
      record.pinned,
      record.builtIn,
      record.desktopUA,
      record.lastConnectedAt,
      record.notes
    );
  }

  static createDefaultDashboard(): RemoteDevice {
    return new RemoteDevice(
      DEFAULT_DEVICE_ID,
      '官方 Remote Control 控制台',
      OFFICIAL_DASHBOARD_URL,
      DeviceKind.REMOTE_CONTROL,
      true,
      true,
      false,
      Date.now(),
      '登录同一 Google 账号后可切换所有已开启 Remote Control 的桌面设备'
    );
  }
}

export interface AppSettingsRecord {
  immersiveMode: boolean;
  keepScreenOn: boolean;
  useDesktopUA: boolean;
  darkMode: string;
}

export class AppSettings {
  immersiveMode: boolean;
  keepScreenOn: boolean;
  useDesktopUA: boolean;
  darkMode: DarkModePreference;

  constructor(
    immersiveMode: boolean = true,
    keepScreenOn: boolean = true,
    useDesktopUA: boolean = false,
    darkMode: DarkModePreference = DarkModePreference.SYSTEM
  ) {
    this.immersiveMode = immersiveMode;
    this.keepScreenOn = keepScreenOn;
    this.useDesktopUA = useDesktopUA;
    this.darkMode = darkMode;
  }

  toRecord(): AppSettingsRecord {
    return {
      immersiveMode: this.immersiveMode,
      keepScreenOn: this.keepScreenOn,
      useDesktopUA: this.useDesktopUA,
      darkMode: this.darkMode
    };
  }

  static fromRecord(record: AppSettingsRecord): AppSettings {
    let mode: DarkModePreference = DarkModePreference.SYSTEM;
    if (record.darkMode === DarkModePreference.DARK) {
      mode = DarkModePreference.DARK;
    } else if (record.darkMode === DarkModePreference.LIGHT) {
      mode = DarkModePreference.LIGHT;
    }
    return new AppSettings(
      record.immersiveMode,
      record.keepScreenOn,
      record.useDesktopUA,
      mode
    );
  }
}

export interface ParsedPairingResult {
  valid: boolean;
  normalizedUrl: string;
  suggestedName: string;
  kind: DeviceKind;
  errorMessage: string;
}

export class PairingUrlParser {
  static parse(rawInput: string): ParsedPairingResult {
    const trimmed: string = rawInput.trim();
    if (trimmed.length === 0) {
      return {
        valid: false,
        normalizedUrl: '',
        suggestedName: '',
        kind: DeviceKind.CUSTOM,
        errorMessage: '链接不能为空'
      };
    }

    let candidate: string = trimmed;
    if (!candidate.startsWith('https://') && !candidate.startsWith('http://')) {
      if (candidate.startsWith('antigravity.google.com') || candidate.startsWith('antigravity.google')) {
        candidate = `https://${candidate}`;
      } else if (candidate.startsWith('localhost') || candidate.startsWith('127.0.0.1')) {
        candidate = `http://${candidate}`;
      } else {
        candidate = `https://${candidate}`;
      }
    }

    const host: string = PairingUrlParser.extractHost(candidate);
    if (host.length === 0) {
      return {
        valid: false,
        normalizedUrl: '',
        suggestedName: '',
        kind: DeviceKind.CUSTOM,
        errorMessage: '无法识别有效的服务器地址，请检查链接格式'
      };
    }

    const lowerHost: string = host.toLowerCase();
    const isOfficialHost: boolean =
      lowerHost === 'antigravity.google.com' ||
      lowerHost === 'antigravity.google' ||
      lowerHost.endsWith('.antigravity.google.com');

    if (isOfficialHost) {
      const normalizedUrl: string = candidate.replace(/^http:\/\//i, 'https://');
      const suggestedName: string = PairingUrlParser.extractOfficialLabel(normalizedUrl);
      return {
        valid: true,
        normalizedUrl: normalizedUrl,
        suggestedName: suggestedName,
        kind: DeviceKind.REMOTE_CONTROL,
        errorMessage: ''
      };
    }

    // Desktop Antigravity QR codes often wrap the pairing URL inside Google AccountChooser:
    // https://accounts.google.com/AccountChooser?Email=...&continue=https%3A%2F%2Fantigravity.google.com%2Fr%2F...
    if (lowerHost === 'accounts.google.com') {
      const continueUrl: string = PairingUrlParser.extractQueryParam(candidate, 'continue');
      if (continueUrl.length > 0) {
        const innerHost: string = PairingUrlParser.extractHost(continueUrl).toLowerCase();
        if (innerHost === 'antigravity.google.com' || innerHost === 'antigravity.google') {
          return {
            valid: true,
            normalizedUrl: candidate.replace(/^http:\/\//i, 'https://'),
            suggestedName: PairingUrlParser.extractOfficialLabel(continueUrl),
            kind: DeviceKind.REMOTE_CONTROL,
            errorMessage: ''
          };
        }
      }
    }

    const isCliHub: boolean = candidate.includes('#t=') || lowerHost.includes(':4400') || lowerHost.startsWith('localhost');
    return {
      valid: true,
      normalizedUrl: candidate,
      suggestedName: isCliHub ? `CLI Hub (${host})` : `桌面端 (${host})`,
      kind: isCliHub ? DeviceKind.CLI_HUB : DeviceKind.CUSTOM,
      errorMessage: ''
    };
  }

  static extractHost(url: string): string {
    const schemeIndex: number = url.indexOf('://');
    if (schemeIndex < 0) {
      return '';
    }
    const afterScheme: string = url.substring(schemeIndex + 3);
    let endIdx: number = afterScheme.length;
    const slashIdx: number = afterScheme.indexOf('/');
    const queryIdx: number = afterScheme.indexOf('?');
    const hashIdx: number = afterScheme.indexOf('#');
    if (slashIdx >= 0 && slashIdx < endIdx) {
      endIdx = slashIdx;
    }
    if (queryIdx >= 0 && queryIdx < endIdx) {
      endIdx = queryIdx;
    }
    if (hashIdx >= 0 && hashIdx < endIdx) {
      endIdx = hashIdx;
    }
    return afterScheme.substring(0, endIdx).trim();
  }

  private static extractQueryParam(url: string, key: string): string {
    const qIdx: number = url.indexOf('?');
    if (qIdx < 0) {
      return '';
    }
    let queryPart: string = url.substring(qIdx + 1);
    const hashIdx: number = queryPart.indexOf('#');
    if (hashIdx >= 0) {
      queryPart = queryPart.substring(0, hashIdx);
    }
    const pairs: string[] = queryPart.split('&');
    const prefix: string = `${key}=`;
    for (let i = 0; i < pairs.length; i++) {
      if (pairs[i].startsWith(prefix)) {
        const rawVal: string = pairs[i].substring(prefix.length);
        try {
          return decodeURIComponent(rawVal);
        } catch (_err) {
          return rawVal;
        }
      }
    }
    return '';
  }

  private static extractOfficialLabel(url: string): string {
    const lowerUrl: string = url.toLowerCase();
    const rIdx: number = lowerUrl.indexOf('/r/');
    const remoteIdx: number = lowerUrl.indexOf('/remote/');
    let codeSegment: string = '';

    if (rIdx >= 0) {
      codeSegment = url.substring(rIdx + 3);
    } else if (remoteIdx >= 0) {
      codeSegment = url.substring(remoteIdx + 8);
    }

    if (codeSegment.length > 0) {
      const stopChars: string[] = ['/', '?', '#'];
      let cut: number = codeSegment.length;
      for (let i = 0; i < stopChars.length; i++) {
        const idx: number = codeSegment.indexOf(stopChars[i]);
        if (idx >= 0 && idx < cut) {
          cut = idx;
        }
      }
      const token: string = codeSegment.substring(0, cut).trim();
      if (token.length > 0) {
        const shortId: string = token.length > 10 ? token.substring(0, 10) : token;
        return `配对桌面 (${shortId})`;
      }
    }
    return 'Antigravity 桌面设备';
  }

  static getKindLabel(kind: DeviceKind): string {
    if (kind === DeviceKind.REMOTE_CONTROL) {
      return '官方 Remote';
    }
    if (kind === DeviceKind.CLI_HUB) {
      return 'CLI --hub';
    }
    return '自定义入口';
  }
}
