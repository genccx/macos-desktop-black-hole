# 桌面黑洞（macOS）
![桌面黑洞效果](images/1.png) ![控制面板](images/2.png)
一个原生 macOS 桌面黑洞：透明置顶、支持点击穿透，并使黑洞后方的文字和窗口实时发生引力透镜弯曲。渲染器使用 Metal 追踪 Schwarzschild 零测地线，同时生成事件视界、光子环和带相对论色移的吸积盘。

## 效果与控制

- 实时弯曲黑洞后方的桌面、窗口和文字
- 鼠标经过黑洞时也会被透镜弯曲
- 透明无边框窗口，可跨桌面和全屏应用置顶
- 可切换点击穿透、拖动与鼠标跟随
- 可调整黑洞大小和引力透镜强度
- 可调整吸积盘亮度、厚度、倾斜角度
- 吸积盘支持“稀疏 / 中等 / 铺满”三种纹理模式

## 系统要求

- macOS 14 或更高版本
- Xcode 16 或更高版本（或包含 Swift 6 的 Command Line Tools）
- 一台支持 Metal 的 Mac

发布构建为 Universal Binary，原生支持 Apple Silicon 和 Intel Mac。

## 构建与运行

```bash
git clone <你的仓库地址>
cd <仓库目录>
chmod +x scripts/*.sh
./scripts/build_app.sh
./scripts/run_app.sh
```

构建产物位于 `dist/桌面黑洞.app`。`run_app.sh` 会结束由同一仓库启动的旧实例，再打开新构建。

## GitHub 下载版首次打开

当前 Release 使用本地临时签名，尚未经过 Apple Developer ID 签名和公证。从 GitHub 下载后，macOS 会给应用添加“来自互联网”的隔离标记，因此可能出现“Apple 无法验证桌面黑洞是否包含恶意软件”的提示。这不是应用文件损坏。

确认 ZIP 来自本仓库后，请按以下步骤放行：

1. 双击“桌面黑洞”，在警告窗口中点击“完成”，不要点击“移到废纸篓”。
2. 打开 `系统设置 → 隐私与安全性`。
3. 向下滚动到“安全性”，找到“桌面黑洞已被阻止使用”，点击“仍要打开”。
4. 使用登录密码或 Touch ID 确认，再点击一次“打开”。

“仍要打开”通常只会在尝试启动应用后显示约一小时。放行一次后，系统会把这个应用保存为例外。随后还需要按下一节授予屏幕录制权限，并完全退出、重新打开应用。

## 屏幕录制权限

背景透镜需要读取黑洞所在的局部屏幕区域。首次打开时：

1. 在弹窗中点击“打开系统设置”。
2. 进入 `系统设置 → 隐私与安全性 → 屏幕与系统音频录制`。
3. 打开“桌面黑洞”，然后完全退出并重新打开应用。

没有该权限时，黑洞本体和鼠标弯曲仍会显示，但背景文字不会弯曲。

本地构建使用固定的 designated requirement，避免默认临时签名在每次构建后改变应用身份。如果你改过 Bundle ID，需要对新身份重新授权。

## 实现结构

- **AppKit / `NSPanel`**：透明、无边框、跨 Space 的桌面置顶窗口
- **ScreenCaptureKit**：以最高 30 FPS 捕获黑洞后方的局部画面，并排除黑洞应用自身
- **Metal**：以 60 FPS 渲染背景偏折、事件视界、光子环和吸积盘
- **Schwarzschild 积分器**：自适应步长追踪零测地线，并检测光线与吸积盘的交点
- **相对论着色**：结合黑体辐射近似、Doppler 频移和辐射聚束

持续屏幕捕获和测地线积分会增加 GPU/CPU 占用。捕获范围仅限于黑洞窗口附近，不会录制或写入视频文件。

## 生成 GitHub Release 压缩包

```bash
./scripts/package_release.sh
```

命令会生成 `dist/桌面黑洞-v0.1.0-macos.zip`。上传 ZIP 到 GitHub Releases，源码仓库本身不需要提交 `dist/`。

> [!NOTE]
> 如需让下载者直接双击启动且不出现上述 Gatekeeper 警告，需要加入 Apple Developer Program，使用 Developer ID Application 证书、Hardened Runtime 和时间戳签名，然后提交 Apple notarization 并把公证票据 staple 到应用中。

## 开源许可

本项目以 [MIT License](LICENSE) 开源。

`Sources/BlackHole/GeodesicBlackHoleShaders.swift` 中的物理追踪器参考并移植自 MIT 许可的 [`s0xDk/ghostty-blackhole`](https://github.com/s0xDk/ghostty-blackhole)，完整署名和上游许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
