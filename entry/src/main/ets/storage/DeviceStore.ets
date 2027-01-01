import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppSettings,
  AppSettingsRecord,
  DEFAULT_DEVICE_ID,
  DeviceKind,
  ParsedPairingResult,
  RemoteDevice,
  RemoteDeviceRecord
} from '../model/RemoteDevice';

const DOMAIN: number = 0x0001;
const TAG: string = 'DeviceStore';
const STORE_NAME: string = 'antigravity_remote_prefs';
const KEY_DEVICES: string = 'devices_json';
const KEY_ACTIVE_ID: string = 'active_device_id';
const KEY_SETTINGS: string = 'settings_json';

export class DeviceStore {
  private static instance: DeviceStore | null = null;
  private pref: preferences.Preferences | null = null;
  private devices: RemoteDevice[] = [];
  private activeDeviceId: string = DEFAULT_DEVICE_ID;
  private settings: AppSettings = new AppSettings();
  private initialized: boolean = false;

  static getInstance(): DeviceStore {
    if (DeviceStore.instance === null) {
      DeviceStore.instance = new DeviceStore();
    }
    return DeviceStore.instance;
  }

  async init(context: common.Context): Promise<void> {
    if (this.initialized) {
      return;
    }
    try {
      this.pref = await preferences.getPreferences(context, STORE_NAME);
      await this.loadFromDisk();
      this.initialized = true;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to initialize preferences: %{public}s', JSON.stringify(err));
      this.ensureDefaultDevice();
      this.initialized = true;
    }
  }

  private async loadFromDisk(): Promise<void> {
    if (this.pref === null) {
      this.ensureDefaultDevice();
      return;
    }
    try {
      const rawDevices: preferences.ValueType = await this.pref.get(KEY_DEVICES, '');
      if (typeof rawDevices === 'string' && rawDevices.length > 0) {
        const parsed: RemoteDeviceRecord[] = JSON.parse(rawDevices) as RemoteDeviceRecord[];
        this.devices = parsed.map((rec: RemoteDeviceRecord) => RemoteDevice.fromRecord(rec));
      }

      const rawActive: preferences.ValueType = await this.pref.get(KEY_ACTIVE_ID, DEFAULT_DEVICE_ID);
      if (typeof rawActive === 'string' && rawActive.length > 0) {
        this.activeDeviceId = rawActive;
      }

      const rawSettings: preferences.ValueType = await this.pref.get(KEY_SETTINGS, '');
      if (typeof rawSettings === 'string' && rawSettings.length > 0) {
        const parsedSettings: AppSettingsRecord = JSON.parse(rawSettings) as AppSettingsRecord;
        this.settings = AppSettings.fromRecord(parsedSettings);
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to parse stored data: %{public}s', JSON.stringify(err));
    }
    this.ensureDefaultDevice();
  }

  private ensureDefaultDevice(): void {
    const hasDefault: boolean = this.devices.some((item: RemoteDevice) => item.id === DEFAULT_DEVICE_ID);
    if (!hasDefault) {
      this.devices.unshift(RemoteDevice.createDefaultDashboard());
    }
    const activeExists: boolean = this.devices.some((item: RemoteDevice) => item.id === this.activeDeviceId);
    if (!activeExists && this.devices.length > 0) {
      this.activeDeviceId = this.devices[0].id;
    }
  }

  private async persist(): Promise<void> {
    if (this.pref === null) {
      return;
    }
    try {
      const records: RemoteDeviceRecord[] = this.devices.map((item: RemoteDevice) => item.toRecord());
      await this.pref.put(KEY_DEVICES, JSON.stringify(records));
      await this.pref.put(KEY_ACTIVE_ID, this.activeDeviceId);
      await this.pref.put(KEY_SETTINGS, JSON.stringify(this.settings.toRecord()));
      await this.pref.flush();
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to persist preferences: %{public}s', JSON.stringify(err));
    }
  }

  getDevices(): RemoteDevice[] {
    const sorted: RemoteDevice[] = [...this.devices];
    sorted.sort((a: RemoteDevice, b: RemoteDevice) => {
      if (a.pinned !== b.pinned) {
        return a.pinned ? -1 : 1;
      }
      if (a.builtIn !== b.builtIn) {
        return a.builtIn ? -1 : 1;
      }
      return b.lastConnectedAt - a.lastConnectedAt;
    });
    return sorted;
  }

  getActiveDevice(): RemoteDevice {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === this.activeDeviceId) {
        return this.devices[i];
      }
    }
    this.ensureDefaultDevice();
    return this.devices[0];
  }

  getSettings(): AppSettings {
    return this.settings;
  }

  async setActiveDevice(deviceId: string): Promise<RemoteDevice> {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === deviceId) {
        this.activeDeviceId = deviceId;
        this.devices[i].lastConnectedAt = Date.now();
        await this.persist();
        return this.devices[i];
      }
    }
    return this.getActiveDevice();
  }

  async upsertDevice(
    id: string,
    name: string,
    url: string,
    kind: DeviceKind,
    notes: string,
    activate: boolean = true
  ): Promise<RemoteDevice> {
    const cleanName: string = name.trim().length > 0 ? name.trim() : 'Antigravity 设备';
    const now: number = Date.now();

    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === id) {
        this.devices[i].name = cleanName;
        this.devices[i].url = url;
        this.devices[i].kind = kind;
        this.devices[i].notes = notes;
        if (activate) {
          this.devices[i].lastConnectedAt = now;
          this.activeDeviceId = this.devices[i].id;
        }
        await this.persist();
        return this.devices[i];
      }
    }

    const newId: string = id.length > 0 ? id : `dev-${now}-${Math.floor(Math.random() * 10000)}`;
    const created: RemoteDevice = new RemoteDevice(
      newId,
      cleanName,
      url,
      kind,
      false,
      false,
      false,
      now,
      notes
    );
    this.devices.push(created);
    if (activate) {
      this.activeDeviceId = created.id;
    }
    await this.persist();
    return created;
  }

  async upsertFromPairing(parsed: ParsedPairingResult, customName: string = ''): Promise<RemoteDevice> {
    const now: number = Date.now();
    // Reuse existing entry if exact URL already saved
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].url === parsed.normalizedUrl) {
        if (customName.trim().length > 0) {
          this.devices[i].name = customName.trim();
        }
        this.devices[i].lastConnectedAt = now;
        this.activeDeviceId = this.devices[i].id;
        await this.persist();
        return this.devices[i];
      }
    }
    const name: string = customName.trim().length > 0 ? customName.trim() : parsed.suggestedName;
    return this.upsertDevice('', name, parsed.normalizedUrl, parsed.kind, '扫码/链接配对添加', true);
  }

  async togglePin(deviceId: string): Promise<void> {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === deviceId) {
        this.devices[i].pinned = !this.devices[i].pinned;
        await this.persist();
        return;
      }
    }
  }

  async removeDevice(deviceId: string): Promise<boolean> {
    const idx: number = this.devices.findIndex((item: RemoteDevice) => item.id === deviceId);
    if (idx < 0 || this.devices[idx].builtIn) {
      return false;
    }
    this.devices.splice(idx, 1);
    if (this.activeDeviceId === deviceId) {
      this.activeDeviceId = DEFAULT_DEVICE_ID;
    }
    this.ensureDefaultDevice();
    await this.persist();
    return true;
  }

  async saveSettings(updated: AppSettings): Promise<void> {
    this.settings = updated;
    await this.persist();
  }
}
