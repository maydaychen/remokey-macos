import Foundation

// MARK: - 语音链路（M1）

final class VoiceBridgeApp: ATVVBridgeDelegate {
    private let decoder = ADPCMDecoder()
    private let post: PCMPostprocessor
    private let sink: PCMSink
    private let audio: AudioStreaming
    private let engageInput: (String) -> Bool
    private let restoreInput: () -> Void
    private let beginTrigger: (VoiceTriggerConfig?) -> Void
    private var pendingAudioStart = false
    private var sessionFailed = false
    private let verbose: Bool
    private let audioActivity: AudioActivityCoordinator
    private weak var usageStatistics: UsageStatisticsStore?

    /// 配置位：GUI 主线程写、ATVV 队列读——锁保护（Bool 竞态读写是未定义行为，
    /// 且会话中途切换会导致 stop 侧清理判断错位，见下方会话锁存）。
    private let cfgLock = NSLock()
    private var _switchInput: Bool
    private var _doubao: Bool
    private var forwardAudio = true // CLI 默认保持纯音频输出能力；GUI 显式配置模式。
    private var _gainDB: Double
    private var sessionForwardsAudio = false
    private var ignoredVoiceSession = false

    /// 原子更新下一次会话的策略，不改变已开始会话的清理责任。
    func configureInput(forwardAudio: Bool, switchInput: Bool, triggerTool: Bool) {
        cfgLock.withLock {
            self.forwardAudio = forwardAudio
            _switchInput = switchInput && forwardAudio
            _doubao = triggerTool
        }
    }
    /// GUI 语音页可切换（模式 A=true / 模式 B=false）。
    var switchInput: Bool {
        get { cfgLock.lock(); defer { cfgLock.unlock() }; return _switchInput }
        set { cfgLock.lock(); _switchInput = newValue; cfgLock.unlock() }
    }
    /// 是否触发豆包（模式 off=false）。
    var doubao: Bool {
        get { cfgLock.lock(); defer { cfgLock.unlock() }; return _doubao }
        set { cfgLock.lock(); _doubao = newValue; cfgLock.unlock() }
    }
    /// GUI 修改后在下一次语音会话开始时应用，避免处理 PCM 时并发改增益。
    var gainDB: Double {
        get { cfgLock.lock(); defer { cfgLock.unlock() }; return _gainDB }
        set { cfgLock.lock(); _gainDB = newValue; cfgLock.unlock() }
    }

    /// 会话锁存（cfgLock 保护）：一次语音会话实际执行过的操作。stop/结束只按锁存
    /// 状态对称清理——会话中把模式切到 off/macMic 不能跳过已做操作的回滚。
    private var sessionActive = false
    private var sessionSwitchedMic = false
    private var sessionDoubao = false
    private var sessionID: UInt64 = 0
    private var learningVoiceSession = false // ATVV 队列独占；整段识别语音直到 STOP 都忽略

    /// GUI 状态反馈钩子（ATVV 队列回调）。
    var onConnection: ((Bool, String?) -> Void)?
    var onVoiceActive: ((Bool) -> Void)?
    var onVoiceError: ((String) -> Void)?
    /// GUI 注入：在一次语音会话开始时，按最近的前台 App 解析快捷键。
    var resolveTriggerConfig: (() -> VoiceTriggerConfig)?

    /// 语音会话期间默认麦克风的切换目标（前缀匹配；默认 BlackHole，配置可换）。
    private let micDeviceName: String

