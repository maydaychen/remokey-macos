import Foundation

/// 覆盖设置到运行时的完整路径；音频、快捷键与登录项均使用替身。
@MainActor
enum PreferencesRegressionSelfTest {
    private final class Audio: AudioStreaming {
        var starts = 0
        var samples = 0
        var stops = 0
        var fails = true
        func startStream(sampleRate: Double) -> Result<Void, Error> {
            starts += 1
            return fails ? .failure(NSError(domain: "MissingAudio", code: 1)) : .success(())
        }
        func write(_ samples: [Int16]) { self.samples += samples.count }
        func streamStopped() { stops += 1 }
        func stopImmediately() { stops += 1 }
    }

    private final class Login: LoginItemManaging {
        var isEnabled = false
        var statusDescription = "未开启"
        var fails = true
        var needsApproval = false
        var writes = 0
        func setEnabled(_ on: Bool) -> (message: String, code: Int32) {
            writes += 1
            if fails { return ("模拟注册失败", 1) }
            isEnabled = on && !needsApproval
            statusDescription = needsApproval ? "等待系统批准" : (isEnabled ? "已开启" : "未开启")
            return (statusDescription, 0)
        }
    }

    static func run() -> Bool {
        var passed = true
        func check(_ condition: Bool, _ message: String) {
            if !condition { passed = false; print("FAIL  设置回归：\(message)") }
        }
        checkVoice(check)
        checkConfiguration(check)

        let login = Login()
        let model = AppModel(configURL: URL(fileURLWithPath: "/nonexistent/remokey-test.json"), loginItems: login)
        model.refreshLoginItem()
        check(login.writes == 0 && !model.loginItemEnabled, "读取登录状态不能触发注册")
        model.setLoginItemEnabled(true)
        check(!model.loginItemEnabled && model.loginItemMessage == "模拟注册失败", "登录注册失败回滚并显示错误")
        login.fails = false
        login.needsApproval = true
        model.setLoginItemEnabled(true)
        check(!model.loginItemEnabled && model.loginItemMessage == "等待系统批准", "等待批准不冒充已开启")
        login.needsApproval = false
        model.setLoginItemEnabled(true)
        check(model.loginItemEnabled, "重试成功显示实际状态")
        login.fails = true
        model.setLoginItemEnabled(false)
        check(model.loginItemEnabled, "注销失败仍显示实际开启状态")

        var visibility = VisibilityGeneration()
        visibility.setVisible(true)
        let oldHide = visibility.setVisible(false)
        visibility.setVisible(true)
        check(!visibility.canFinishHiding(oldHide), "重开后拒绝旧退场回调")
        let nextHide = visibility.setVisible(false)
        check(!visibility.canFinishHiding(oldHide) && visibility.canFinishHiding(nextHide), "只允许最后一次退场完成")
        return passed
    }

    private static func checkVoice(_ check: (Bool, String) -> Void) {
        for mode in VoiceMode.allCases {
            let audio = Audio()
            let activity = AudioActivityCoordinator()
            var triggers = 0
            var errors = 0
            var active: [Bool] = []
            let bridge = VoiceBridgeApp(outputName: "missing-output", wavPath: nil,
                gainDB: 0, verbose: false, switchInput: false, doubao: false,
                audioActivity: activity, audio: audio,
                engageInput: { _ in false }, restoreInput: {}, beginTrigger: { _ in triggers += 1 })
            let policy = VoiceModePolicy.resolve(mode: mode, routing: .manual)
            bridge.configureInput(forwardAudio: policy.forwardAudio,
                                  switchInput: policy.switchInput, triggerTool: policy.triggerTool)
            bridge.onVoiceActive = { active.append($0) }
            bridge.onVoiceError = { _ in errors += 1 }
            bridge.atvvVoiceStarted()
            bridge.atvvAudioFrame(Data(), sync: nil)
            check(triggers == 0 && audio.starts == 0, "\(mode) 零帧不启动输出或快捷键")
            bridge.atvvAudioFrame(Data([0x11, 0x22]), sync: nil)
            switch mode {
            case .off:
                check(audio.starts == 0 && triggers == 0 && active.isEmpty && activity.current == .idle,
                      "关闭模式不占用音频、不显示录音、不触发工具")
            case .macMic:
                check(audio.starts == 0 && triggers == 1 && errors == 0 && audio.samples == 0,
                      "Mac 麦克风不依赖 BlackHole，也不转发遥控器音频")
            case .remoteMic:
                check(audio.starts == 1 && errors == 1 && triggers == 0,
                      "遥控麦克风仍在输出失败时停止触发")
            }
            bridge.atvvVoiceStopped()
            check(activity.current == .idle, "\(mode) 结束释放会话")
            if mode == .off { check(active.isEmpty && audio.stops == 0, "关闭模式结束也没有音频副作用") }

            // 同一实例恢复遥控模式后可重试，切换设置不会吞掉当前会话的结束。
            audio.fails = false
            bridge.configureInput(forwardAudio: true, switchInput: false, triggerTool: false)
            bridge.atvvVoiceStarted()
            bridge.atvvAudioFrame(Data([0x11, 0x22]), sync: nil)
            bridge.configureInput(forwardAudio: false, switchInput: false, triggerTool: false)
            bridge.atvvVoiceStopped()
            check(audio.samples == 4 && activity.current == .idle, "\(mode) 后续会话恢复并按锁存状态收尾")
            let previousStarts = audio.starts
            bridge.atvvVoiceStarted()
            bridge.atvvAudioFrame(Data([0x11, 0x22]), sync: nil)
            bridge.atvvVoiceStopped()
            check(audio.starts == previousStarts && audio.samples == 4, "关闭设置从下一段生效")
        }
    }

    private static func checkConfiguration(_ check: (Bool, String) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("remokey-config-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("config.json")
            let broken = Data("{\"profiles\":{\"custom\":".utf8)
            try broken.write(to: url)
            let model = AppModel(configURL: url)
            check(model.configLoadWarning != nil, "损坏配置加载后显示持续警告")
            model.updateBinding(for: .power) { $0.tap = Action.none }
            let backups = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("config.broken-") }
            let backupMatches = backups.count == 1 ? try Data(contentsOf: backups[0]) == broken : false
            check(backupMatches, "保存前备份原始字节")
            check(model.configLoadWarning == nil && ConfigStore.load(from: url) != nil, "成功保存后解除加载警告")
            let secondBroken = Data("second-invalid-config".utf8)
            try secondBroken.write(to: url)
            check(ConfigStore.save(defaultConfig(), to: url), "再次损坏仍可独立备份")
            check(try Data(contentsOf: backups[0]) == broken, "不覆盖上次损坏文件备份")

            try broken.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
            check(!ConfigStore.save(defaultConfig(), to: url), "备份失败不得覆盖配置")
            check(try Data(contentsOf: url) == broken, "备份失败保留原文件")
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            check(ConfigStore.save(defaultConfig(), to: url), "权限恢复后允许保存重试")
        } catch { check(false, "配置隔离测试失败：\(error)") }
    }
}
