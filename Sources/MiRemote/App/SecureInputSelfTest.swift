import Foundation

/// 合成状态与注入的 hidutil 驱动，不读取用户配置、不改变真实设备映射。
enum SecureInputSelfTest {
    private final class Driver {
        var writes: [RemoteMappingMode] = []
        var failInstall = false
        var failUninstall = false
        lazy var lifecycle = InputMappingLifecycle(install: { [unowned self] mode in
            writes.append(mode)
            return !failInstall
        }, uninstall: { [unowned self] in
            writes.append(.unmapped)
            return !failUninstall
        })
    }

    private final class Runner: ActionRunning {
        var actions: [Action] = []
        func run(_ action: Action) {
            if case .macro(let steps) = action { MacroEngine.shared.run(steps, runner: self) }
            else { actions.append(action) }
        }
    }

    static func run() -> Bool {
        var passed = true
        func check(_ value: Bool, _ message: String) {
            if !value { passed = false; print("FAIL  安全输入：\(message)") }
        }
        let safe = KeyRemapper.mappingTable(for: .secureInput)
        let native: Set<UInt32> = [0x52, 0x51, 0x50, 0x4F, 0x28, 0x80, 0x81]
        check(Set(safe.map(\.src)).count == 12 && safe.count == 12, "每个设备键只定义一次，包含语音静默")
        check(safe.allSatisfy { native.contains($0.src) ? $0.dst == $0.src : $0.dst == 0x70 },
              "方向、OK、音量原生直通，其余键为无 macOS 键码的静默 usage")
        let pairs = safe.map { (src: 0x700000000 + UInt64($0.src), dst: 0x700000000 + UInt64($0.dst)) }
        check(KeyRemapper.mappingSatisfied(pairs, mode: .secureInput), "保护表可通过在位检查")
        check(!KeyRemapper.mappingSatisfied(pairs), "保护表不能误判为普通中转表")
        check(!KeyRemapper.mappingSatisfied(KeyRemapper.expectedMappingPairs, mode: .secureInput),
              "普通中转表不能误判为保护表")
        check(!KeyRemapper.mappingSatisfied(Array(pairs.dropLast()), mode: .secureInput)
              && !KeyRemapper.mappingSatisfied(pairs + [pairs[0]], mode: .secureInput),
              "缺失和重复的保护映射必须修复")
        let gate = KeyLearningGate()
        check(gate.setActive(true), "普通状态可学习")
        _ = gate.consume(ButtonEvent(key: .power, isDown: true, timeNs: 0))
        gate.setSecureInputActive(true)
        check(!gate.isActive && !gate.captures(.power) && !gate.setActive(true),
              "安全输入关闭识别并清除旧按住态，不能重新开启识别")
        check(gate.beginVoice(), "安全输入保护不禁用独立语音会话")
        gate.endVoice()
        gate.setSecureInputActive(false)
        check(gate.setActive(true), "保护退出后可重新识别")
        gate.setActive(false)

        let d = Driver()
        let m = d.lifecycle
        check(InputMappingLifecycle.shouldProtect(systemEnabled: true, wasProtected: false, nativeKeyDown: false),
              "检测到系统保护立即进入")
        check(InputMappingLifecycle.shouldProtect(systemEnabled: false, wasProtected: true, nativeKeyDown: true),
              "退出密码框但原生键仍按住时保留保护映射以配对 keyUp")
        check(!InputMappingLifecycle.shouldProtect(systemEnabled: false, wasProtected: true, nativeKeyDown: false)
              && !InputMappingLifecycle.shouldProtect(systemEnabled: false, wasProtected: false, nativeKeyDown: true),
              "释放后恢复，普通状态下按住方向键不会进入保护")
        m.running = true
        m.tapAvailable = true
        check(m.reconcile() && m.isInstalled && d.writes == [.normal], "正常启动安装中转表")
        m.secureInput = true
        check(m.reconcile() && m.applied == .secureInput, "进入安全输入切保护表")
        let stableCount = d.writes.count
        for _ in 0..<20 { m.reconcile() }
        check(d.writes.count == stableCount, "稳定轮询不重复写 hidutil")
        m.tapAvailable = false
        m.reconcile(force: true)
        check(d.writes.last == .secureInput && m.isInstalled, "tap 失效、重连强制重装仍只装保护表")
        m.suspended = true
        m.reconcile(force: true)
        check(d.writes.last == .secureInput, "手动暂停不能撤掉安全输入保护")
        m.secureInput = false
        m.tapAvailable = true
        m.reconcile()
        check(m.applied == .unmapped && m.suspended, "退出保护保留手动暂停")
        m.suspended = false
        m.reconcile()
        check(m.applied == .normal, "手动恢复才重新接管")
        m.secureInput = true
        d.failInstall = true
        check(!m.reconcile() && !m.isInstalled && m.applied == .unmapped,
              "保护表安装失败撤下旧中转表，不假报保护成功")
        d.failUninstall = true
        check(!m.reconcile() && m.applied == nil, "安装与清理均失败保留未知状态和重试需求")
        d.failInstall = false
        d.failUninstall = false
        check(m.reconcile() && m.applied == .secureInput, "下一次重试可恢复保护")
        m.secureInput = false
        m.tapAvailable = false
        m.reconcile()
        check(m.applied == .unmapped, "退出安全输入时 tap 未就绪不安装中转表")
        m.secureInput = true
        m.running = false
        m.reconcile(force: true)
        check(m.applied == .unmapped, "停止服务优先清理，不残留保护表")
        m.reconcile()
        check(d.writes.last == .unmapped, "停止后的旧请求不恢复中转")
        let startup = Driver()
        startup.lifecycle.running = true
        startup.lifecycle.secureInput = true
        startup.lifecycle.reconcile()
        check(startup.writes == [.secureInput], "密码框中启动且无 tap 也直接安装保护表")

        var health = HealthSources(keysEnabled: true, bleConnected: true, tapAlive: false,
                                   mappingInstalled: true, secureInput: true)
        check(HealthMonitor.computeOverall(health) == .degraded([
            "安全输入保护中，自定义控制已暂停（方向、OK 和音量使用原生按键，释放后可恢复）"]),
              "安全输入下 tap 不可用不被误报为待重建故障")
        health.mappingInstalled = false
        if case .broken(let reasons) = HealthMonitor.computeOverall(health) {
            check(reasons.contains { $0.contains("保护映射未就绪") }, "保护失败明确提示实体键盘")
        } else { check(false, "保护失败不能显示正常") }
        checkEngine(check)
        if passed { print("PASS  安全输入保护映射、生命周期、失败重试与动作隔离") }
        return passed
    }