    init(outputName: String?, wavPath: String?, gainDB: Double, verbose: Bool,
         switchInput: Bool, doubao: Bool, micDeviceName: String = "BlackHole",
         extraSink: PCMSink? = nil,
         audioActivity: AudioActivityCoordinator = AudioActivityCoordinator(),
         usageStatistics: UsageStatisticsStore? = nil,
         audio: AudioStreaming? = nil,
         engageInput: @escaping (String) -> Bool = { DefaultInput.engage(deviceName: $0) },
         restoreInput: @escaping () -> Void = { DefaultInput.restore() },
         beginTrigger: @escaping (VoiceTriggerConfig?) -> Void = { VoiceTrigger.begin(config: $0) }) {
        self.post = PCMPostprocessor(gainDB: gainDB)
        self.verbose = verbose
        self._switchInput = switchInput
        self._doubao = doubao
        self._gainDB = gainDB
        self.micDeviceName = micDeviceName
        self.audioActivity = audioActivity
        self.usageStatistics = usageStatistics
        self.audio = audio ?? AudioBridge(deviceName: outputName)
        self.engageInput = engageInput
        self.restoreInput = restoreInput
        self.beginTrigger = beginTrigger
        var sinks: [PCMSink] = []
        if let wavPath {
            sinks.append(WAVSink(url: URL(fileURLWithPath: wavPath)))
        }
        if let extraSink { sinks.append(extraSink) }
        self.sink = sinks.count == 1 ? sinks[0] : TeeSink(sinks)
    }

    func atvvLog(_ message: String) {
        if verbose { log(message) }
    }

    func atvvConnected(deviceName: String) {
        log("已连接: \(deviceName)")
        print("READY")
        onConnection?(true, deviceName)
    }

    func atvvDisconnected(error: String?) {
        forceEndSessionIfActive()
        log("断开连接\(error.map { ": \($0)" } ?? "")（自动重连中）")
        onConnection?(false, nil)
    }

    func atvvVoiceStarted() {
        let policy = cfgLock.withLock { (forwardAudio, _switchInput, _doubao, _gainDB) }
        ignoredVoiceSession = !policy.0 && !policy.2
        guard !ignoredVoiceSession else { return }
        learningVoiceSession = !KeyLearningGate.shared.beginVoice()
        if learningVoiceSession { return }
        audioActivity.beginRemoteVoice()
        sessionForwardsAudio = policy.0
        // 切到 Mac 麦克风时先履行上一段遥控语音的恢复责任。
        if !sessionForwardsAudio { audioActivity.restoreInputNow() }
        log("语音开始")
        onVoiceActive?(true)
        // 会话锁存：本会话按此刻的配置执行并记录实际做过的操作，
        // 结束/stop 只按锁存值对称回滚（会话中途改配置不影响本会话清理）。
        let (wantSwitch, wantDoubao, sessionGainDB): (Bool, Bool, Double) = {
            cfgLock.lock(); defer { cfgLock.unlock() }
            sessionActive = true
            sessionID &+= 1
            sessionSwitchedMic = false   // 真正切换后才置位，见 atvvAudioFrame 的 pendingMicSwitch 分支
            sessionDoubao = policy.2
            return (policy.1, policy.2, policy.3)
        }()
        // 抖动幽灵会话（有 START/STOP 但零音频帧）不做任何有副作用的操作：
        // 麦克风切换和豆包触发一样，等第一个真实音频帧到达再执行——否则遥控器
        // BLE START/STOP 每次抖动都会拿系统默认输入设备开刀一次，Bluetooth 耳机
        // 据此重新协商音频 profile，每次都炸出一下可闻的杂音。
        pendingMicSwitch = wantSwitch
        pendingTrigger = wantDoubao
        pendingAudioStart = sessionForwardsAudio
        sessionFailed = false
        cfgLock.lock(); triggered = false; cfgLock.unlock()
        decoder.reset(predictor: 0, stepIndex: 0)
        post.setGain(dB: sessionGainDB)
        post.reset()
        if sessionForwardsAudio { sink.streamStarted(sampleRate: 16000) }
    }

    private var pendingMicSwitch = false
    private var pendingTrigger = false
    private var triggered = false

