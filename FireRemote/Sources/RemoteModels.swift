import SwiftUI

enum RemoteKey: String {
    case up
    case down
    case left
    case right
    case select
    case enter
    case back
    case home
    case menu
    case playPause
    case rewind
    case fastForward
    case volumeUp
    case volumeDown
    case mute
    case power
    case backspace
    case space
    case search
    case settings

    var androidName: String {
        switch self {
        case .up: return "KEYCODE_DPAD_UP"
        case .down: return "KEYCODE_DPAD_DOWN"
        case .left: return "KEYCODE_DPAD_LEFT"
        case .right: return "KEYCODE_DPAD_RIGHT"
        case .select: return "KEYCODE_DPAD_CENTER"
        case .enter: return "KEYCODE_ENTER"
        case .back: return "KEYCODE_BACK"
        case .home: return "KEYCODE_HOME"
        case .menu: return "KEYCODE_MENU"
        case .playPause: return "KEYCODE_MEDIA_PLAY_PAUSE"
        case .rewind: return "KEYCODE_MEDIA_REWIND"
        case .fastForward: return "KEYCODE_MEDIA_FAST_FORWARD"
        case .volumeUp: return "KEYCODE_VOLUME_UP"
        case .volumeDown: return "KEYCODE_VOLUME_DOWN"
        case .mute: return "KEYCODE_VOLUME_MUTE"
        case .power: return "KEYCODE_POWER"
        case .backspace: return "KEYCODE_DEL"
        case .space: return "KEYCODE_SPACE"
        case .search: return "KEYCODE_SEARCH"
        case .settings: return "KEYCODE_SETTINGS"
        }
    }

    var androidCode: Int {
        switch self {
        case .up: return 19
        case .down: return 20
        case .left: return 21
        case .right: return 22
        case .select: return 23
        case .enter: return 66
        case .back: return 4
        case .home: return 3
        case .menu: return 82
        case .playPause: return 85
        case .rewind: return 89
        case .fastForward: return 90
        case .volumeUp: return 24
        case .volumeDown: return 25
        case .mute: return 164
        case .power: return 26
        case .backspace: return 67
        case .space: return 62
        case .search: return 84
        case .settings: return 176
        }
    }
}

struct FireApp: Identifiable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let packages: [String]
    let colorHex: UInt
    let isSettings: Bool
    let isPinned: Bool

    var color: Color {
        Color(
            red: Double((colorHex >> 16) & 0xff) / 255.0,
            green: Double((colorHex >> 8) & 0xff) / 255.0,
            blue: Double(colorHex & 0xff) / 255.0
        )
    }

    static let all: [FireApp] = [
        FireApp(id: "prime", name: "Prime Video", shortName: "Prime", packages: ["com.amazon.avod"], colorHex: 0x00A8E1, isSettings: false, isPinned: true),
        FireApp(id: "netflix", name: "Netflix", shortName: "Netflix", packages: ["com.netflix.ninja"], colorHex: 0xE50914, isSettings: false, isPinned: true),
        FireApp(id: "youtube", name: "YouTube", shortName: "YouTube", packages: ["com.amazon.firetv.youtube", "com.google.android.youtube.tv"], colorHex: 0xFF1F1F, isSettings: false, isPinned: true),
        FireApp(id: "paramount", name: "Paramount+", shortName: "Paramount+", packages: ["com.cbs.ca", "com.cbs.ott"], colorHex: 0x0064FF, isSettings: false, isPinned: true),
        FireApp(id: "disney", name: "Disney+", shortName: "D+", packages: ["com.disney.disneyplus"], colorHex: 0x113CCF, isSettings: false, isPinned: false),
        FireApp(id: "max", name: "Max", shortName: "Max", packages: ["com.wbd.stream", "com.hbo.hbonow"], colorHex: 0x002BE7, isSettings: false, isPinned: false),
        FireApp(id: "globoplay", name: "Globoplay", shortName: "G", packages: ["com.globo.globotv"], colorHex: 0xFB0234, isSettings: false, isPinned: false),
        FireApp(id: "spotify", name: "Spotify", shortName: "♪", packages: ["com.spotify.tv.android"], colorHex: 0x1DB954, isSettings: false, isPinned: false),
        FireApp(id: "settings", name: "Configurações", shortName: "⚙", packages: ["com.amazon.tv.settings.v2"], colorHex: 0x636366, isSettings: true, isPinned: false),
    ]

    static var pinned: [FireApp] {
        all.filter(\.isPinned)
    }
}

enum ConnectionStatus: Equatable {
    case disconnected
    case connecting
    case awaitingAuth
    case connected
    case error(String)
}
