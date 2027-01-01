import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, KeyboardAvoidMode, window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { DeviceStore } from '../storage/DeviceStore';

const DOMAIN: number = 0x0001;
const TAG: string = 'EntryAbility';

export const STORAGE_TOP_AVOID_VP: string = 'topAvoidHeightVp';
export const STORAGE_BOTTOM_AVOID_VP: string = 'bottomAvoidHeightVp';
export const STORAGE_IS_DARK: string = 'isDarkColorMode';
export const STORAGE_PENDING_LINK: string = 'pendingDeepLinkUrl';
export const STORAGE_MAIN_WINDOW: string = 'mainWindowInstance';
export const STORAGE_KEYBOARD_VISIBLE: string = 'isKeyboardVisible';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate, reason=%{public}d', launchParam.launchReason);
    try {
      webview.WebviewController.initializeWebEngine();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'initializeWebEngine warning: %{public}s', JSON.stringify(err));
    }

    const isDark: boolean = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>(STORAGE_IS_DARK, isDark);
    AppStorage.setOrCreate<number>(STORAGE_TOP_AVOID_VP, 38);
    AppStorage.setOrCreate<number>(STORAGE_BOTTOM_AVOID_VP, 24);
    AppStorage.setOrCreate<boolean>(STORAGE_KEYBOARD_VISIBLE, false);
    this.captureIncomingUri(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onNewWant, reason=%{public}d', launchParam.launchReason);
    this.captureIncomingUri(want);
  }

  private captureIncomingUri(want: Want): void {
    if (want.uri && want.uri.trim().length > 0) {
      hilog.info(DOMAIN, TAG, 'Captured incoming pairing link');
      AppStorage.setOrCreate<string>(STORAGE_PENDING_LINK, want.uri.trim());
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>(STORAGE_IS_DARK, isDark);
    this.applySystemBarStyle(isDark);
  }

  async onWindowStageCreate(windowStage: window.WindowStage): Promise<void> {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageCreate');
    await DeviceStore.getInstance().init(this.context);

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setColorMode failed: %{public}s', JSON.stringify(err));
    }

    try {
      const win: window.Window = await windowStage.getMainWindow();
      this.mainWindow = win;
      AppStorage.setOrCreate<window.Window>(STORAGE_MAIN_WINDOW, win);

      await win.setWindowLayoutFullScreen(true);
      const keepOn: boolean = DeviceStore.getInstance().getSettings().keepScreenOn;
      await win.setWindowKeepScreenOn(keepOn);

      const isDark: boolean = AppStorage.get<boolean>(STORAGE_IS_DARK) ?? false;
      this.applySystemBarStyle(isDark);

      // Compute avoid areas immediately using display density (does not depend on UIContext)
      this.syncAvoidAreas(win);

      win.on('avoidAreaChange', () => {
        this.syncAvoidAreas(win);
      });
      win.on('keyboardHeightChange', (heightPx: number) => {
        AppStorage.setOrCreate<boolean>(STORAGE_KEYBOARD_VISIBLE, heightPx > 0);
      });
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to configure window immersion: %{public}s', JSON.stringify(err));
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load Index page: %{public}s', JSON.stringify(err));
        return;
      }
      if (this.mainWindow !== null) {
        // Re-sync after loadContent when UIContext and window layout are fully attached
        this.syncAvoidAreas(this.mainWindow);
        try {
          this.mainWindow.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
        } catch (avoidErr) {
          hilog.warn(DOMAIN, TAG, 'setKeyboardAvoidMode failed: %{public}s', JSON.stringify(avoidErr));
        }
      }
      hilog.info(DOMAIN, TAG, 'Loaded Index page successfully');
    });
  }

  private pxToVpSafe(win: window.Window, px: number): number {
    if (px <= 0) {
      return 0;
    }
    try {
      return win.getUIContext().px2vp(px);
    } catch (_err) {
      try {
        const density: number = display.getDefaultDisplaySync().densityPixels;
        if (density > 0) {
          return px / density;
        }
      } catch (_displayErr) {
        // Fallback density ~3.0 for flagship phones
      }
      return px / 3.0;
    }
  }

  private syncAvoidAreas(win: window.Window): void {
    try {
      const statusArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const cutoutArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const navArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);

      const statusTopPx: number = statusArea.topRect.height;
      const cutoutBottomPx: number =
        cutoutArea.topRect.height > 0 ? (cutoutArea.topRect.top + cutoutArea.topRect.height) : 0;
      const topPx: number = Math.max(statusTopPx, cutoutBottomPx);
      const bottomPx: number = Math.max(navArea.bottomRect.height, statusArea.bottomRect.height);

      const topVp: number = Math.ceil(this.pxToVpSafe(win, topPx));
      const bottomVp: number = Math.ceil(this.pxToVpSafe(win, bottomPx));

      AppStorage.setOrCreate<number>(STORAGE_TOP_AVOID_VP, topVp);
      AppStorage.setOrCreate<number>(STORAGE_BOTTOM_AVOID_VP, bottomVp);
      hilog.info(DOMAIN, TAG, 'syncAvoidAreas topPx=%{public}d topVp=%{public}d bottomPx=%{public}d bottomVp=%{public}d',
        topPx, topVp, bottomPx, bottomVp);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'syncAvoidAreas failed: %{public}s', JSON.stringify(err));
    }
  }

  private applySystemBarStyle(isDark: boolean): void {
    if (this.mainWindow === null) {
      return;
    }
    const barProps: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: isDark ? '#F3F4F6' : '#111827',
      navigationBarContentColor: isDark ? '#F3F4F6' : '#111827'
    };
    this.mainWindow.setWindowSystemBarProperties(barProps).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'setWindowSystemBarProperties failed: %{public}s', err.message);
    });
  }

  onWindowStageDestroy(): void {
    this.mainWindow = null;
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
    if (this.mainWindow !== null) {
      this.syncAvoidAreas(this.mainWindow);
    }
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onBackground');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
  }
}
