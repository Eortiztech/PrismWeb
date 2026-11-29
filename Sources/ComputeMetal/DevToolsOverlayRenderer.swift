// SPDX-License-Identifier: MIT

import AppKit
import MetalKit

/// Demand-driven transparent click-through `MTKView` drawing hardware-accelerated
/// DevTools Box-Model, CSS Grid, and Flexbox guides without mutating page DOM styles.
@MainActor
public final class DevToolsOverlayRenderer: MTKView, MTKViewDelegate {
    private let presenter: VideoPresenter
    private var pso: MTLRenderPipelineState?

    public init(presenter: VideoPresenter) {
        self.presenter = presenter
        super.init(frame: .zero, device: presenter.device)
        self.delegate = self
        self.colorPixelFormat = .bgra8Unorm
        self.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        self.enableSetNeedsDisplay = true
        self.isPaused = true
        self.layer?.isOpaque = false

        if presenter.device != nil {
            let shared = presenter
            Task.detached(priority: .utility) { [weak self] in
                let built = try? shared.makeDevToolsOverlayPipeline(pixelFormat: .bgra8Unorm)
                await MainActor.run { [weak self] in
                    guard let self, let built else { return }
                    self.pso = built
                    self.setNeedsDisplay(self.bounds)
                }
            }
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    public func triggerRedraw() {
        setNeedsDisplay(bounds)
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        setNeedsDisplay(bounds)
    }

    public func draw(in view: MTKView) {
        guard let pso,
              let queue = presenter.commandQueue,
              let buf = presenter.overlayBuffer,
              let desc = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: desc) else {
            return
        }
        enc.setRenderPipelineState(pso)
        enc.setFragmentBuffer(buf, offset: 0, index: 2)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}