    func atvvVoiceStopped() {
        if ignoredVoiceSession { ignoredVoiceSession = false; return }
        if learningVoiceSession { learningVoiceSession = false; return }
        defer { KeyLearningGate.shared.endVoice() }
        log("语音结束")
        onVoiceActive?(false)
        pendingMicSwitch = false
        pendingTrigger = false
        let (didSwitch, didDoubao, didTrigger): (Bool, Bool, Bool) = {
            cfgLock.lock(); defer { cfgLock.unlock() }
            let r = (sessionSwitchedMic, sessionDoubao, triggered)
            sessionActive = false
            sessionSwitchedMic = false
            sessionDoubao = false
            return r
        }()
        if didDoubao && didTrigger { VoiceTrigger.end() } // 只有真正触发过才停
        // 零帧会话也继承并释放上一段的恢复责任；定时器由共享路由队列统一作废。
        audioActivity.scheduleInputRestore(didSwitch ? restoreInput : nil)
        if sessionForwardsAudio {
            audio.streamStopped()
            sink.streamStopped()
        }
        usageStatistics?.endVoiceSession(sessionID)
        audioActivity.endRemoteVoice()
    }

    /// 服务停止兜底：语音会话仍在进行时按锁存状态强制收尾
    ///（松开触发键、还原默认麦克风），防止 stop 后修饰键粘住/麦克风停在 BlackHole。
    func forceEndSessionIfActive() {
        defer { KeyLearningGate.shared.endVoice() }
        learningVoiceSession = false
        ignoredVoiceSession = false
        pendingMicSwitch = false
        pendingTrigger = false
        let (active, didSwitch): (Bool, Bool) = {
            cfgLock.lock(); defer { cfgLock.unlock() }
            let r = (sessionActive, sessionSwitchedMic)
            sessionActive = false
            sessionSwitchedMic = false
            sessionDoubao = false
            return r
        }()
        if active {
            log("语音链路停止：会话仍在进行，强制收尾")
            onVoiceActive?(false)
            if sessionForwardsAudio {
                audio.stopImmediately()
                sink.streamStopped()
            }
        }
        // 即使 ATVV 已先发 VoiceStopped，普通 end 仍可能在等待最短按住/去抖；
        // 服务停止必须无条件取消延迟并同步补 keyUp/恢复输入法。
        VoiceTrigger.shutdown()
        audioActivity.restoreInputNow(didSwitch ? restoreInput : nil)
        usageStatistics?.endVoiceSession(sessionID)
        audioActivity.endRemoteVoice()
    }

    func atvvAudioFrame(_ frame: Data, sync: (predictor: Int16, stepIndex: Int)?) {
        guard !ignoredVoiceSession, !learningVoiceSession, !sessionFailed, !frame.isEmpty,
              cfgLock.withLock({ sessionActive }) else { return }
        if pendingAudioStart {
            pendingAudioStart = false
            if case .failure(let error) = audio.startStream(sampleRate: 16000) {
                failVoiceSession(error.localizedDescription)
                return
            }
        }
        if pendingMicSwitch {
            pendingMicSwitch = false
            let engaged = engageInput(micDeviceName)
            cfgLock.lock(); sessionSwitchedMic = engaged; cfgLock.unlock()
            guard engaged else {
                failVoiceSession("无法切换到指定麦克风“\(micDeviceName)”，本次语音已停止，按键功能不受影响")
                return
            }
            log("默认麦克风 → \(micDeviceName)")
        }
        if pendingTrigger {
            pendingTrigger = false
            cfgLock.lock(); triggered = true; cfgLock.unlock()
            beginTrigger(resolveTriggerConfig?())
        }
        guard sessionForwardsAudio else { return }
        if let sync {
            decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
        }
        let samples = post.process(decoder.decode(frame))
        usageStatistics?.recordVoiceSamples(samples.count, sessionID: sessionID)
        audio.write(samples)
        sink.write(samples)
    }

    private func failVoiceSession(_ message: String) {
        sessionFailed = true
        pendingMicSwitch = false
        pendingTrigger = false
        audio.stopImmediately()
        // 也还原上一段会话被本次 START 取消的延迟恢复。
        audioActivity.restoreInputNow(restoreInput)
        cfgLock.withLock { sessionSwitchedMic = false }
        onVoiceActive?(false)
        log("语音失败：\(message)")
        onVoiceError?(message)
        // 保留互斥门至遥控器 STOP，丢弃本段后续音频，下一次 START 可重试。
    }
}
