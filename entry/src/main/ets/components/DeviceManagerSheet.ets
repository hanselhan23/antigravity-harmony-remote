import { pasteboard } from '@kit.BasicServicesKit';
import {
  DeviceKind,
  PairingUrlParser,
  ParsedPairingResult,
  RemoteDevice
} from '../model/RemoteDevice';

@Component
export struct DeviceManagerSheet {
  @Prop devices: RemoteDevice[] = [];
  @Prop activeDeviceId: string = '';

  onSelectDevice: (device: RemoteDevice) => void = () => {};
  onScanQr: () => void = () => {};
  onSaveDevice: (id: string, name: string, url: string, kind: DeviceKind, notes: string) => void = () => {};
  onTogglePin: (deviceId: string) => void = () => {};
  onDeleteDevice: (deviceId: string) => void = () => {};
  onNotify: (message: string) => void = () => {};
  onClose: () => void = () => {};

  @State private showEditor: boolean = false;
  @State private editingId: string = '';
  @State private inputName: string = '';
  @State private inputUrl: string = '';
  @State private inputNotes: string = '';
  @State private formError: string = '';

  private openAddForm(): void {
    this.editingId = '';
    this.inputName = '';
    this.inputUrl = '';
    this.inputNotes = '';
    this.formError = '';
    this.showEditor = true;
  }

  private openEditForm(device: RemoteDevice): void {
    this.editingId = device.id;
    this.inputName = device.name;
    this.inputUrl = device.url;
    this.inputNotes = device.notes;
    this.formError = '';
    this.showEditor = true;
  }

  private async pasteFromClipboard(): Promise<void> {
    try {
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = await board.getData();
      const text: string = data.getPrimaryText();
      if (text && text.trim().length > 0) {
        this.inputUrl = text.trim();
        const parsed: ParsedPairingResult = PairingUrlParser.parse(this.inputUrl);
        if (parsed.valid && this.inputName.trim().length === 0) {
          this.inputName = parsed.suggestedName;
        }
        this.formError = '';
        this.onNotify('已从剪贴板读取链接');
      } else {
        this.onNotify('剪贴板中没有文本链接');
      }
    } catch (_err) {
      this.onNotify('读取剪贴板失败，请手动粘贴');
    }
  }

  private async copyDeviceUrl(url: string): Promise<void> {
    try {
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      await board.setData(data);
      this.onNotify('已复制设备地址');
    } catch (_err) {
      this.onNotify('复制失败');
    }
  }

  private submitEditor(): void {
    const parsed: ParsedPairingResult = PairingUrlParser.parse(this.inputUrl);
    if (!parsed.valid) {
      this.formError = parsed.errorMessage;
      return;
    }
    const finalName: string = this.inputName.trim().length > 0 ? this.inputName.trim() : parsed.suggestedName;
    this.onSaveDevice(this.editingId, finalName, parsed.normalizedUrl, parsed.kind, this.inputNotes.trim());
    this.showEditor = false;
    this.formError = '';
  }

  @Builder
  private buildEditorPanel() {
    Column({ space: 12 }) {
      Row() {
        Text(this.editingId.length > 0 ? '编辑设备配置' : '添加配对链接 / 自定义设备')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Button('取消')
          .type(ButtonType.Normal)
          .height(32)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.showEditor = false;
          })
      }
      .width('100%')

      Column({ space: 6 }) {
        Row() {
          Text('配对链接或控制台地址')
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
          Blank()
          PasteButton({ text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
            .height(28)
            .fontSize(12)
            .fontColor(Color.White)
            .backgroundColor($r('app.color.accent'))
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
              if (result === PasteButtonOnClickResult.SUCCESS) {
                this.pasteFromClipboard();
              } else {
                this.onNotify('未获取剪贴板授权，请手动粘贴');
              }
            })
        }
        .width('100%')

        TextInput({
          text: this.inputUrl,
          placeholder: 'https://antigravity.google.com/r/... 或 http://...'
        })
          .height(44)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(12)
          .onChange((val: string) => {
            this.inputUrl = val;
            this.formError = '';
          })
      }
      .width('100%')

