import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppSettings,
  CHROME_DESKTOP_UA,
  CHROME_MOBILE_UA,
  DarkModePreference,
  DeviceKind,
  OFFICIAL_DASHBOARD_URL,
  PairingUrlParser,
  ParsedPairingResult,
  RemoteDevice
} from '../model/RemoteDevice';
import { DeviceStore } from '../storage/DeviceStore';
import { ScannerService, ScanPairingOutcome } from '../service/ScannerService';
import { DownloadProgressInfo, FileTransferService } from '../service/FileTransferService';
import {
  STORAGE_BOTTOM_AVOID_VP,
  STORAGE_IS_DARK,
  STORAGE_KEYBOARD_VISIBLE,
  STORAGE_MAIN_WINDOW,
  STORAGE_PENDING_LINK,
  STORAGE_TOP_AVOID_VP
} from '../entryability/EntryAbility';
import { DeviceManagerSheet } from '../components/DeviceManagerSheet';
import { SettingsSheet } from '../components/SettingsSheet';

const DOMAIN: number = 0x0001;
const TAG: string = 'IndexPage';

@Entry
@Component
struct Index {
  private webController: webview.WebviewController = new webview.WebviewController();
  private popupController: webview.WebviewController = new webview.WebviewController();
  private pendingWindowHandler: ControllerHandler | null = null;
  private pendingPermissionRequest: PermissionRequest | null = null;
  private activeDownloadItem: webview.WebDownloadItem | null = null;
  private mainDownloadDelegate: webview.WebDownloadDelegate | null = null;
  private popupDownloadDelegate: webview.WebDownloadDelegate | null = null;
  private webAttached: boolean = false;
  private lastBackPressTime: number = 0;

  @StorageProp(STORAGE_TOP_AVOID_VP) topAvoidVp: number = 0;
  @StorageProp(STORAGE_BOTTOM_AVOID_VP) bottomAvoidVp: number = 0;
  @StorageProp(STORAGE_IS_DARK) systemIsDark: boolean = false;
  @StorageProp(STORAGE_KEYBOARD_VISIBLE) isKeyboardVisible: boolean = false;
  @StorageLink(STORAGE_PENDING_LINK) @Watch('onPendingDeepLinkChanged') pendingDeepLinkUrl: string = '';

  @State private devices: RemoteDevice[] = [];
  @State private activeDevice: RemoteDevice = RemoteDevice.createDefaultDashboard();
  @State private initialUrl: string = OFFICIAL_DASHBOARD_URL;
  @State private currentUrl: string = OFFICIAL_DASHBOARD_URL;
  @State private pageTitle: string = 'Antigravity Remote';

  @State private loadProgress: number = 0;
  @State private isLoading: boolean = true;
  @State private canGoBack: boolean = false;
  @State private canGoForward: boolean = false;
  @State private hasMainError: boolean = false;
  @State private errorInfo: string = '';
  @State private errorCode: number = 0;
  @State private failedUrl: string = '';

  @State private immersiveMode: boolean = true;
  @State private keepScreenOn: boolean = true;
  @State private useDesktopUA: boolean = false;
  @State private darkMode: DarkModePreference = DarkModePreference.SYSTEM;

  @State private showDeviceSheet: boolean = false;
  @State private showSettingsSheet: boolean = false;
  @State private showQuickMenu: boolean = false;
  @State private edgeHandleOffsetY: number = 0;
  private dragStartOffsetY: number = 0;
  @State private showPopupWeb: boolean = false;
  @State private popupTitle: string = '账号授权 / 外部窗口';

  @State private showPermissionDialog: boolean = false;
  @State private permissionOrigin: string = '';
  @State private permissionResources: string = '';

  @State private showDownloadBanner: boolean = false;
  @State private downloadPendingSave: boolean = false;
  @State private downloadFileName: string = '';
  @State private downloadTempPath: string = '';
  @State private downloadPercent: number = 0;
  @State private downloadSizeLabel: string = '';

  aboutToAppear(): void {
    const store: DeviceStore = DeviceStore.getInstance();
    this.devices = store.getDevices();
    this.activeDevice = store.getActiveDevice();
    this.initialUrl = this.activeDevice.url;
    this.currentUrl = this.activeDevice.url;

    const settings: AppSettings = store.getSettings();
    this.immersiveMode = settings.immersiveMode;
    this.keepScreenOn = settings.keepScreenOn;
    this.useDesktopUA = settings.useDesktopUA;
    this.darkMode = settings.darkMode;

    this.configureCookies();
    this.applyKeepScreenOn(this.keepScreenOn);
    this.syncStatusBarColor();
  }

