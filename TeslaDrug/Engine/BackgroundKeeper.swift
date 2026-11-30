import Foundation
import AVFoundation

/// iOS 会在 App 切到后台几秒后挂起进程，监听自然就停了。
/// 这里用一个 0 振幅的循环音频把进程钉在后台（UIBackgroundModes: audio）。
/// 静音，不占扬声器，也不影响别的声音。
final class BackgroundKeeper {
    static let shared = BackgroundKeeper()

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?

    private(set) var isRunning = false

    func start() {
        guard engine == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let e = AVAudioEngine()
            let p = AVAudioPlayerNode()
            e.attach(p)

            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2) else {
                return
            }
            e.connect(p, to: e.mainMixerNode, format: format)

            let frames: AVAudioFrameCount = 4_410      // 0.1 秒
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
                return
            }
            buffer.frameLength = frames
            // 缓冲区默认全 0 = 真静音

            try e.start()
            p.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            p.play()

            engine = e
            player = p
            isRunning = true
        } catch {
            isRunning = false
        }
    }

    func stop() {
        player?.stop()
        engine?.stop()
        engine = nil
        player = nil
        isRunning = false
        try? AVAudioSession.sharedInstance().setActive(false,
                                                       options: .notifyOthersOnDeactivation)
    }
}
