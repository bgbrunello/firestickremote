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

struct FireApp: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let shortName: String
    let packages: [String]
    let colorHex: UInt
    let isSettings: Bool

    var color: Color {
        Color(
            red: Double((colorHex >> 16) & 0xff) / 255.0,
            green: Double((colorHex >> 8) & 0xff) / 255.0,
            blue: Double(colorHex & 0xff) / 255.0
        )
    }

    static let defaultPinnedIds = ["prime", "netflix", "youtube", "paramount"]

    static let catalog: [FireApp] = [
        FireApp(id: "prime", name: "Prime Video", shortName: "Prime", packages: ["com.amazon.avod"], colorHex: 0x00A8E1, isSettings: false),
        FireApp(id: "netflix", name: "Netflix", shortName: "Netflix", packages: ["com.netflix.ninja"], colorHex: 0xE50914, isSettings: false),
        FireApp(id: "youtube", name: "YouTube", shortName: "YouTube", packages: ["com.amazon.firetv.youtube", "com.google.android.youtube.tv"], colorHex: 0xFF1F1F, isSettings: false),
        FireApp(id: "paramount", name: "Paramount+", shortName: "Paramount+", packages: ["com.cbs.ca", "com.cbs.ott"], colorHex: 0x0064FF, isSettings: false),
        FireApp(id: "disney", name: "Disney+", shortName: "Disney+", packages: ["com.disney.disneyplus"], colorHex: 0x113CCF, isSettings: false),
        FireApp(id: "max", name: "Max", shortName: "Max", packages: ["com.wbd.stream", "com.hbo.hbonow"], colorHex: 0x002BE7, isSettings: false),
        FireApp(id: "globoplay", name: "Globoplay", shortName: "Globo", packages: ["com.globo.globotv"], colorHex: 0xFB0234, isSettings: false),
        FireApp(id: "spotify", name: "Spotify", shortName: "Spotify", packages: ["com.spotify.tv.android"], colorHex: 0x1DB954, isSettings: false),
        FireApp(id: "twitch", name: "Twitch", shortName: "Twitch", packages: ["tv.twitch.android.app"], colorHex: 0x9146FF, isSettings: false),
        FireApp(id: "stremio", name: "Stremio", shortName: "Stremio", packages: ["com.stremio.one"], colorHex: 0x7B5BF5, isSettings: false),
        FireApp(id: "plex", name: "Plex", shortName: "Plex", packages: ["com.plexapp.android"], colorHex: 0xE5A00D, isSettings: false),
        FireApp(id: "appletv", name: "Apple TV", shortName: "Apple TV", packages: ["com.apple.atve.amazon.appletv"], colorHex: 0x3A3A3C, isSettings: false),
        FireApp(id: "crunchyroll", name: "Crunchyroll", shortName: "Crunchy", packages: ["com.crunchyroll.crunchyroid"], colorHex: 0xF47521, isSettings: false),
        FireApp(id: "pluto", name: "Pluto TV", shortName: "Pluto", packages: ["tv.pluto.android"], colorHex: 0x222222, isSettings: false),
        FireApp(id: "smarttube", name: "SmartTube", shortName: "SmartTube", packages: ["com.liskovsoft.smarttubetv.beta", "com.teamsmart.videomanager.tv"], colorHex: 0xCC0000, isSettings: false),
        FireApp(id: "settings", name: "Configurações", shortName: "Config", packages: ["com.amazon.tv.settings.v2"], colorHex: 0x636366, isSettings: true),
    ]

    /// Builds a friendly `FireApp` entry for any user-installed package found via `pm list packages -3`.
    static func fromDiscoveredPackage(_ pkg: String) -> FireApp {
        if let known = catalog.first(where: { $0.packages.contains(pkg) }) {
            return known
        }
        let segments = pkg.split(separator: ".").map(String.init)
        let ignored: Set<String> = ["com", "org", "net", "tv", "br", "android", "app", "firetv", "amazon", "mobile", "ott", "leanback"]
        let meaningful = segments.filter { !ignored.contains($0.lowercased()) }
        let rawName = (meaningful.last ?? segments.last ?? pkg)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        let display = rawName.prefix(1).uppercased() + rawName.dropFirst()
        let short = String(display.prefix(9))

        let palette: [UInt] = [0xFF6A00, 0x0A84FF, 0x30D158, 0xBF5AF2, 0xFF375F, 0x64D2FF, 0xFF9F0A, 0x5E5CE6]
        let hash = pkg.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let colorHex = palette[abs(hash) % palette.count]

        return FireApp(
            id: "pkg:\(pkg)",
            name: display,
            shortName: short,
            packages: [pkg],
            colorHex: colorHex,
            isSettings: false
        )
    }
}

enum ConnectionStatus: Equatable {
    case disconnected
    case connecting
    case awaitingAuth
    case connected
    case error(String)
}
