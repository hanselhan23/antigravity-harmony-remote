# AG Remote for HarmonyOS

> **免责声明 / Disclaimer**：本项目为独立开发的**非官方第三方开源工具**，与 Google 或 Antigravity 官方团队无任何隶属、授权或背书关系。所有提及的品牌、产品名称及商标均归其各自所有者所有。本项目仅通过鸿蒙 ArkWeb 加载用户自行访问的网页控制台，不包含任何私有协议逆向、遥测或第三方中转服务，仅供个人学习与自编译使用。

面向 **HarmonyOS（API 26 / DevEco Studio 26.0.0）** 的桌面端 Antigravity 远程控制辅助客户端，采用 **ArkWeb 封装官方 Remote Control Web 端 + 鸿蒙原生增强** 架构，专为鸿蒙手机单手操控与沉浸体验打磨。

## 核心特性

- **直连官方 Remote Control，无需同一局域网**：复用官方 [Antigravity Remote Control](https://antigravity.google.com)，直接操控桌面 Antigravity App 或 `agy remote-control start` 的实时会话、代码 Diff 与权限审批；手机在 4G/5G 或任意 Wi-Fi 下均可跨网控制（需鸿蒙原生侧网络可访问 Google 服务）。同时也兼容手动添加 `agy --hub` 或自定义入口地址。
- **鸿蒙系统级扫码配对（ScanKit）**：直接扫描桌面端 Remote Control 二维码（支持相册选图），自动识别 `antigravity.google.com/r/...`、`antigravity.google.com/remote/...` 及 Google `AccountChooser` 包装配对链接。
- **系统安全剪贴板粘贴（PasteButton）**：支持一键粘贴配对链接，无需申请受限剪贴板权限。
- **零遮挡沉浸全屏 + 可拖动右侧边缘浮标**：
  - 精确适配状态栏、前摄挖孔（`TYPE_CUTOUT`）与底部手势指示条（`TYPE_NAVIGATION_INDICATOR`）；
  - 默认隐藏上下浏览器工具栏，仅在屏幕右侧中段保留可上下拖动的极简浮标，零遮挡顶栏头像与底部输入框，轻点弹出原生快捷面板；
  - 支持随时切回「上下工具栏」单手操作模式。
- **手机端软键盘避让与防息屏**：启用 `KeyboardAvoidMode.RESIZE` 与 `WebKeyboardAvoidMode.RESIZE_CONTENT`，软键盘弹起时自动隐藏底栏与浮标；支持监控长任务期间保持屏幕常亮。
- **Google 登录态与 OAuth 弹窗兼容**：标准移动/桌面 Chrome UA 切换、一/三方 Cookie 持久化、`onWindowNew` 内嵌授权弹窗、网页权限请求弹窗及详细网络错误诊断页。
- **文件下载到手机与附件上传**：接入 `WebDownloadDelegate` + 鸿蒙 `DocumentViewPicker.save()`（支持 PPT/PPTX/PDF/图片等文件下载进度条并保存到手机「文件管理」，无需受限存储权限），并支持 `onShowFileSelector` 从手机选文件/图片上传到对话。
- **鸿蒙分层桌面图标（`layered_image`）**：内置 1024×1024 深空背景层、透明前景层与启动页图标。

## 工程结构

```text
antigravity-harmony-remote/
├── AppScope/
│   ├── app.json5
│   └── resources/base/media/                 # 鸿蒙分层桌面图标 (background / foreground / layered_image)
├── entry/src/main/
│   ├── module.json5                          # 手机目标配置、网络权限与配对深度链接 Skills
│   ├── ets/
│   │   ├── entryability/EntryAbility.ets     # 沉浸全屏、状态栏/挖孔/手势条避让、键盘避让与深度链接
│   │   ├── model/RemoteDevice.ets            # 设备模型、UA 策略与官方/AccountChooser/CLI Hub 链接解析
│   │   ├── storage/DeviceStore.ets           # ArkData Preferences 本地持久化
│   │   ├── service/ScannerService.ets        # ScanKit 扫码封装（含 canIUse 能力检测）
│   │   ├── components/
│   │   │   ├── DeviceManagerSheet.ets        # 多设备管理、扫码配对与 PasteButton 安全粘贴
│   │   │   └── SettingsSheet.ets             # 原生增强设置、Cookie/缓存维护与桌面配置指引
│   │   └── pages/Index.ets                   # 主控制台（ArkWeb + 边缘浮标/快捷面板 + OAuth 弹窗）
│   └── resources/                            # 浅色/深色主题色板与启动图标
├── build-profile.json5                       # 构建配置（不包含个人签名凭据）
├── hvigor/hvigor-config.json5
├── oh-package.json5
└── LICENSE                                   # MIT + No Capture License (MITNC-1.1)
```

## 快速开始（DevEco Studio）

1. 使用 **DevEco Studio 26.0.0+** 打开本工程根目录。
2. 用数据线连接开启了「USB 调试」的鸿蒙手机。
3. 按 `⌘ Command + ;`（或菜单栏 **File → Project Structure → Signing Configs**），勾选 **Automatically generate signature** 并登录华为账号生成本地调试签名。
4. 点击右上角 **Run (`entry`)** 即可编译、签名并安装到手机。

> **安全提示**：自动签名写入的 `signingConfigs` 包含本机证书路径与密文，切勿提交到公开仓库。本项目 `.gitignore` 已忽略常见证书与构建产物，并建议提交前保持 `build-profile.json5` 中的 `signingConfigs` 为空数组 `[]`。

### 命令行编译

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export JAVA_HOME="/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home"
export PATH="$JAVA_HOME/bin:/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:$PATH"

ohpm install --all
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

## 桌面端配对指引

### 方式一：Antigravity 桌面 App
1. 打开 **Settings (`Cmd + ,` / `Ctrl + ,`) → System → Environments**。
2. 打开 **Remote Control** 开关并设置设备名称。
3. 在鸿蒙端点击右侧边缘浮标 → **「扫码配对」** 扫描屏幕二维码，或在默认控制台直接登录同一 Google 账号切换设备。

### 方式二：Antigravity CLI 常驻后台
```bash
agy remote-control start
```

## 许可证

本项目采用 **MIT + No Capture License (`MITNC-1.1`)**，详见 [LICENSE](./LICENSE)。
