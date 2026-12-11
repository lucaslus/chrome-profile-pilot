# Chrome Profile Pilot

macOS 菜单栏工具，用全局快捷键在 Google Chrome Profile 之间切换。使用 Swift、AppKit 和 SwiftUI 构建，直接通过 GitHub Releases + SHA-256 校验检查并原地安装更新（零第三方依赖）。适用于 macOS 13 及以上版本，支持 Intel 和 Apple Silicon。

## 安装与更新

从 [GitHub Releases](https://github.com/lucaslus/chrome-profile-pilot/releases/latest) 按芯片选择 DMG 安装包：M 系列选 **Apple Silicon（arm64）**，Intel 选 **Intel（x86_64）**，两类 Mac 都可使用 **Universal**。双击 DMG 后将 **Chrome Profile Pilot.app** 拖进右侧 **Applications** 文件夹再打开，避免在下载目录直接运行触发 AppTranslocation。若发布包未使用 Developer ID 公证，首次打开时 macOS 可能会拦截。

在菜单栏图标中选择 **检查更新…**，也可以在 **设置 → 通用** 中检查。应用运行时默认每天检查一次 GitHub Releases；发现新版时菜单栏图标会变成下载箭头。点击菜单中的版本号可查看更新说明并选择 **安装并重启**：应用会下载对应架构的安装包，对照 `SHA256SUMS.txt` 校验 SHA-256 并验证代码签名，随后通过 macOS `RENAME_SWAP` 原子替换应用并自动重启（启动失败会自动回滚）。自动检查开关位于同一设置页。

## Agent CLI

CLI 随 macOS 应用一起安装。安装了含 CLI 的 **Chrome Profile Pilot.app** 后，直接从第 2 步开始。

### 1. 安装含 CLI 的 App

`v1.5.0` 及更早版本的安装包没有 CLI。要从 `main` 安装，先准备 Swift 6 并配置本机签名证书，再执行以下命令。[构建说明](#构建)

```sh
git clone https://github.com/lucaslus/chrome-profile-pilot.git
cd chrome-profile-pilot
./scripts/build-app.sh && open -R "dist/Chrome Profile Pilot.app"
```

Finder 会选中构建好的 App。退出正在运行的旧版，将新版拖入 `/Applications`，从那里打开。

### 2. 安装命令并验证

在终端执行以下命令。链接始终指向已安装的 App，后续更新会自动使用新版 CLI。

```sh
pilot_cli="/Applications/Chrome Profile Pilot.app/Contents/Resources/chrome-profile-pilot"
if [ -x "$pilot_cli" ]; then
  mkdir -p "$HOME/.local/bin" && ln -si "$pilot_cli" "$HOME/.local/bin/chrome-profile-pilot"
else
  echo "当前 App 缺少 CLI，请先完成第 1 步。" >&2
fi
```

在当前终端启用命令，并列出本机 Profile。

```sh
export PATH="$HOME/.local/bin:$PATH"
chrome-profile-pilot list
```

要让新终端也能找到命令，将上面的 `export PATH` 一行加入 `~/.zshrc`。桌面 agent 也可以直接调用 `~/.local/bin/chrome-profile-pilot`。

### 3. 切换 Profile

```sh
chrome-profile-pilot list                  # 列出名称和目录 ID
chrome-profile-pilot activate "Profile 2"  # 使用 list 返回的 directory
chrome-profile-pilot active                # 查看 Chrome 选中的 Profile 和前台状态
```

首次切换时，在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 **Chrome Profile Pilot**。请在目标 Mac 已登录的图形桌面会话中运行 CLI。

`activate` 会激活目标 Profile 已有的窗口，没有窗口时由 Chrome 打开。确认目标 Profile 的窗口已到前台后，命令向标准输出写入含 `directory` 和 `"frontmost":true` 的 JSON，并以 0 退出。失败时错误 JSON 写入标准错误，退出码非零，agent 应停止后续页面操作。

切换后，桌面 agent 应重新获取前台窗口。使用 Playwright 或 CDP 的 agent 还需在自己的连接中选中目标标签页，已有的页面句柄仍指向原页面。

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

点击搜索面板底部的 **打开设置**，或在面板内按 `⌘O`，在 **系统设置 → 隐私与安全性 → 辅助功能**（macOS 27 起名称为 **设备控制和数据访问**）中允许 **Chrome Profile Pilot**。如果列表未显示应用，可点击 `+`，选择 `/Applications/Chrome Profile Pilot.app`。授权后返回应用重试即可。

在较新的 macOS（如 macOS 27 及以上）上，系统会保护 `~/Library/Application Support/Google/Chrome/` 目录。如面板显示权限设置页，请先确认已通过 DMG 将应用拖入 `/Applications` 并从那里启动，然后逐项点击 **打开设置** 开启 **Chrome 数据**（**系统设置 → 隐私与安全性 → 文件与文件夹** 中允许 **Google Chrome**）和 **设备控制和数据访问**。授权期间面板会保持打开并实时打勾，全部开启后自动进入个人资料列表。

应用通过辅助功能调用 Chrome 原生的“Profiles / 个人资料”菜单。已有窗口由 Chrome 自己激活；没有窗口时由 Chrome 创建。Chrome 未运行时使用 `--profile-directory` 启动所选 Profile。辅助功能权限缺失或菜单识别失败时会给出提示，不会静默通过启动命令重复开窗口。

不同 Profile 如使用相同显示名称，应用会拒绝按菜单切换，请先在 Chrome 中改成不同名称。兼容性目标是官方 Google Chrome 的标准 Profile 菜单；不支持 Chromium 分支、自定义 `--user-data-dir`、Guest 或 System Profile。锁定的 Profile 可能要求先完成 Chrome 登录验证。

## 构建

需要 Xcode Command Line Tools（Swift 6 或以上）。首次构建时，在登录钥匙串中准备代码签名证书及其私钥，运行 `security find-identity -p codesigning` 查看证书指纹。将选定的 40 位 SHA-1 指纹单独一行写入 `~/Library/Application Support/Chrome Profile Pilot/signing-identity`。此文件仅保存公开指纹。CI 可通过 `PILOT_SIGN_IDENTITY` 指定指纹；本机已有固定指纹时，两者必须一致。

```sh
swift test
./scripts/build-app.sh
./scripts/package-dmg.sh 'dist/Chrome Profile Pilot.app' 'dist/ChromeProfilePilot-universal.dmg'
```

构建产物为 `dist/Chrome Profile Pilot.app`，并可通过 `scripts/package-dmg.sh` 生成带拖拽到「应用程序」布局的 `.dmg` 安装包。应用和 DMG 均使用指定证书签名。证书或私钥缺失、指纹冲突或签名失败都会中止构建。持续使用同一身份可让后续本地版本继承已有的辅助功能授权。

### 发布新版本

1. 在 `Info.plist` 中递增 `CFBundleVersion`，并设置新的 `CFBundleShortVersionString`。将改动提交到准备发布的 Git 版本并打上 `v<版本>` 标签。
2. 运行 `./scripts/package-update.sh`。脚本构建通用应用，并在 `dist/releases/v<版本>/` 生成 `arm64`、`x86_64`、`universal` 的 `.dmg`（拖拽安装）与 `.zip`（应用内自动更新）安装包，以及 `SHA256SUMS.txt` 校验文件。
3. 创建名为 `v<版本>` 的 GitHub Release，上传 `dist/releases/v<版本>/` 中的全部安装包和 `SHA256SUMS.txt` 并发布为 Latest。不需要任何额外更新私钥或 `appcast.xml`。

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
