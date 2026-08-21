import AppKit
import CoreGraphics

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var panel: BlackHolePanel!
    private var statusItem: NSStatusItem!
    private var controlWindow: NSWindow!
    private var capturePermissionItem: NSMenuItem!
    private var movementTimer: Timer?
    private var followsMouse = false
    private var targetCenter = NSPoint.zero
    private var brightnessValueLabel: NSTextField!
    private var thicknessValueLabel: NSTextField!
    private var inclinationValueLabel: NSTextField!

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("[BlackHole] applicationDidFinishLaunching")
        print("[BlackHole] screenCapturePermission=\(CGPreflightScreenCaptureAccess())")
        NSApp.setActivationPolicy(.regular)
        panel = BlackHolePanel()
        placeAtScreenCenter()
        panel.orderFrontRegardless()
        configureStatusMenu()
        configureControlWindow()
        showControlWindow()

        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard !CGPreflightScreenCaptureAccess() else { return }
                self?.showPermissionHelp()
            }
        }

        movementTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.updatePosition()
        }
        print("[BlackHole] windows=\(NSApp.windows.count), statusItem=\(statusItem != nil)")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        movementTimer?.invalidate()
    }

    private func configureStatusMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = nil
            button.title = "◉ 黑洞"
            button.toolTip = "桌面黑洞"
        }

        let menu = NSMenu()
        menu.delegate = self

        let follow = NSMenuItem(title: "跟随鼠标", action: #selector(toggleFollowMouse(_:)), keyEquivalent: "f")
        follow.target = self
        follow.state = followsMouse ? .on : .off
        menu.addItem(follow)

        let clickThrough = NSMenuItem(title: "点击穿透", action: #selector(toggleClickThrough(_:)), keyEquivalent: "t")
        clickThrough.target = self
        clickThrough.state = .on
        menu.addItem(clickThrough)

        menu.addItem(.separator())
        menu.addItem(makeDiskControlsMenuItem())
        menu.addItem(.separator())

        let sizes = NSMenu()
        [("小 · 300", 300), ("中 · 420", 420), ("大 · 560", 560)].forEach { title, value in
            let item = NSMenuItem(title: title, action: #selector(changeSize(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = value == 420 ? .on : .off
            sizes.addItem(item)
        }
        let sizeItem = NSMenuItem(title: "大小", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)

        let strengths = NSMenu()
        [("柔和", 58), ("标准", 82), ("强烈", 112)].forEach { title, value in
            let item = NSMenuItem(title: title, action: #selector(changeStrength(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = value == 82 ? .on : .off
            strengths.addItem(item)
        }
        let strengthItem = NSMenuItem(title: "透镜强度", action: nil, keyEquivalent: "")
        strengthItem.submenu = strengths
        menu.addItem(strengthItem)

        menu.addItem(.separator())
        let center = NSMenuItem(title: "移到屏幕中央", action: #selector(centerPanel), keyEquivalent: "c")
        center.target = self
        menu.addItem(center)

        let controls = NSMenuItem(title: "显示控制窗口", action: #selector(showControlWindow), keyEquivalent: ",")
        controls.target = self
        menu.addItem(controls)

        capturePermissionItem = NSMenuItem(
            title: "屏幕录制：检查中",
            action: #selector(requestCapturePermission),
            keyEquivalent: ""
        )
        capturePermissionItem.target = self
        menu.addItem(capturePermissionItem)
        updateCapturePermissionStatus()

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出桌面黑洞", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateCapturePermissionStatus()
    }

    private func updateCapturePermissionStatus() {
        guard capturePermissionItem != nil else { return }
        if CGPreflightScreenCaptureAccess() {
            capturePermissionItem.title = "屏幕录制：已授权"
            capturePermissionItem.state = .on
        } else {
            capturePermissionItem.title = "屏幕录制：未授权（点击设置）"
            capturePermissionItem.state = .off
        }
    }

    private func makeDiskControlsMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 310, height: 266))

        let title = NSTextField(labelWithString: "吸积盘")
        title.frame = NSRect(x: 18, y: 235, width: 274, height: 20)
        title.font = .boldSystemFont(ofSize: 14)
        container.addSubview(title)

        let brightnessLabel = NSTextField(labelWithString: "亮度")
        brightnessLabel.frame = NSRect(x: 18, y: 206, width: 70, height: 18)
        brightnessLabel.textColor = .secondaryLabelColor
        container.addSubview(brightnessLabel)

        brightnessValueLabel = NSTextField(labelWithString: "100%")
        brightnessValueLabel.frame = NSRect(x: 246, y: 206, width: 48, height: 18)
        brightnessValueLabel.alignment = .right
        brightnessValueLabel.textColor = .secondaryLabelColor
        container.addSubview(brightnessValueLabel)

        let brightnessSlider = NSSlider(
            value: 1.0,
            minValue: 0.15,
            maxValue: 1.80,
            target: self,
            action: #selector(changeDiskBrightness(_:))
        )
        brightnessSlider.frame = NSRect(x: 18, y: 179, width: 276, height: 24)
        brightnessSlider.isContinuous = true
        container.addSubview(brightnessSlider)

        let thicknessLabel = NSTextField(labelWithString: "厚度")
        thicknessLabel.frame = NSRect(x: 18, y: 150, width: 70, height: 18)
        thicknessLabel.textColor = .secondaryLabelColor
        container.addSubview(thicknessLabel)

        thicknessValueLabel = NSTextField(labelWithString: "100%")
        thicknessValueLabel.frame = NSRect(x: 246, y: 150, width: 48, height: 18)
        thicknessValueLabel.alignment = .right
        thicknessValueLabel.textColor = .secondaryLabelColor
        container.addSubview(thicknessValueLabel)

        let thicknessSlider = NSSlider(
            value: 1.0,
            minValue: 0.60,
            maxValue: 1.75,
            target: self,
            action: #selector(changeDiskThickness(_:))
        )
        thicknessSlider.frame = NSRect(x: 18, y: 123, width: 276, height: 24)
        thicknessSlider.isContinuous = true
        container.addSubview(thicknessSlider)

        let inclinationLabel = NSTextField(labelWithString: "倾斜角度")
        inclinationLabel.frame = NSRect(x: 18, y: 94, width: 90, height: 18)
        inclinationLabel.textColor = .secondaryLabelColor
        container.addSubview(inclinationLabel)

        inclinationValueLabel = NSTextField(labelWithString: "82°")
        inclinationValueLabel.frame = NSRect(x: 246, y: 94, width: 48, height: 18)
        inclinationValueLabel.alignment = .right
        inclinationValueLabel.textColor = .secondaryLabelColor
        container.addSubview(inclinationValueLabel)

        let inclinationSlider = NSSlider(
            value: 82.0,
            minValue: 55.0,
            maxValue: 89.0,
            target: self,
            action: #selector(changeDiskInclination(_:))
        )
        inclinationSlider.frame = NSRect(x: 18, y: 67, width: 276, height: 24)
        inclinationSlider.isContinuous = true
        container.addSubview(inclinationSlider)

        let textureLabel = NSTextField(labelWithString: "纹理模式")
        textureLabel.frame = NSRect(x: 18, y: 39, width: 100, height: 18)
        textureLabel.textColor = .secondaryLabelColor
        container.addSubview(textureLabel)

        let textureControl = NSSegmentedControl(
            labels: ["稀疏", "中等", "铺满"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(changeDiskStyle(_:))
        )
        textureControl.frame = NSRect(x: 18, y: 7, width: 276, height: 28)
        textureControl.selectedSegment = 1
        textureControl.segmentStyle = .rounded
        container.addSubview(textureControl)

        item.view = container
        return item
    }

    private func configureControlWindow() {
        controlWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 210),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        controlWindow.title = "桌面黑洞控制"
        controlWindow.isReleasedWhenClosed = false
        controlWindow.center()

        let heading = NSTextField(labelWithString: "桌面黑洞正在运行")
        heading.font = .boldSystemFont(ofSize: 19)
        heading.alignment = .center

        let detail = NSTextField(wrappingLabelWithString: "黑洞位于屏幕中央。菜单栏入口显示为“◉ 黑洞”；即使菜单栏入口被刘海或管理软件隐藏，也可以从程序坞回到这个窗口。\n\n授权“屏幕与系统音频录制”并重启后，黑洞才会弯曲后方的文字和窗口。")
        detail.alignment = .center
        detail.textColor = .secondaryLabelColor

        let centerButton = NSButton(title: "黑洞移到中央", target: self, action: #selector(centerPanel))
        centerButton.bezelStyle = .rounded
        let settingsButton = NSButton(title: "打开权限设置", target: self, action: #selector(openPermissionSettings))
        settingsButton.bezelStyle = .rounded
        let quitButton = NSButton(title: "退出", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quitButton.bezelStyle = .rounded

        let buttons = NSStackView(views: [centerButton, settingsButton, quitButton])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.alignment = .centerY
        buttons.distribution = .fillEqually

        let stack = NSStackView(views: [heading, detail, buttons])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        controlWindow.contentView = stack
    }

    @objc private func showControlWindow() {
        NSApp.activate(ignoringOtherApps: true)
        controlWindow.makeKeyAndOrderFront(nil)
    }

    private func updatePosition() {
        guard followsMouse else { return }
        let mouse = NSEvent.mouseLocation
        targetCenter = mouse
        let current = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let smoothing: CGFloat = 0.16
        let next = NSPoint(
            x: current.x + (targetCenter.x - current.x) * smoothing,
            y: current.y + (targetCenter.y - current.y) * smoothing
        )
        panel.setFrameOrigin(NSPoint(x: next.x - panel.frame.width / 2, y: next.y - panel.frame.height / 2))
    }

    private func placeAtScreenCenter() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(
            x: visible.midX - panel.frame.width / 2,
            y: visible.midY - panel.frame.height / 2
        ))
    }

    @objc private func toggleFollowMouse(_ sender: NSMenuItem) {
        followsMouse.toggle()
        sender.state = followsMouse ? .on : .off
    }

    @objc private func toggleClickThrough(_ sender: NSMenuItem) {
        panel.ignoresMouseEvents.toggle()
        sender.state = panel.ignoresMouseEvents ? .on : .off
        if !panel.ignoresMouseEvents { followsMouse = false }
    }

    @objc private func changeSize(_ sender: NSMenuItem) {
        panel.resize(to: CGFloat(sender.tag))
        updateSiblingStates(sender)
    }

    @objc private func changeStrength(_ sender: NSMenuItem) {
        panel.renderer.lensStrength = Float(sender.tag) / 100.0
        updateSiblingStates(sender)
    }

    @objc private func changeDiskBrightness(_ sender: NSSlider) {
        panel.renderer.diskBrightness = Float(sender.doubleValue)
        brightnessValueLabel.stringValue = "\(Int((sender.doubleValue * 100).rounded()))%"
    }

    @objc private func changeDiskThickness(_ sender: NSSlider) {
        panel.renderer.diskThickness = Float(sender.doubleValue)
        thicknessValueLabel.stringValue = "\(Int((sender.doubleValue * 100).rounded()))%"
    }

    @objc private func changeDiskStyle(_ sender: NSSegmentedControl) {
        panel.renderer.diskStyle = Float(max(sender.selectedSegment, 0))
    }

    @objc private func changeDiskInclination(_ sender: NSSlider) {
        panel.renderer.diskInclination = Float(sender.doubleValue)
        inclinationValueLabel.stringValue = "\(Int(sender.doubleValue.rounded()))°"
    }

    private func updateSiblingStates(_ selected: NSMenuItem) {
        selected.menu?.items.forEach { $0.state = ($0 === selected) ? .on : .off }
    }

    @objc private func centerPanel() {
        followsMouse = false
        placeAtScreenCenter()
    }

    @objc private func requestCapturePermission() {
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() {
            updateCapturePermissionStatus()
        } else {
            openPermissionSettings()
        }
    }

    @objc private func openPermissionSettings() {
        guard let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(settingsURL)
    }

    private func showPermissionHelp() {
        showControlWindow()
    }
}
