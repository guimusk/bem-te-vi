import AVFoundation
import BirdCore
import BirdKit
import CoreAudio
import Observation

/// Moves the bird in time with its song. The menu bar and the panel read the same pose.
@MainActor @Observable
final class Singer {
    /// Changes on each performance; nil while the bird is quiet.
    private(set) var started: Date?
    @ObservationIgnored private var rules = SongRules()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var lastStart = Date.distantPast

    static let sound = "bem-te-vi.caf"

    func ask(works: Set<String>, soundOn: Bool) -> SongRules.Answer {
        rules.ask(works: works, now: .now, soundOn: soundOn, inCall: Self.microphoneInUse)
    }

    /// Starts the movement now. If one is already under way, it gets to finish.
    func perform(withSound: Bool = false) {
        // One second of slack after the end: a late notification of the same song doesn't restart it.
        let echo = (0..<Performance.length + 1).contains(Date.now.timeIntervalSince(lastStart))
        guard started == nil, withSound || !echo else { return }
        started = .now
        lastStart = .now
        if withSound { playDirectly() }
        Task {
            try? await Task.sleep(for: .seconds(Performance.length))
            started = nil
        }
    }

    func pose(at date: Date, reduceMotion: Bool) -> Pose {
        guard let started else { return .rest }
        return reduceMotion ? .still : Performance.pose(at: date.timeIntervalSince(started))
    }

    /// Used by the "Ouvir" button and when macOS notifications are blocked. Normally the notification plays the
    /// sound, which respects Focus and the person's choices in System Settings.
    private func playDirectly() {
        if player == nil, let url = Bundle.main.url(forResource: Self.sound, withExtension: nil) {
            player = try? AVAudioPlayer(contentsOf: url)
        }
        player?.currentTime = 0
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
