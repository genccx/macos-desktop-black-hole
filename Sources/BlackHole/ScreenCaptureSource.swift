import AppKit
import CoreGraphics
import MetalKit
import ScreenCaptureKit

/// Supplies a recent image of the pixels underneath the black-hole panel.
///
/// `CGWindowListCreateImage` is deprecated and can return an incomplete
/// composition on recent macOS releases even when Screen Recording is granted.
/// ScreenCaptureKit is the supported compositor path and lets us exclude this
/// application, avoiding a recursive capture of the black hole itself.
final class ScreenCaptureSource {
    private struct CaptureRequest {
        let displayID: CGDirectDisplayID
        let sourceRect: CGRect
        let pixelWidth: Int
        let pixelHeight: Int
    }

    private let textureLoader: MTKTextureLoader
    private let stateLock = NSLock()
    private var latestTexture: MTLTexture?
    private var captureInFlight = false
    private var lastCaptureStarted = CFAbsoluteTime(0)
    private var cachedFilter: SCContentFilter?
    private var cachedDisplayID: CGDirectDisplayID = 0
    private var didLogSuccess = false
    private var lastLoggedError = ""

    init(textureLoader: MTKTextureLoader) {
        self.textureLoader = textureLoader
    }

    func texture(for view: MTKView) -> MTLTexture? {
        let currentTexture = withStateLock { latestTexture }

        guard CGPreflightScreenCaptureAccess(),
              let request = captureRequest(for: view) else {
            return currentTexture
        }

        let now = CFAbsoluteTimeGetCurrent()
        let shouldCapture = withStateLock {
            let isReady = !captureInFlight && now - lastCaptureStarted >= (1.0 / 30.0)
            if isReady {
                captureInFlight = true
                lastCaptureStarted = now
            }
            return isReady
        }

        if shouldCapture {
            if #available(macOS 14.0, *) {
                Task { [weak self] in
                    await self?.capture(request)
                }
            } else {
                finishCapture()
            }
        }

        return currentTexture
    }

    private func captureRequest(for view: MTKView) -> CaptureRequest? {
        guard let window = view.window,
              let screen = window.screen,
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              window.frame.width > 0,
              window.frame.height > 0 else {
            return nil
        }

        let frame = window.frame
        let screenFrame = screen.frame
        let rect = CGRect(
            x: frame.minX - screenFrame.minX,
            y: screenFrame.maxY - frame.maxY,
            width: frame.width,
            height: frame.height
        )

        return CaptureRequest(
            displayID: CGDirectDisplayID(screenNumber.uint32Value),
            sourceRect: rect,
            pixelWidth: max(1, Int(view.drawableSize.width.rounded())),
            pixelHeight: max(1, Int(view.drawableSize.height.rounded()))
        )
    }

    @available(macOS 14.0, *)
    private func capture(_ request: CaptureRequest) async {
        defer { finishCapture() }

        do {
            let filter = try await contentFilter(for: request.displayID)
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = request.sourceRect
            configuration.width = request.pixelWidth
            configuration.height = request.pixelHeight
            configuration.showsCursor = false
            configuration.capturesAudio = false
            configuration.scalesToFit = true

            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            let texture = try await textureLoader.newTexture(cgImage: image, options: [
                .SRGB: false,
                .origin: MTKTextureLoader.Origin.topLeft,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
            ])

            let shouldLog = withStateLock {
                latestTexture = texture
                let firstSuccess = !didLogSuccess
                didLogSuccess = true
                lastLoggedError = ""
                return firstSuccess
            }

            if shouldLog {
                print(
                    "[BlackHole] ScreenCaptureKit backgroundCapture=true " +
                    "display=\(request.displayID) size=\(request.pixelWidth)x\(request.pixelHeight)"
                )
            }
        } catch {
            logCaptureError(error)
            invalidateFilter()
        }
    }

    @available(macOS 14.0, *)
    private func contentFilter(for displayID: CGDirectDisplayID) async throws -> SCContentFilter {
        if let cachedFilter = withStateLock({
            cachedDisplayID == displayID ? self.cachedFilter : nil
        }) {
            return cachedFilter
        }

        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw NSError(
                domain: "DesktopBlackHole.ScreenCapture",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The active display is not shareable."]
            )
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApplications = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(
            display: display,
            excludingApplications: ownApplications,
            exceptingWindows: []
        )

        withStateLock {
            cachedDisplayID = displayID
            cachedFilter = filter
        }
        return filter
    }

    private func finishCapture() {
        withStateLock { captureInFlight = false }
    }

    private func invalidateFilter() {
        withStateLock {
            cachedFilter = nil
            cachedDisplayID = 0
        }
    }

    private func logCaptureError(_ error: Error) {
        let message = error.localizedDescription
        let shouldLog = withStateLock {
            let changed = message != lastLoggedError
            lastLoggedError = message
            return changed
        }
        if shouldLog {
            print("[BlackHole] ScreenCaptureKit backgroundCapture=false error=\(message)")
        }
    }

    private func withStateLock<T>(_ body: () throws -> T) rethrows -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return try body()
    }
}
