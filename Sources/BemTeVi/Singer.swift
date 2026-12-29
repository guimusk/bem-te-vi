import AVFoundation
import BirdCore
import BirdKit
import CoreAudio
import Observation

/// Moves the bird in time with its sounds. The menu bar and the panel read the same pose.
@MainActor @Observable
final class Singer {
    /// Changes on each performance; nil while the bird is quiet.
    private(set) var current: (cue: Cue, started: Date)?
    @ObservationIgnored private var last: (cue: Cue, started: Date)?
    @ObservationIgnored private var rules = SoundRules()
    @ObservationIgnored private var player: AVAudioPlayer?

    func ask(_ cue: Cue, works: Set<String>, soundOn: Bool) -> SoundRules.Answer {
        rules.ask(cue, works: works, now: .now, soundOn: soundOn, inCall: Self.microphoneInUse)
    }

    /// Starts the movement now. If the same one is already under way, it gets to finish.
    func perform(_ cue: Cue, withSound: Bool = false) {
        guard current?.cue != cue else { return }
        if !withSound {
            // One second of slack after the end: a late notification of the same sound doesn't restart it.
            let echo = last.map { $0.cue == cue && (0..<cue.act.length + 1).contains(-$0.started.timeIntervalSinceNow) }
            guard current == nil, echo != true else { return }
        }
        let started = Date.now
        current = (cue, started)
        last = current
        if withSound { playDirectly(cue) }
        Task {
            try? await Task.sleep(for: .seconds(cue.act.length))
            // Another one may have taken its place.
            if current?.started == started { current = nil }
        }
    }

    func pose(at date: Date, reduceMotion: Bool) -> Pose {
        guard let current else { return .rest }
        let act = current.cue.act
        return reduceMotion ? act.still : act.pose(at: date.timeIntervalSince(current.started))
    }

    /// Used by the "Ouvir" buttons and when macOS notifications are blocked. Normally the notification plays the
    /// sound, which respects Focus and the person's choices in System Settings.
    private func playDirectly(_ cue: Cue) {
        player?.stop()
        #if DEBUG
        // `-sound NO`: the demo moves the bird without a sound.
        if UserDefaults.standard.object(forKey: "sound") != nil, !UserDefaults.standard.bool(forKey: "sound") { return }
        #endif
        player = Bundle.main.url(forResource: cue.file, withExtension: nil).flatMap {
            try? AVAudioPlayer(contentsOf: $0)
        }
        player?.play()
    }

    /// Some app is recording now, probably in a call. This neither opens the microphone nor asks for permission.
    /// It asks app by app: a headset that plays and records on one device would look busy just by playing music.
    static var microphoneInUse: Bool { !listeners.isEmpty }

    /// Apps that are recording, except the "Hey Siri" service, which listens all the time.
    static var listeners: [String] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes) == noErr else { return [] }
        return processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).filter(isListening).map(bundleID)
            .filter { !$0.hasPrefix("com.apple.CoreSpeech") && !$0.hasPrefix("com.apple.corespeech") }
    }

    private static func isListening(_ process: AudioObjectID) -> Bool {
        var running = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var input = address(kAudioProcessPropertyIsRunningInput)
        return AudioObjectGetPropertyData(process, &input, 0, nil, &size, &running) == noErr && running != 0
    }

    private static func bundleID(_ process: AudioObjectID) -> String {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var id = address(kAudioProcessPropertyBundleID)
        guard AudioObjectGetPropertyData(process, &id, 0, nil, &size, &name) == noErr else { return "" }
        return name?.takeRetainedValue() as String? ?? ""
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}

extension Cue {
    /// In the app's Resources. `tools/song.py` and `tools/sounds.py` make them.
    var file: String { self == .commit ? "bem-te-vi.caf" : "\(rawValue).caf" }

    var act: Act {
        switch self {
        case .started: .started
        case .commit: .song
        case .pull: .pull
        case .merge: .merge
        case .passed: .passed
        case .failed: .failed
        }
    }
}