    private static func checkEngine(_ check: (Bool, String) -> Void) {
        let runner = Runner()
        var timers: [() -> Void] = []
        var config = MappingConfig()
        config.profiles = ["global": [
            "tv": KeyBinding(tap: .system("mute"), hold: .layerToggle(2), double: .system("play_pause")),
            "power": KeyBinding(tap: .layerToggle(1)),
        ]]
        let e = MappingEngine(config: config, runner: runner, delegate: nil,
                              dispatch: { $0() }, scheduleAfter: { _, work in timers.append(work) })
        func send(_ key: RemoteKey, _ down: Bool) {
            e.handle(ButtonEvent(key: key, isDown: down, timeNs: 0))
        }
        var closed = 0
        e.onEscapeHatch = { closed += 1 }
        send(.power, true); send(.power, false)
        check(e.tapRoute.effectiveLayer == 1, "准备锁定层")
        send(.tv, true)
        e.setSecureInputActive(true)
        timers.forEach { $0() }
        check(e.tapRoute.effectiveLayer == 0 && !e.tapRoute.okDown && closed == 1,
              "保护清层、清按住状态、关闭浮层，旧长按失效")
        for key in RemoteKey.allCases { send(key, true); send(key, false) }
        check(runner.actions.isEmpty, "保护期间包含返回键在内的动作全部丢弃")
        e.setSecureInputActive(false)
        send(.tv, false)
        check(runner.actions.isEmpty, "跨模式孤儿 keyUp 不补触发")
        send(.tv, true); send(.tv, false)
        e.setSecureInputActive(true)
        e.setSecureInputActive(false)
        timers.forEach { $0() }
        check(runner.actions.isEmpty, "进出保护使待决双击作废")
        send(.tv, true); send(.tv, false)
        let due = timers; timers.removeAll(); due.forEach { $0() }
        check(runner.actions == [.system("mute")], "退出后新的短按正常执行一次")
        runner.actions.removeAll()
        e.setSuspended(true)
        e.setSecureInputActive(true); e.setSecureInputActive(false)
        send(.tv, true); send(.tv, false)
        check(e.isSuspended && runner.actions.isEmpty, "安全输入结束不解除用户暂停")
        e.setSuspended(false)
        runner.run(.macro(steps: [.delay(ms: 60_000), .action(.system("mute"))]))
        e.setSecureInputActive(true)
        let deadline = Date().addingTimeInterval(1)
        while MacroEngine.shared.isRunning && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        check(!MacroEngine.shared.isRunning && runner.actions.isEmpty, "进入保护唤醒长延时宏并取消后续动作")
        e.setSecureInputActive(false)

        // 主调度尚未排空时连续进入/退出/进入，旧退出不能重新打开入口。
        var pending: [() -> Void] = []
        let queued = MappingEngine(config: config, runner: runner, delegate: nil,
                                   dispatch: { pending.append($0) }, scheduleAfter: { _, _ in })
        queued.setSecureInputActive(true)
        queued.setSecureInputActive(false)
        queued.setSecureInputActive(true)
        pending.removeFirst()(); pending.removeFirst()()
        check(queued.isSecureInputActive, "迟到的退出清理不能解除较新的保护")
        pending.removeFirst()()
        queued.setSecureInputActive(false)
        pending.removeFirst()()
        check(!queued.isSecureInputActive, "最后一次退出完成后可恢复入口")
    }
}
