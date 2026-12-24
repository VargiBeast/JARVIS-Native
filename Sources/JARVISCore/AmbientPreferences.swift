import Foundation

/// Non-secret ambient preferences. Missing or malformed fields fall back individually,
/// so upgrades never discard unrelated device, voice, or privacy choices.
public struct AmbientPreferences: Codable, Equatable, Sendable {
    public var wakeEnabled = false
    public var sensitivity = 0.65
    public var clapGap = 0.75
    public var phoneSharing = false
    public var cloudContextSpeech = false
    public var appleMail = false
    public var localEmailSummary = true
    public var modelLayouts = false
    public var musicEnabled = false
    public var weatherEnabled = false
    public var latitude = ""
    public var longitude = ""
    public var weatherLabel = ""
    public var morningBriefing = false
    public var proactive = false
    public var proactiveDevice = true
    public var proactiveProvider = true
    public var proactiveCalendar = false
    public var proactiveMail = false
    public var proactiveTask = true
    public var spokenBriefing = false
    public var briefingMail = false
    public var briefingCalendar = false
    public var briefingPhone = false
    public var briefingWeather = false
    public var quietStart = 22
    public var quietEnd = 7
    public var awarenessEnabled = true
    public var awarenessCalendar = true
    public var awarenessMail = true
    public var awarenessScreen = true
    public var awarenessSystem = true
    public var awarenessPhone = true
    public var awarenessActivity = true
    public var automaticMemory = true
    public var everywhereEnabled = false
    public var observerEnabled = false
    /// Empty means notes from app and window names only.
    public var observerModel = ""
    public var observerReadsChats = false
    /// Show and confirm every action before it happens.
    public var ghostMode = false
    /// Rewind, habits and night sorting use what the Observer sees, encrypted on this Mac.
    public var rewindEnabled = false
    public var rewindDays = 7
    public var habitsEnabled = false
    public var nightSorting = false
    /// Keep a light local listener running for sounds in the room.
    public var earsEnabled = false
    public var macSoundEnabled = false
    /// A local model that accepts sound. Empty means measurements and sound labels only.
    public var hearingModel = ""
    public var cloudAudio = false
    /// Off until tried: with loud speakers JARVIS may hear itself.
    public var interruptByTalking = false
    /// Lets a cloud model see screen notes and personal results while it works.
    public var cloudPersonalContext = false
    /// Lets the enrolled iPhone and its Apple Watch say yes to a step.
    public var remoteApprovals = false
    /// Models that debate. Empty means the installed local ones.
    public var councilModels: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case wakeEnabled
        case sensitivity
        case clapGap
        case phoneSharing
        case cloudContextSpeech
        case appleMail
        case localEmailSummary
        case modelLayouts
        case musicEnabled
        case weatherEnabled
        case latitude
        case longitude
        case weatherLabel
        case morningBriefing
        case proactive
        case proactiveDevice
        case proactiveProvider
        case proactiveCalendar
        case proactiveMail
        case proactiveTask
        case spokenBriefing
        case briefingMail
        case briefingCalendar
        case briefingPhone
        case briefingWeather
        case quietStart
        case quietEnd
        case awarenessEnabled
        case awarenessCalendar
        case awarenessMail
        case awarenessScreen
        case awarenessSystem
        case awarenessPhone
        case awarenessActivity
        case automaticMemory
        case everywhereEnabled
        case observerEnabled
        case observerModel
        case observerReadsChats
        case ghostMode
        case rewindEnabled
        case rewindDays
        case habitsEnabled
        case nightSorting
        case earsEnabled
        case macSoundEnabled
        case hearingModel
        case cloudAudio
        case interruptByTalking
        case cloudPersonalContext
        case remoteApprovals
        case councilModels
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wakeEnabled = (try? c.decode(Bool.self, forKey: .wakeEnabled)) ?? wakeEnabled
        sensitivity = (try? c.decode(Double.self, forKey: .sensitivity)) ?? sensitivity
        clapGap = (try? c.decode(Double.self, forKey: .clapGap)) ?? clapGap
        phoneSharing = (try? c.decode(Bool.self, forKey: .phoneSharing)) ?? phoneSharing
        cloudContextSpeech = (try? c.decode(Bool.self, forKey: .cloudContextSpeech)) ?? cloudContextSpeech
        appleMail = (try? c.decode(Bool.self, forKey: .appleMail)) ?? appleMail
        localEmailSummary = (try? c.decode(Bool.self, forKey: .localEmailSummary)) ?? localEmailSummary
        modelLayouts = (try? c.decode(Bool.self, forKey: .modelLayouts)) ?? modelLayouts
        musicEnabled = (try? c.decode(Bool.self, forKey: .musicEnabled)) ?? musicEnabled
        weatherEnabled = (try? c.decode(Bool.self, forKey: .weatherEnabled)) ?? weatherEnabled
        latitude = (try? c.decode(String.self, forKey: .latitude)) ?? latitude
        longitude = (try? c.decode(String.self, forKey: .longitude)) ?? longitude
        weatherLabel = (try? c.decode(String.self, forKey: .weatherLabel)) ?? weatherLabel
        morningBriefing = (try? c.decode(Bool.self, forKey: .morningBriefing)) ?? morningBriefing
        proactive = (try? c.decode(Bool.self, forKey: .proactive)) ?? proactive
        proactiveDevice = (try? c.decode(Bool.self, forKey: .proactiveDevice)) ?? proactiveDevice
        proactiveProvider = (try? c.decode(Bool.self, forKey: .proactiveProvider)) ?? proactiveProvider
        proactiveMail = (try? c.decode(Bool.self, forKey: .proactiveMail)) ?? proactiveMail
        proactiveCalendar = (try? c.decode(Bool.self, forKey: .proactiveCalendar)) ?? proactiveCalendar
        proactiveTask = (try? c.decode(Bool.self, forKey: .proactiveTask)) ?? proactiveTask
        spokenBriefing = (try? c.decode(Bool.self, forKey: .spokenBriefing)) ?? spokenBriefing
        briefingMail = (try? c.decode(Bool.self, forKey: .briefingMail)) ?? briefingMail
        briefingCalendar = (try? c.decode(Bool.self, forKey: .briefingCalendar)) ?? briefingCalendar
        briefingPhone = (try? c.decode(Bool.self, forKey: .briefingPhone)) ?? briefingPhone
        briefingWeather = (try? c.decode(Bool.self, forKey: .briefingWeather)) ?? briefingWeather
        quietStart = (try? c.decode(Int.self, forKey: .quietStart)) ?? quietStart
        quietEnd = (try? c.decode(Int.self, forKey: .quietEnd)) ?? quietEnd
        awarenessEnabled = (try? c.decode(Bool.self, forKey: .awarenessEnabled)) ?? awarenessEnabled
        awarenessCalendar = (try? c.decode(Bool.self, forKey: .awarenessCalendar)) ?? awarenessCalendar
        awarenessMail = (try? c.decode(Bool.self, forKey: .awarenessMail)) ?? awarenessMail
        awarenessScreen = (try? c.decode(Bool.self, forKey: .awarenessScreen)) ?? awarenessScreen
        awarenessSystem = (try? c.decode(Bool.self, forKey: .awarenessSystem)) ?? awarenessSystem
        awarenessPhone = (try? c.decode(Bool.self, forKey: .awarenessPhone)) ?? awarenessPhone
        awarenessActivity = (try? c.decode(Bool.self, forKey: .awarenessActivity)) ?? awarenessActivity
        automaticMemory = (try? c.decode(Bool.self, forKey: .automaticMemory)) ?? automaticMemory
        remoteApprovals = (try? c.decode(Bool.self, forKey: .remoteApprovals)) ?? remoteApprovals
        councilModels = (try? c.decode([String].self, forKey: .councilModels)) ?? councilModels
        everywhereEnabled = (try? c.decode(Bool.self, forKey: .everywhereEnabled)) ?? everywhereEnabled
        observerEnabled = (try? c.decode(Bool.self, forKey: .observerEnabled)) ?? observerEnabled
        observerModel = (try? c.decode(String.self, forKey: .observerModel)) ?? observerModel
        observerReadsChats = (try? c.decode(Bool.self, forKey: .observerReadsChats)) ?? observerReadsChats
        rewindEnabled = (try? c.decode(Bool.self, forKey: .rewindEnabled)) ?? rewindEnabled
        rewindDays = (try? c.decode(Int.self, forKey: .rewindDays)) ?? rewindDays
        habitsEnabled = (try? c.decode(Bool.self, forKey: .habitsEnabled)) ?? habitsEnabled
        nightSorting = (try? c.decode(Bool.self, forKey: .nightSorting)) ?? nightSorting
        rewindDays = min(30, max(1, rewindDays))
        earsEnabled = (try? c.decode(Bool.self, forKey: .earsEnabled)) ?? earsEnabled
        macSoundEnabled = (try? c.decode(Bool.self, forKey: .macSoundEnabled)) ?? macSoundEnabled
        hearingModel = (try? c.decode(String.self, forKey: .hearingModel)) ?? hearingModel
        cloudAudio = (try? c.decode(Bool.self, forKey: .cloudAudio)) ?? cloudAudio
        interruptByTalking = (try? c.decode(Bool.self, forKey: .interruptByTalking)) ?? interruptByTalking
        ghostMode = (try? c.decode(Bool.self, forKey: .ghostMode)) ?? ghostMode
        cloudPersonalContext = (try? c.decode(Bool.self, forKey: .cloudPersonalContext)) ?? cloudPersonalContext
        sensitivity = sensitivity.isFinite ? min(1, max(0.2, sensitivity)) : 0.65
        clapGap = clapGap.isFinite ? min(1.2, max(0.35, clapGap)) : 0.75
        quietStart = min(23, max(0, quietStart)); quietEnd = min(23, max(0, quietEnd))
    }
}
