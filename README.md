# Chrome Profile Pilot

macOS 菜单栏工具，用全局快捷键在 Google Chrome Profile 之间切换。使用 Swift、AppKit 和 SwiftUI 构建，通过 Sparkle 检查和安装更新。适用于 macOS 13 及以上版本，支持 Intel 和 Apple Silicon。

## 安装与更新

从 [GitHub Releases](https://github.com/lucaslus/chrome-profile-pilot/releases/latest) 按芯片选择 ZIP：M 系列选 **Apple Silicon（arm64）**，Intel 选 **Intel（x86_64）**，两类 Mac 都可使用 **Universal**。解压后将 **Chrome Profile Pilot.app** 放进「应用程序」再打开。本版本使用 ad hoc 签名，未经过 Apple Developer ID 公证，首次打开下载的应用时 macOS 可能会拦截。

在菜单栏图标中选择 **检查更新…**，也可以在 **设置 → 通用** 中检查。应用运行时默认每天检查一次；发现新版时菜单栏图标会变成下载箭头。点击菜单中的版本号可查看更新并选择安装、重启。自动检查开关位于同一设置页。v1.2.3 及更早版本需先手动安装一次带更新功能的版本。

## 使用

界面默认跟随系统语言。可在 **设置 → 通用 → 语言**（**Settings → General → Language**）选择简体中文或 English。切换后应用会重新打开。

搜索面板、设置和菜单栏列表优先显示 Chrome 本地缓存的 Google 账号头像，无缓存时使用字母占位。不向 Google 发请求；Chrome 中另选的内置卡通头像可能与 Google 账号头像不同。

- `Control + Option + P`（`⌃⌥P`）：呼出搜索框，输入 Profile 名称或目录，方向键选择，回车切换，Esc 收起。
- `Control + Option + 1…9`：直接切换前 9 个 Profile。菜单顶部显示当前修饰键，每个 Profile 旁只显示对应数字。
- 菜单栏图标 → 设置：录制呼出快捷键、更换数字快捷键修饰键、调整 Profile 顺序、启用登录启动。
- 点击面板中的“添加”或菜单栏中的“添加个人资料…”，或在面板中按 `Command + N`：由 Chrome 创建独立的新 Profile，并直接打开 Google 账号登录页。这个入口不需要辅助功能权限。
- 在搜索面板中按 `⌘P` 或点击“管理”，即可打开 Chrome 自带的 `chrome://profile-picker/`。菜单栏图标中也有同一入口。

新 Profile 拥有独立的 Cookie 和登录会话，创建后自动追加到切换列表。登录后重新呼出面板会刷新 Chrome 保存的名称和头像。Google 网页登录与 Chrome 同步分别由 Chrome 处理；若 Chrome 询问是否登录浏览器或开启同步，可自行选择。关闭登录窗口后，已创建的空 Profile 仍会保留，可在 Chrome 中管理。

快捷键在其他应用中也生效；数字映射按 Profile 目录标识保存。新 Profile 追加到列表，不改变原有映射；删除 Profile 或手动调整顺序会更新后续数字映射。超过 9 个 Profile 时仍可搜索全部。

默认呼出键为 `⌃⌥P`，避开 Raycast / Spotlight 常见的空格组合，以及 macOS 输入法切换组合。所有全局热键采用独占注册；已有程序注册了同一组合时会提示冲突，启动时自动展示设置页。检测范围是系统已注册的全局热键，其他软件的应用内快捷键或自定义键盘监听仍需实际使用确认。

点击搜索面板底部的 **打开设置**，或在面板内按 `⌘O`，在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 **Chrome Profile Pilot**。如果列表未显示应用，可点击 `+`，选择 `/Applications/Chrome Profile Pilot.app`。授权后返回应用重试即可。

应用通过辅助功能调用 Chrome 原生的“Profiles / 个人资料”菜单。已有窗口由 Chrome 自己激活；没有窗口时由 Chrome 创建。Chrome 未运行时使用 `--profile-directory` 启动所选 Profile。辅助功能权限缺失或菜单识别失败时会给出提示，不会静默通过启动命令重复开窗口。

不同 Profile 如使用相同显示名称，应用会拒绝按菜单切换，请先在 Chrome 中改成不同名称。兼容性目标是官方 Google Chrome 的标准 Profile 菜单；不支持 Chromium 分支、自定义 `--user-data-dir`、Guest 或 System Profile。锁定的 Profile 可能要求先完成 Chrome 登录验证。

## 构建

需要 Xcode Command Line Tools（Swift 6 或以上）。

```sh
swift test
./scripts/build-app.sh
ditto 'dist/Chrome Profile Pilot.app' "/Applications/Chrome Profile Pilot.app"
open "/Applications/Chrome Profile Pilot.app"
```

构建产物为 `dist/Chrome Profile Pilot.app`。首次构建会通过 SwiftPM 下载固定版本的 Sparkle。辅助功能授权由 macOS 管理，ad hoc 签名的应用更换版本后可能需要重新授权。

### 发布新版本

1. 在 `Info.plist` 中递增 `CFBundleVersion`，并设置新的 `CFBundleShortVersionString`。将改动提交到准备发布的 Git 版本。
2. 在持有项目签名私钥的 Mac 上运行 `./scripts/package-update.sh`。脚本构建通用应用，校验钥匙串中的公钥是否与应用匹配，并在 `dist/releases/v<版本>/` 生成 `arm64`、`x86_64`、`universal` 三个 ZIP 和已签名的 `appcast.xml`。
3. 为同一 Git 提交创建名为 `v<版本>` 的 GitHub Release 草稿，上传三个 ZIP 和更新清单，在确认就绪后发布为 Latest。订阅地址始终指向 Latest 的 `appcast.xml`，应用内更新统一下载对应版本的 Universal 包。

更新清单与安装包使用 Ed25519 签名，应用在解压前验证安装包。发布密钥保存在发布者的 macOS 登录钥匙串中，账户名为 `com.lucas.ProfileHop.updates`。

## 诊断

```sh
"/Applications/Chrome Profile Pilot.app/Contents/MacOS/ChromeProfilePilot" --list
"/Applications/Chrome Profile Pilot.app/Contents/MacOS/ChromeProfilePilot" --doctor
"/Applications/Chrome Profile Pilot.app/Contents/MacOS/ChromeProfilePilot" --switch 'Profile 1'
open "/Applications/Chrome Profile Pilot.app" --args --show
```

`--doctor` 返回码：0 为配置和辅助功能就绪，1 为 Profile 读取失败，2 为缺少辅助功能权限。该检查不执行切换，也不检测快捷键冲突。实际切换后会检查 Chrome 菜单中的勾选状态；不能确认完成时会提示检查 Chrome。

## 本地数据

读取 `~/Library/Application Support/Google/Chrome/Local State` 中的 Profile 名称、目录、显示顺序和隐藏标记，以及本地缓存的头像。新建时会读取新目录下 `Preferences` 中的名称，避免 Chrome 延迟写入目录索引导致误报。切换时仅访问 Chrome 的系统菜单。代码不读取 Cookie、密码、网页内容或浏览历史；Google 登录页面由 Chrome 打开，应用不收集或上传数据。

应用原名 ProfileHop。为兼容原有快捷键和 Profile 顺序，继续使用 UserDefaults 域和应用标识 `com.lucas.ProfileHop`，以及原有 Profile 目录前缀。退出应用后删除 `.app` 即可卸载；若启用了登录启动，先在应用设置中关闭。可选清理设置：`defaults delete com.lucas.ProfileHop`。
