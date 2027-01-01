import { AppSettings, DarkModePreference } from '../model/RemoteDevice';

@Component
export struct SettingsSheet {
  @Prop immersiveMode: boolean = false;
  @Prop keepScreenOn: boolean = true;
  @Prop useDesktopUA: boolean = false;
  @Prop darkMode: DarkModePreference = DarkModePreference.SYSTEM;
  @Prop currentUrl: string = '';

  onUpdateSettings: (updated: AppSettings) => void = () => {};
  onReloadWeb: () => void = () => {};
  onClearCache: () => void = () => {};
  onClearCookies: () => void = () => {};
  onClose: () => void = () => {};

  private emitSettings(
    immersive: boolean,
    keepOn: boolean,
    desktopUA: boolean,
    mode: DarkModePreference
  ): void {
    this.onUpdateSettings(new AppSettings(immersive, keepOn, desktopUA, mode));
  }

  @Builder
  private buildToggleItem(
    title: string,
    subtitle: string,
    isOn: boolean,
    onChange: (checked: boolean) => void
  ) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(subtitle)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor($r('app.color.accent'))
        .onChange((checked: boolean) => {
          onChange(checked);
        })
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
  }

  @Builder
  private buildThemeOption(label: string, targetMode: DarkModePreference) {
    Button(label)
      .layoutWeight(1)
      .height(36)
      .fontSize(13)
      .fontWeight(this.darkMode === targetMode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.darkMode === targetMode ? Color.White : $r('app.color.text_primary'))
      .backgroundColor(this.darkMode === targetMode ? $r('app.color.accent') : $r('app.color.surface_subtle'))
      .borderRadius(10)
      .onClick(() => {
        this.emitSettings(this.immersiveMode, this.keepScreenOn, this.useDesktopUA, targetMode);
      })
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Column({ space: 2 }) {
          Text('控制端设置与指引')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('原生显示增强、登录态管理与桌面端开启步骤')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('关闭')
          .type(ButtonType.Normal)
          .height(34)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(10)
          .onClick(() => {
            this.onClose();
          })
      }
      .width('100%')

      Scroll() {
        Column({ space: 14 }) {
          // Native experience card
          Column({ space: 4 }) {
            Text('原生体验增强')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .margin({ bottom: 4 })

            this.buildToggleItem(
              '沉浸全屏模式',
              '隐藏上下原生工具栏，改为右侧边缘可上下拖动的极简浮标，零遮挡头像与输入框',
              this.immersiveMode,
              (checked: boolean) => {
                this.emitSettings(checked, this.keepScreenOn, this.useDesktopUA, this.darkMode);
              }
            )

            Divider().color($r('app.color.border_subtle'))

            this.buildToggleItem(
              '监控期间屏幕常亮',
              '长时间观察 Agent 任务执行或等待审批时不自动息屏',
              this.keepScreenOn,
              (checked: boolean) => {
                this.emitSettings(this.immersiveMode, checked, this.useDesktopUA, this.darkMode);
              }
            )

            Divider().color($r('app.color.border_subtle'))

            this.buildToggleItem(
              '桌面版浏览器标识 (Desktop UA)',
              '平板或折叠屏展开时可开启，切换后自动刷新当前页面',
              this.useDesktopUA,
              (checked: boolean) => {
                this.emitSettings(this.immersiveMode, this.keepScreenOn, checked, this.darkMode);
              }
            )
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.surface_bg'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.border_subtle') })

          // Theme mode card
          Column({ space: 10 }) {
            Text('网页深浅色主题策略')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')

            Row({ space: 8 }) {
              this.buildThemeOption('跟随系统', DarkModePreference.SYSTEM)
              this.buildThemeOption('始终深色', DarkModePreference.DARK)
              this.buildThemeOption('始终浅色', DarkModePreference.LIGHT)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.surface_bg'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.border_subtle') })

          // Session & WebView maintenance card
          Column({ space: 10 }) {
            Text('会话与缓存维护')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')

            if (this.currentUrl.length > 0) {
              Text(`当前页面：${this.currentUrl}`)
                .fontSize(12)
                .fontColor($r('app.color.text_secondary'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            Row({ space: 8 }) {
              Button('刷新页面')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontColor($r('app.color.text_primary'))
                .backgroundColor($r('app.color.surface_subtle'))
                .borderRadius(10)
                .onClick(() => {
                  this.onReloadWeb();
                })

              Button('清理缓存')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontColor($r('app.color.text_primary'))
                .backgroundColor($r('app.color.surface_subtle'))
                .borderRadius(10)
                .onClick(() => {
                  this.onClearCache();
                })

              Button('退出登录态')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontColor($r('app.color.danger'))
                .backgroundColor($r('app.color.surface_subtle'))
                .borderRadius(10)
                .onClick(() => {
                  this.onClearCookies();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.surface_bg'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.border_subtle') })

          // Desktop setup guide card
          Column({ space: 8 }) {
            Text('桌面端开启 Remote Control 步骤')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
              .width('100%')

            Text('方式一：Antigravity 桌面 App')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.accent'))
              .width('100%')
            Text('1. 打开桌面端 Settings (Cmd+,) > System > Environments\n2. 打开 Remote Control 开关并设置设备名称\n3. 点击本应用右上角「扫码」扫描屏幕二维码，或在官方控制台直接登录同一 Google 账号切换设备')
              .fontSize(12)
              .lineHeight(19)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')

            Divider().color($r('app.color.border_subtle')).margin({ top: 4, bottom: 4 })

            Text('方式二：Antigravity CLI 常驻后台')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.accent'))
              .width('100%')
            Text('在桌面终端执行 agy remote-control start 启动后台守护进程，即可跨公网或局域网随时操控，无需同一 Wi-Fi。')
              .fontSize(12)
              .lineHeight(19)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.surface_bg'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.border_subtle') })
        }
        .width('100%')
        .padding({ bottom: 24 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 16 })
    .backgroundColor($r('app.color.page_bg'))
  }
}