      Column({ space: 6 }) {
        Text('设备名称（可选，留空自动识别）')
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')

        TextInput({
          text: this.inputName,
          placeholder: '例如：MacBook Pro 办公室'
        })
          .height(44)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(12)
          .onChange((val: string) => {
            this.inputName = val;
          })
      }
      .width('100%')

      Column({ space: 6 }) {
        Text('备注（可选）')
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')

        TextInput({
          text: this.inputNotes,
          placeholder: '例如：公司主力开发机 / 家里主机'
        })
          .height(42)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(12)
          .onChange((val: string) => {
            this.inputNotes = val;
          })
      }
      .width('100%')

      if (this.formError.length > 0) {
        Text(this.formError)
          .fontSize(12)
          .fontColor($r('app.color.danger'))
          .width('100%')
      }

      Button(this.editingId.length > 0 ? '保存并连接' : '添加并连接')
        .width('100%')
        .height(44)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor($r('app.color.accent'))
        .borderRadius(12)
        .onClick(() => {
          this.submitEditor();
        })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.surface_bg'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.border_subtle') })
  }

  @Builder
  private buildDeviceRow(device: RemoteDevice) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column()
          .width(10)
          .height(10)
          .borderRadius(5)
          .backgroundColor(
            device.id === this.activeDeviceId ? $r('app.color.success') : $r('app.color.border_subtle')
          )

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            if (device.pinned) {
              Text('置顶')
                .fontSize(10)
                .fontColor($r('app.color.accent'))
                .backgroundColor($r('app.color.accent_soft'))
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
            }
            Text(device.name)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')

          Text(device.url)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (device.notes.length > 0) {
            Text(device.notes)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)

        Text(PairingUrlParser.getKindLabel(device.kind))
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(8)
      }
      .width('100%')
      .onClick(() => {
        this.onSelectDevice(device);
      })

      Row({ space: 12 }) {
        Text(device.id === this.activeDeviceId ? '当前已连接' : '切换到此设备')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(device.id === this.activeDeviceId ? $r('app.color.success') : $r('app.color.accent'))
          .onClick(() => {
            this.onSelectDevice(device);
          })

        Blank()

        Text(device.pinned ? '取消置顶' : '置顶')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .onClick(() => {
            this.onTogglePin(device.id);
          })

        Text('复制链接')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .onClick(() => {
            this.copyDeviceUrl(device.url);
          })

        if (!device.builtIn) {
          Text('编辑')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .onClick(() => {
              this.openEditForm(device);
            })

          Text('删除')
            .fontSize(12)
            .fontColor($r('app.color.danger'))
            .onClick(() => {
              this.onDeleteDevice(device.id);
            })
        }
      }
      .width('100%')
      .padding({ top: 4 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('app.color.surface_bg'))
    .borderRadius(14)
    .border({
      width: device.id === this.activeDeviceId ? 1.5 : 1,
      color: device.id === this.activeDeviceId ? $r('app.color.accent') : $r('app.color.border_subtle')
    })
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Column({ space: 2 }) {
          Text('设备与配对管理')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('支持扫码配对官方 Remote Control 或添加 agy --hub 地址')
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

      Row({ space: 10 }) {
        Button('扫码配对桌面端')
          .layoutWeight(1)
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .backgroundColor($r('app.color.accent'))
          .borderRadius(12)
          .onClick(() => {
            this.onScanQr();
          })

        Button('粘贴链接 / 手动添加')
          .layoutWeight(1)
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.surface_subtle'))
          .borderRadius(12)
          .onClick(() => {
            this.openAddForm();
          })
      }
      .width('100%')

      if (this.showEditor) {
        this.buildEditorPanel()
      }

      Scroll() {
        Column({ space: 10 }) {
          ForEach(
            this.devices,
            (device: RemoteDevice) => {
              this.buildDeviceRow(device)
            },
            (device: RemoteDevice) => `${device.id}_${device.pinned}_${device.name}_${device.url}_${this.activeDeviceId}`
          )
        }
        .width('100%')
        .padding({ bottom: 20 })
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
