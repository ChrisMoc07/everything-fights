import Foundation

/// Where demo mode opens, from launch arguments like `-tab 2 -battleMode arena`.
/// CI uses these to screenshot every screen.
struct DemoRoute {
    var tab = 0
    var battleMode: String?
    var detail: String?
    var inspect: String?
    var marketDetail: String?
    var reveal: String?
    var autoFight = false
    var inbox = false
    var trades = false
    var road = false

    static func fromLaunchArguments(_ d: UserDefaults = .standard) -> DemoRoute {
        DemoRoute(tab: d.integer(forKey: "tab"), battleMode: d.string(forKey: "battleMode"), detail: d.string(forKey: "detail"),
                  inspect: d.string(forKey: "inspect"), marketDetail: d.string(forKey: "marketDetail"),
                  reveal: d.string(forKey: "reveal"), autoFight: d.bool(forKey: "autoFight"), inbox: d.bool(forKey: "inbox"),
                  trades: d.bool(forKey: "trades"), road: d.bool(forKey: "road"))
    }
}
