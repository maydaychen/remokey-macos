import AppKit

/// 显隐意图与动画完成分开：旧退场回调不能关闭后来显示的内容。
struct VisibilityGeneration {
    private var generation = 0
    private var visible = false

    @discardableResult mutating func setVisible(_ visible: Bool) -> Int {
        generation &+= 1
        self.visible = visible
        return generation
    }

    func canFinishHiding(_ token: Int) -> Bool { !visible && token == generation }
}

@MainActor
final class PanelVisibility {
    private var state = VisibilityGeneration()

    func show(_ panel: NSPanel) {
        state.setVisible(true)
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.fadeInDuration
            panel.animator().alphaValue = 1
        }
    }

    func hide(_ panel: NSPanel) {
        let token = state.setVisible(false)
        guard panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Motion.fadeOutDuration
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            Task { @MainActor in
                guard self?.state.canFinishHiding(token) == true, let panel else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }
}