  private configureCookies(): void {
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'configureCookies failed: %{public}s', JSON.stringify(err));
    }
  }

  private resolveUserAgent(): string {
    return this.useDesktopUA ? CHROME_DESKTOP_UA : CHROME_MOBILE_UA;
  }

  private resolveWebDarkMode(): WebDarkMode {
    if (this.darkMode === DarkModePreference.DARK) {
      return WebDarkMode.On;
    }
    if (this.darkMode === DarkModePreference.LIGHT) {
      return WebDarkMode.Off;
    }
    return WebDarkMode.Auto;
  }

  private syncStatusBarColor(): void {
    const win: window.Window | undefined = AppStorage.get<window.Window>(STORAGE_MAIN_WINDOW);
    if (!win) {
      return;
    }
    const useLightIcons: boolean =
      this.darkMode === DarkModePreference.DARK ||
      (this.darkMode === DarkModePreference.SYSTEM && this.systemIsDark);
    const barProps: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: useLightIcons ? '#F3F4F6' : '#111827',
      navigationBarContentColor: useLightIcons ? '#F3F4F6' : '#111827'
    };
    win.setWindowSystemBarProperties(barProps).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'syncStatusBarColor failed: %{public}s', err.message);
    });
  }

  private syncNavHistoryState(): void {
    if (!this.webAttached) {
      return;
    }
    try {
      this.canGoBack = this.webController.accessBackward();
      this.canGoForward = this.webController.accessForward();
    } catch (_err) {
      this.canGoBack = false;
      this.canGoForward = false;
    }
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 2000
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'showToast failed: %{public}s', JSON.stringify(err));
    }
  }

  private applyKeepScreenOn(keepOn: boolean): void {
    const win: window.Window | undefined = AppStorage.get<window.Window>(STORAGE_MAIN_WINDOW);
    if (win) {
      win.setWindowKeepScreenOn(keepOn).catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'setWindowKeepScreenOn failed: %{public}s', err.message);
      });
    }
  }

  private onPendingDeepLinkChanged(): void {
    if (this.pendingDeepLinkUrl && this.pendingDeepLinkUrl.trim().length > 0) {
      const incoming: string = this.pendingDeepLinkUrl.trim();
      this.pendingDeepLinkUrl = '';
      this.handleIncomingPairingUrl(incoming);
    }
  }

  private async handleIncomingPairingUrl(rawUrl: string): Promise<void> {
    const parsed: ParsedPairingResult = PairingUrlParser.parse(rawUrl);
    if (!parsed.valid) {
      this.showToast(parsed.errorMessage);
      return;
    }
    const store: DeviceStore = DeviceStore.getInstance();
    const device: RemoteDevice = await store.upsertFromPairing(parsed);
    this.devices = store.getDevices();
    this.activeDevice = device;
    this.navigateToUrl(device.url);
    this.showToast(`已载入配对设备：${device.name}`);
  }

  private navigateToUrl(url: string): void {
    this.hasMainError = false;
    this.errorInfo = '';
    this.errorCode = 0;
    this.currentUrl = url;
    if (this.webAttached) {
      try {
        this.webController.loadUrl(url);
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'loadUrl failed: %{public}s', JSON.stringify(err));
        this.showToast('加载地址失败，请重试');
      }
    } else {
      this.initialUrl = url;
    }
  }

  private async triggerQrScan(): Promise<void> {
    const hostContext: common.Context | undefined = this.getUIContext().getHostContext();
    if (!hostContext) {
      this.showToast('无法获取应用上下文');
      return;
    }
    const outcome: ScanPairingOutcome = await ScannerService.scanPairingQr(hostContext);
    if (outcome.cancelled) {
      return;
    }
    if (!outcome.success || outcome.parsed === null) {
      this.showToast(outcome.errorMessage.length > 0 ? outcome.errorMessage : '扫码失败');
      return;
    }
    const store: DeviceStore = DeviceStore.getInstance();
    const pairedDevice: RemoteDevice = await store.upsertFromPairing(outcome.parsed);
    this.devices = store.getDevices();
    this.activeDevice = pairedDevice;
    this.showDeviceSheet = false;
    this.navigateToUrl(pairedDevice.url);
    this.showToast(`扫码成功，正在连接：${pairedDevice.name}`);
  }

  private async selectDevice(device: RemoteDevice): Promise<void> {
    const store: DeviceStore = DeviceStore.getInstance();
    this.activeDevice = await store.setActiveDevice(device.id);
    this.devices = store.getDevices();
    this.showDeviceSheet = false;
    this.navigateToUrl(this.activeDevice.url);
  }

  private async saveManualDevice(
    id: string,
    name: string,
    url: string,
    kind: DeviceKind,
    notes: string
  ): Promise<void> {
    const store: DeviceStore = DeviceStore.getInstance();
    this.activeDevice = await store.upsertDevice(id, name, url, kind, notes, true);
    this.devices = store.getDevices();
    this.showDeviceSheet = false;
    this.navigateToUrl(this.activeDevice.url);
    this.showToast(`已保存并切换到：${this.activeDevice.name}`);
  }

  private async togglePinDevice(deviceId: string): Promise<void> {
    const store: DeviceStore = DeviceStore.getInstance();
    await store.togglePin(deviceId);
    this.devices = store.getDevices();
  }

  private async deleteDevice(deviceId: string): Promise<void> {
    const store: DeviceStore = DeviceStore.getInstance();
    const wasActive: boolean = this.activeDevice.id === deviceId;
    const removed: boolean = await store.removeDevice(deviceId);
    if (removed) {
      this.devices = store.getDevices();
      this.activeDevice = store.getActiveDevice();
      if (wasActive) {
        this.navigateToUrl(this.activeDevice.url);
      }
      this.showToast('已删除设备');
    }
  }

  private async updateSettings(updated: AppSettings): Promise<void> {
    const uaChanged: boolean = updated.useDesktopUA !== this.useDesktopUA;
    this.immersiveMode = updated.immersiveMode;
    this.keepScreenOn = updated.keepScreenOn;
    this.useDesktopUA = updated.useDesktopUA;
    this.darkMode = updated.darkMode;

    await DeviceStore.getInstance().saveSettings(updated);
    this.applyKeepScreenOn(this.keepScreenOn);
    this.syncStatusBarColor();

    if (uaChanged && this.webAttached) {
      try {
        this.webController.setCustomUserAgent(this.resolveUserAgent());
        this.webController.refresh();
        this.showToast(this.useDesktopUA ? '已切换桌面版 UA 并刷新' : '已切换移动版 UA 并刷新');
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'setCustomUserAgent failed: %{public}s', JSON.stringify(err));
      }
    }
  }

  private toggleImmersiveQuick(): void {
    const nextImmersive: boolean = !this.immersiveMode;
    this.updateSettings(
      new AppSettings(nextImmersive, this.keepScreenOn, this.useDesktopUA, this.darkMode)
    );
  }

  private reloadOrStopMainWeb(): void {
    if (!this.webAttached) {
      return;
    }
    if (this.isLoading) {
      try {
        this.webController.stop();
        this.isLoading = false;
      } catch (_err) {
        // Ignore stop failure
      }
      return;
    }
    this.hasMainError = false;
    this.errorInfo = '';
    try {
      this.webController.refresh();
    } catch (_err) {
      this.navigateToUrl(this.currentUrl);
    }
  }

  private navigateBackWeb(): void {
    if (!this.webAttached || !this.canGoBack) {
      return;
    }
    try {
      this.webController.backward();
      this.syncNavHistoryState();
    } catch (_err) {
      // Ignore
    }
  }

  private navigateForwardWeb(): void {
    if (!this.webAttached || !this.canGoForward) {
      return;
    }
    try {
      this.webController.forward();
      this.syncNavHistoryState();
    } catch (_err) {
      // Ignore
    }
  }

  private clearWebCache(): void {
    if (!this.webAttached) {
      return;
    }
    try {
      this.webController.removeCache(true);
      this.showToast('已清理网页缓存');
      this.isLoading = false;
      this.reloadOrStopMainWeb();
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'removeCache failed: %{public}s', JSON.stringify(err));
      this.showToast('清理缓存失败');
    }
  }

  private clearCookiesAndReload(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
      this.showSettingsSheet = false;
      this.showToast('已清除登录 Cookie，请重新登录 Google 账号');
      this.navigateToUrl(this.activeDevice.url);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'clearAllCookiesSync failed: %{public}s', JSON.stringify(err));
      this.showToast('清除登录态失败');
    }
  }

  private isTrustedPermissionOrigin(origin: string): boolean {
    const host: string = PairingUrlParser.extractHost(origin).toLowerCase();
    if (host.length === 0) {
      return false;
    }
    if (host === 'antigravity.google.com' || host === 'antigravity.google' || host.endsWith('.antigravity.google.com')) {
      return true;
    }
    for (let i = 0; i < this.devices.length; i++) {
      const savedHost: string = PairingUrlParser.extractHost(this.devices[i].url).toLowerCase();
      if (savedHost.length > 0 && savedHost === host) {
        return true;
      }
    }
    return false;
  }

  private attachDownloadDelegate(controller: webview.WebviewController, isPopup: boolean): void {
    const hostContext: common.Context | undefined = this.getUIContext().getHostContext();
    if (!hostContext) {
      return;
    }
    try {
      const delegate: webview.WebDownloadDelegate = FileTransferService.createDownloadDelegate(
        hostContext,
        {
          onProgress: (info: DownloadProgressInfo) => {
            this.showDownloadBanner = true;
            this.downloadPendingSave = false;
            this.downloadFileName = info.fileName;
            this.downloadTempPath = info.tempFilePath;
            this.downloadPercent = info.percent;
            if (info.totalBytes > 0) {
              this.downloadSizeLabel =
                `${FileTransferService.formatBytes(info.receivedBytes)} / ${FileTransferService.formatBytes(info.totalBytes)}`;
            } else {
              this.downloadSizeLabel = FileTransferService.formatBytes(info.receivedBytes);
            }
          },
          onFinished: (tempPath: string, fileName: string) => {
            this.showDownloadBanner = true;
            this.downloadPendingSave = true;
            this.downloadFileName = fileName;
            this.downloadTempPath = tempPath;
            this.downloadPercent = 100;
            if (isPopup && this.showPopupWeb) {
              this.closePopupWeb();
            }
            this.promptSaveDownloadedFile();
          },
          onFailed: (fileName: string, errorCode: number) => {
            this.showDownloadBanner = false;
            this.downloadPendingSave = false;
            this.downloadTempPath = '';
            this.showToast(`下载失败 (${fileName}, 错误码 ${errorCode})`);
          }
        },
        (item: webview.WebDownloadItem | null) => {
          this.activeDownloadItem = item;
        }
      );
      if (isPopup) {
        this.popupDownloadDelegate = delegate;
      } else {
        this.mainDownloadDelegate = delegate;
      }
      controller.setDownloadDelegate(delegate);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'attachDownloadDelegate failed: %{public}s', JSON.stringify(err));
    }
  }

  private async promptSaveDownloadedFile(): Promise<void> {
    const hostContext: common.Context | undefined = this.getUIContext().getHostContext();
    if (!hostContext || this.downloadTempPath.length === 0) {
      return;
    }
    const saved: boolean = await FileTransferService.saveTempFileToPhone(
      hostContext,
      this.downloadTempPath,
      this.downloadFileName
    );
    if (saved) {
      this.showDownloadBanner = false;
      this.downloadPendingSave = false;
      this.downloadTempPath = '';
      this.showToast(`已保存到手机文件管理：${this.downloadFileName}`);
    } else {
      this.showToast('未选择保存位置，可点击顶部提示条继续保存');
    }
  }

  private cancelOrDismissDownload(): void {
    if (this.activeDownloadItem !== null) {
      try {
        this.activeDownloadItem.cancel();
      } catch (_err) {
        // Ignore cancel failure
      }
      this.activeDownloadItem = null;
    }
    if (this.downloadTempPath.length > 0) {
      FileTransferService.cleanupTempFile(this.downloadTempPath);
      this.downloadTempPath = '';
    }
    this.showDownloadBanner = false;
    this.downloadPendingSave = false;
  }

  private closePopupWeb(): void {
    this.showPopupWeb = false;
    this.pendingWindowHandler = null;
  }

  onBackPress(): boolean {
    if (this.showPermissionDialog) {
      if (this.pendingPermissionRequest !== null) {
        this.pendingPermissionRequest.deny();
        this.pendingPermissionRequest = null;
      }
      this.showPermissionDialog = false;
      return true;
    }
    if (this.showPopupWeb) {
      try {
        if (this.popupController.accessBackward()) {
          this.popupController.backward();
          return true;
        }
      } catch (_err) {
        // Ignore and close popup
      }
      this.closePopupWeb();
      return true;
    }
    if (this.showQuickMenu) {
      this.showQuickMenu = false;
      return true;
    }
    if (this.showDeviceSheet) {
      this.showDeviceSheet = false;
      return true;
    }
    if (this.showSettingsSheet) {
      this.showSettingsSheet = false;
      return true;
    }
    if (this.webAttached) {
      try {
        if (this.webController.accessBackward()) {
          this.webController.backward();
          this.syncNavHistoryState();
          return true;
        }
      } catch (_err) {
        // Fall through to exit confirmation
      }
    }
    const now: number = Date.now();
    if (now - this.lastBackPressTime > 2000) {
      this.lastBackPressTime = now;
      this.showToast('再滑一次退出 Antigravity Remote');
      return true;
    }
    return false;
  }

  @Builder
  private buildDeviceSheetContent() {
    DeviceManagerSheet({
      devices: this.devices,
      activeDeviceId: this.activeDevice.id,
      onSelectDevice: (device: RemoteDevice) => {
        this.selectDevice(device);
      },
      onScanQr: () => {
        this.triggerQrScan();
      },
      onSaveDevice: (id: string, name: string, url: string, kind: DeviceKind, notes: string) => {
        this.saveManualDevice(id, name, url, kind, notes);
      },
      onTogglePin: (deviceId: string) => {
        this.togglePinDevice(deviceId);
      },
      onDeleteDevice: (deviceId: string) => {
        this.deleteDevice(deviceId);
      },
      onNotify: (msg: string) => {
        this.showToast(msg);
      },
      onClose: () => {
        this.showDeviceSheet = false;
      }
    })
  }

  @Builder
  private buildSettingsSheetContent() {
    SettingsSheet({
      immersiveMode: this.immersiveMode,
      keepScreenOn: this.keepScreenOn,
      useDesktopUA: this.useDesktopUA,
      darkMode: this.darkMode,
      currentUrl: this.currentUrl,
      onUpdateSettings: (updated: AppSettings) => {
        this.updateSettings(updated);
      },
      onReloadWeb: () => {
        this.showSettingsSheet = false;
        this.isLoading = false;
        this.reloadOrStopMainWeb();
      },
      onClearCache: () => {
        this.clearWebCache();
      },
      onClearCookies: () => {
        this.clearCookiesAndReload();
      },
      onClose: () => {
        this.showSettingsSheet = false;
      }
    })
  }

  @Builder
  private buildTopToolbar() {
    Column() {
      Row({ space: 8 }) {
        // Active device switcher pill
        Row({ space: 7 }) {
          Column()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(
              this.hasMainError
                ? $r('app.color.danger')
                : (this.isLoading ? $r('app.color.accent') : $r('app.color.success'))
            )

          Text(this.activeDevice.name)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text('▾')
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
        }
        .layoutWeight(1)
        .height(34)
        .padding({ left: 11, right: 11 })
        .backgroundColor($r('app.color.surface_subtle'))
        .borderRadius(17)
        .onClick(() => {
          this.showDeviceSheet = true;
        })

        // Quick QR scan pair button
        Button('扫码')
          .type(ButtonType.Normal)
          .height(34)
          .padding({ left: 12, right: 12 })
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor($r('app.color.accent'))
          .borderRadius(17)
          .onClick(() => {
            this.triggerQrScan();
          })

        // Quick immersive fullscreen toggle
        Button('全屏')
          .type(ButtonType.Normal)
          .height(34)
          .padding({ left: 10, right: 10 })
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(17)
          .onClick(() => {
            this.toggleImmersiveQuick();
          })
      }
      .width('100%')
      .height(48)
      .padding({ left: 14, right: 14 })
      .alignItems(VerticalAlign.Center)

      if (this.isLoading && this.loadProgress > 0 && this.loadProgress < 100) {
        Progress({ value: this.loadProgress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color($r('app.color.accent'))
          .backgroundColor(Color.Transparent)
      }
    }
    .width('100%')
    .padding({ top: this.topAvoidVp + 4, bottom: 2 })
    .backgroundColor($r('app.color.surface_bg'))
    .border({ width: { bottom: 0.5 }, color: $r('app.color.border_subtle') })
  }

  @Builder
  private buildBottomNavItem(label: string, enabled: boolean, onTap: () => void) {
    Column() {
      Text(label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(enabled ? $r('app.color.text_primary') : $r('app.color.border_subtle'))
    }
    .layoutWeight(1)
    .height(46)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      if (enabled) {
        onTap();
      }
    })
  }

  @Builder
  private buildPhoneBottomBar() {
    Row() {
      this.buildBottomNavItem('‹ 后退', this.canGoBack, () => {
        this.navigateBackWeb();
      })
      this.buildBottomNavItem('前进 ›', this.canGoForward, () => {
        this.navigateForwardWeb();
      })
      this.buildBottomNavItem('控制台', true, () => {
        this.navigateToUrl(this.activeDevice.url);
      })
      this.buildBottomNavItem(this.isLoading ? '停止' : '刷新', true, () => {
        this.reloadOrStopMainWeb();
      })
      this.buildBottomNavItem('设置', true, () => {
        this.showSettingsSheet = true;
      })
    }
    .width('100%')
    .padding({ top: 2, bottom: Math.max(this.bottomAvoidVp, 10) })
    .backgroundColor($r('app.color.surface_bg'))
    .border({ width: { top: 0.5 }, color: $r('app.color.border_subtle') })
  }

  @Builder
  private buildImmersiveEdgeHandle() {
    // Slim right-edge docked handle positioned vertically around screen middle (never covers top avatar or bottom input)
    Row() {
      Column()
        .width(4)
        .height(22)
        .borderRadius(2)
        .backgroundColor($r('app.color.accent'))
    }
    .width(28)
    .height(56)
    .padding({ left: 8, right: 6 })
    .justifyContent(FlexAlign.Start)
    .alignItems(VerticalAlign.Center)
    .backgroundColor($r('app.color.surface_bg'))
    .borderRadius({ topLeft: 18, bottomLeft: 18, topRight: 0, bottomRight: 0 })
    .border({
      width: { left: 1, top: 1, bottom: 1, right: 0 },
      color: $r('app.color.border_subtle')
    })
    .shadow({ radius: 12, color: '#28000000', offsetX: -2, offsetY: 2 })
    .opacity(0.92)
    .zIndex(20)
    .translate({ y: this.edgeHandleOffsetY })
    .onClick(() => {
      this.showQuickMenu = true;
    })
    .gesture(
      PanGesture({ direction: PanDirection.Vertical, distance: 12 })
        .onActionStart(() => {
          this.dragStartOffsetY = this.edgeHandleOffsetY;
        })
        .onActionUpdate((event: GestureEvent) => {
          const nextY: number = this.dragStartOffsetY + event.offsetY;
          if (nextY < -180) {
            this.edgeHandleOffsetY = -180;
          } else if (nextY > 180) {
            this.edgeHandleOffsetY = 180;
          } else {
            this.edgeHandleOffsetY = nextY;
          }
        })
    )
  }

  @Builder
  private buildQuickMenuButton(label: string, accent: boolean, onTap: () => void) {
    Button(label)
      .layoutWeight(1)
      .height(42)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(accent ? Color.White : $r('app.color.text_primary'))
      .backgroundColor(accent ? $r('app.color.accent') : $r('app.color.surface_subtle'))
      .borderRadius(12)
      .onClick(() => {
        this.showQuickMenu = false;
        onTap();
      })
  }

  @Builder
  private buildQuickMenuOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#55000000')
        .onClick(() => {
          this.showQuickMenu = false;
        })

      Column({ space: 12 }) {
        Column()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor($r('app.color.border_subtle'))
          .margin({ bottom: 2 })

        Row({ space: 8 }) {
          Column()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(
              this.hasMainError
                ? $r('app.color.danger')
                : (this.isLoading ? $r('app.color.accent') : $r('app.color.success'))
            )

          Text(this.activeDevice.name)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text('关闭')
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: 8, top: 4, bottom: 4 })
            .onClick(() => {
              this.showQuickMenu = false;
            })
        }
        .width('100%')

        Row({ space: 10 }) {
          this.buildQuickMenuButton('扫码配对', true, () => {
            this.triggerQrScan();
          })
          this.buildQuickMenuButton('切换 / 管理设备', false, () => {
            this.showDeviceSheet = true;
          })
        }
        .width('100%')

        Row({ space: 10 }) {
          this.buildQuickMenuButton(this.isLoading ? '停止加载' : '刷新页面', false, () => {
            this.reloadOrStopMainWeb();
          })
          this.buildQuickMenuButton('控制台主页', false, () => {
            this.navigateToUrl(this.activeDevice.url);
          })
        }
        .width('100%')

        Row({ space: 10 }) {
          this.buildQuickMenuButton('显示上下工具栏', false, () => {
            this.toggleImmersiveQuick();
          })
          this.buildQuickMenuButton('更多设置', false, () => {
            this.showSettingsSheet = true;
          })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: Math.max(this.bottomAvoidVp, 16) + 12 })
      .backgroundColor($r('app.color.surface_bg'))
      .borderRadius({ topLeft: 22, topRight: 22 })
      .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: -4 })
    }
    .width('100%')
    .height('100%')
    .zIndex(30)
  }

  @Builder
  private buildErrorOverlay() {
    Column({ space: 14 }) {
      Text('无法连接到 Antigravity 控制台')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))

      Text(`错误码：${this.errorCode}${this.errorInfo.length > 0 ? ` (${this.errorInfo})` : ''}`)
        .fontSize(13)
        .fontColor($r('app.color.danger'))

      if (this.failedUrl.length > 0) {
        Text(`失败地址：${this.failedUrl}`)
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      Text('请确认：\n1. 鸿蒙原生侧网络/代理已放行本应用（若仅在卓易通/特定浏览器内连 Google，原生 App 仍会报 -102 拒绝连接）；\n2. 手机可直连或通过系统 VPN 访问 accounts.google.com 与 antigravity.google.com；\n3. 桌面端 Antigravity 已开启 Remote Control。')
        .fontSize(13)
        .lineHeight(20)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Start)
        .width('100%')
        .padding(14)
        .backgroundColor($r('app.color.surface_subtle'))
        .borderRadius(12)

      Row({ space: 10 }) {
        Button('重新加载')
          .layoutWeight(1)
          .height(44)
          .fontSize(14)
          .fontColor(Color.White)
          .backgroundColor($r('app.color.accent'))
          .borderRadius(12)
          .onClick(() => {
            this.isLoading = false;
            this.reloadOrStopMainWeb();
          })

        Button('切换设备 / 扫码')
          .layoutWeight(1)
          .height(44)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(12)
          .onClick(() => {
            this.showDeviceSheet = true;
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(22)
    .backgroundColor($r('app.color.surface_bg'))
    .borderRadius(20)
    .border({ width: 1, color: $r('app.color.border_subtle') })
    .shadow({ radius: 24, color: '#26000000', offsetX: 0, offsetY: 8 })
  }

  @Builder
  private buildPopupWebOverlay() {
    Column() {
      Row({ space: 10 }) {
        Text(this.popupTitle)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button('关闭窗口')
          .type(ButtonType.Normal)
          .height(32)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(10)
          .onClick(() => {
            this.closePopupWeb();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.topAvoidVp + 10, bottom: 10 })
      .backgroundColor($r('app.color.surface_bg'))
      .border({ width: { bottom: 0.5 }, color: $r('app.color.border_subtle') })

      Web({ src: '', controller: this.popupController })
        .width('100%')
        .layoutWeight(1)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .mixedMode(MixedMode.None)
        .keyboardAvoidMode(WebKeyboardAvoidMode.RESIZE_CONTENT)
        .darkMode(this.resolveWebDarkMode())
        .onControllerAttached(() => {
          try {
            this.popupController.setCustomUserAgent(this.resolveUserAgent());
            this.attachDownloadDelegate(this.popupController, true);
            if (this.pendingWindowHandler !== null) {
              this.pendingWindowHandler.setWebController(this.popupController);
              this.pendingWindowHandler = null;
            }
          } catch (err) {
            hilog.error(DOMAIN, TAG, 'popup attach failed: %{public}s', JSON.stringify(err));
          }
        })
        .onTitleReceive((event) => {
          if (event && event.title && event.title.length > 0) {
            this.popupTitle = event.title;
          }
        })
        .onWindowExit(() => {
          this.closePopupWeb();
        })
    }
    .width('100%')
    .height('100%')
    .padding({ bottom: this.isKeyboardVisible ? 0 : this.bottomAvoidVp })
    .backgroundColor($r('app.color.page_bg'))
  }

  @Builder
  private buildPermissionOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')

      Column({ space: 14 }) {
        Text('网页权限请求')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')

        Text(`来源：${this.permissionOrigin}\n请求权限：${this.permissionResources}`)
          .fontSize(13)
          .lineHeight(20)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')

        Row({ space: 10 }) {
          Button('拒绝')
            .layoutWeight(1)
            .height(42)
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.surface_subtle'))
            .borderRadius(12)
            .onClick(() => {
              if (this.pendingPermissionRequest !== null) {
                this.pendingPermissionRequest.deny();
                this.pendingPermissionRequest = null;
              }
              this.showPermissionDialog = false;
            })

          Button('允许')
            .layoutWeight(1)
            .height(42)
            .fontSize(14)
            .fontColor(Color.White)
            .backgroundColor($r('app.color.accent'))
            .borderRadius(12)
            .onClick(() => {
              if (this.pendingPermissionRequest !== null) {
                const resources: string[] = this.pendingPermissionRequest.getAccessibleResource();
                this.pendingPermissionRequest.grant(resources);
                this.pendingPermissionRequest = null;
              }
              this.showPermissionDialog = false;
            })
        }
        .width('100%')
      }
      .width('86%')
      .padding(20)
      .backgroundColor($r('app.color.surface_bg'))
      .borderRadius(18)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private buildDownloadBanner() {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(this.downloadPendingSave ? `已下载：${this.downloadFileName}` : `正在下载：${this.downloadFileName}`)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (this.downloadPendingSave) {
          Text('点击右侧「保存到手机」写入文件管理')
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        } else {
          Row({ space: 8 }) {
            Progress({ value: this.downloadPercent, total: 100, type: ProgressType.Linear })
              .layoutWeight(1)
              .height(4)
              .color($r('app.color.accent'))
            Text(`${this.downloadPercent}%${this.downloadSizeLabel.length > 0 ? ` · ${this.downloadSizeLabel}` : ''}`)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
        }
      }
      .layoutWeight(1)

      if (this.downloadPendingSave) {
        Button('保存到手机')
          .type(ButtonType.Normal)
          .height(32)
          .padding({ left: 10, right: 10 })
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor($r('app.color.accent'))
          .borderRadius(10)
          .onClick(() => {
            this.promptSaveDownloadedFile();
          })
      }

      Button(this.downloadPendingSave ? '关闭' : '取消')
        .type(ButtonType.Normal)
        .height(32)
        .padding({ left: 10, right: 10 })
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .backgroundColor($r('app.color.surface_subtle'))
        .borderRadius(10)
        .onClick(() => {
          this.cancelOrDismissDownload();
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor($r('app.color.surface_bg'))
    .border({ width: { bottom: 0.5 }, color: $r('app.color.border_subtle') })
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
      Column() {
        if (!this.immersiveMode) {
          this.buildTopToolbar()
        } else {
          // Seamless status bar spacer matching Antigravity header surface
          Column()
            .width('100%')
            .height(this.topAvoidVp)
            .backgroundColor($r('app.color.surface_bg'))
        }

        if (this.showDownloadBanner) {
          this.buildDownloadBanner()
        }

        Stack({ alignContent: Alignment.Center }) {
          Web({ src: this.initialUrl, controller: this.webController })
            .width('100%')
            .height('100%')
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .fileAccess(true)
            .mediaPlayGestureAccess(false)
            .multiWindowAccess(true)
            .metaViewport(true)
            .zoomAccess(false)
            .overScrollMode(OverScrollMode.NEVER)
            .keyboardAvoidMode(WebKeyboardAvoidMode.RESIZE_CONTENT)
            .mixedMode(MixedMode.None)
            .darkMode(this.resolveWebDarkMode())
            .forceDarkAccess(false)
            .onControllerAttached(() => {
              this.webAttached = true;
              try {
                this.webController.setCustomUserAgent(this.resolveUserAgent());
              } catch (err) {
                hilog.warn(DOMAIN, TAG, 'setCustomUserAgent on attach failed: %{public}s', JSON.stringify(err));
              }
              this.attachDownloadDelegate(this.webController, false);
              if (this.pendingDeepLinkUrl && this.pendingDeepLinkUrl.trim().length > 0) {
                this.onPendingDeepLinkChanged();
              }
            })
            .onShowFileSelector((event) => {
              if (!event) {
                return false;
              }
              const hostContext: common.Context | undefined = this.getUIContext().getHostContext();
              if (!hostContext) {
                event.result.handleFileList([]);
                return true;
              }
              FileTransferService.handleWebFileSelector(hostContext, event);
              return true;
            })
            .onPageBegin((event) => {
              this.isLoading = true;
              this.hasMainError = false;
              if (event && event.url) {
                this.currentUrl = event.url;
              }
              this.syncNavHistoryState();
            })
            .onProgressChange((event) => {
              if (event) {
                this.loadProgress = event.newProgress;
              }
            })
            .onPageEnd((event) => {
              this.isLoading = false;
              this.loadProgress = 100;
              if (event && event.url) {
                this.currentUrl = event.url;
              }
              this.syncNavHistoryState();
              webview.WebCookieManager.saveCookieAsync().catch((err: Error) => {
                hilog.warn(DOMAIN, TAG, 'saveCookieAsync warning: %{public}s', err.message);
              });
            })
            .onRefreshAccessedHistory(() => {
              this.syncNavHistoryState();
            })
            .onTitleReceive((event) => {
              if (event && event.title && event.title.trim().length > 0) {
                this.pageTitle = event.title.trim();
              }
            })
            .onErrorReceive((event) => {
              if (event && event.request && event.request.isMainFrame()) {
                this.isLoading = false;
                this.hasMainError = true;
                this.errorCode = event.error.getErrorCode();
                this.errorInfo = event.error.getErrorInfo();
                this.failedUrl = event.request.getRequestUrl();
              }
            })
            .onWindowNew((event) => {
              if (!event) {
                return;
              }
              this.popupController = new webview.WebviewController();
              this.pendingWindowHandler = event.handler;
              this.popupTitle = event.targetUrl && event.targetUrl.length > 0 ? event.targetUrl : '账号授权窗口';
              this.showPopupWeb = true;
            })
            .onPermissionRequest((event) => {
              if (!event || !event.request) {
                return;
              }
              const origin: string = event.request.getOrigin();
              if (!this.isTrustedPermissionOrigin(origin)) {
                hilog.warn(DOMAIN, TAG, 'Denied web permission from untrusted origin: %{public}s', origin);
                event.request.deny();
                this.showToast('已自动拦截非受信任域名的网页权限请求');
                return;
              }
              this.pendingPermissionRequest = event.request;
              this.permissionOrigin = origin;
              this.permissionResources = event.request.getAccessibleResource().join(', ');
              this.showPermissionDialog = true;
            })

          if (this.hasMainError) {
            this.buildErrorOverlay()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ bottom: (this.immersiveMode && !this.isKeyboardVisible) ? this.bottomAvoidVp : 0 })

        // Thumb-friendly bottom bar for phone; auto-hides while soft keyboard is open or in immersive mode
        if (!this.immersiveMode && !this.isKeyboardVisible) {
          this.buildPhoneBottomBar()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.surface_bg'))

      if (this.immersiveMode && !this.showPopupWeb && !this.isKeyboardVisible && !this.showQuickMenu) {
        this.buildImmersiveEdgeHandle()
      }

      if (this.showQuickMenu) {
        this.buildQuickMenuOverlay()
      }

      if (this.showPopupWeb) {
        this.buildPopupWebOverlay()
      }

      if (this.showPermissionDialog) {
        this.buildPermissionOverlay()
      }

      // Dedicated anchor nodes so each bindSheet has its own host (prevents ArkUI bindSheet overwrite)
      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showDeviceSheet, this.buildDeviceSheetContent(), {
          height: SheetSize.LARGE,
          dragBar: true,
          showClose: false,
          backgroundColor: $r('app.color.page_bg')
        })

      Column()
        .width(0)
        .height(0)
        .bindSheet($$this.showSettingsSheet, this.buildSettingsSheetContent(), {
          height: SheetSize.LARGE,
          dragBar: true,
          showClose: false,
          backgroundColor: $r('app.color.page_bg')
        })
    }
    .width('100%')
    .height('100%')
  }
}
