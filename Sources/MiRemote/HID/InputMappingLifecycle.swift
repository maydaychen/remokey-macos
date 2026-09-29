import Foundation
import Carbon
import CoreGraphics

enum RemoteMappingMode: Equatable {
    case normal, secureInput, unmapped
}

/// TapEngine 的串行健康队列持有；所有启动、重连、暂停和恢复共用同一映射决策。
/// 驱动可注入，自检不修改系统 hidutil 状态。
final class InputMappingLifecycle {
    var running = false
    var suspended = false
    var secureInput = false
    var tapAvailable = false
    private(set) var applied: RemoteMappingMode?
    private let install: (RemoteMappingMode) -> Bool
    private let uninstall: () -> Bool

    init(install: @escaping (RemoteMappingMode) -> Bool = { KeyRemapper.install(mode: $0) },
         uninstall: @escaping () -> Bool = { KeyRemapper.uninstall() }) {
        self.install = install
        self.uninstall = uninstall
    }

    var desired: RemoteMappingMode {
        guard running else { return .unmapped }
        // 安全输入优先于手动暂停：仍需静默 Home/电源/语音键，不能整表卸载。
        if secureInput { return .secureInput }
        return !suspended && tapAvailable ? .normal : .unmapped
    }

    var isInstalled: Bool { applied == desired && desired != .unmapped }

    /// 安全输入结束时仍按住的原生键须先在原生映射下收到 keyUp，再恢复中转。
    static func shouldProtect(systemEnabled: Bool, wasProtected: Bool, nativeKeyDown: Bool) -> Bool {
        systemEnabled || (wasProtected && nativeKeyDown)
    }

    @discardableResult
    func reconcile(force: Bool = false) -> Bool {
        let target = desired
        if !force, applied == target { return true }
        let ok = target == .unmapped ? uninstall() : install(target)
        if ok {
            applied = target
        } else {
            // 保护表写入失败也不能假报成功；尝试撤下旧中转表，保持重试需求。
            applied = nil
            if target == .secureInput, uninstall() { applied = .unmapped }
        }
        return ok
    }
}

/// Carbon API 标注非线程安全，全部调用经此锁串行；只查询，不关闭其他进程的保护。
enum SecureInputStatus {
    private static let lock = NSLock()
    static func isEnabled() -> Bool {
        lock.withLock { IsSecureEventInputEnabled() }
    }

    /// 只在系统安全输入已结束后读这 7 个原生键的按住位，不读取输入内容。
    /// Quartz 状态不区分设备；实体键盘按住这些键时也保守延后恢复。
    static func nativeKeyIsDown() -> Bool {
        [kVK_UpArrow, kVK_DownArrow, kVK_LeftArrow, kVK_RightArrow,
         kVK_Return, kVK_VolumeUp, kVK_VolumeDown].contains {
            CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0))
        }
    }
}
