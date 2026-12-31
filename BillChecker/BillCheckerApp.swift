import BillCore
import SwiftUI

@main
struct BillCheckerApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup { HomeView().environmentObject(model).task { await DemoLaunch.run(model) } }
    }
}

// Launch args for screenshots/demos (-demo, -demoScreen, -lang); unused in normal launches.
enum DemoLaunch {
    static var screen: String? { UserDefaults.standard.string(forKey: "demoScreen") }

    @MainActor static func run(_ model: AppModel) async {
        let d = UserDefaults.standard
        if let lang = d.string(forKey: "lang"), Lang(rawValue: lang) != nil { model.langCode = lang }
        for name in (d.string(forKey: "demo") ?? "").split(separator: ",").map(String.init) {
            if let url = model.sampleURL(name) { await model.open(url: url, name: name) }
        }
    }
}
