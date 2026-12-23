import BillCore
import SwiftUI

@main
struct BillCheckerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(model)
                .task { await DemoLaunch.run(model) }
        }
    }
}

/// For demos and screenshots: `-demo <sample file>` opens a bundled sample on launch, `-demoScreen letters|line|settings`
/// opens a screen in it, `-lang es` switches language. Ignored in normal use.
enum DemoLaunch {
    static var screen: String? { UserDefaults.standard.string(forKey: "demoScreen") }

    @MainActor static func run(_ model: AppModel) async {
        let d = UserDefaults.standard
        if let lang = d.string(forKey: "lang"), Lang(rawValue: lang) != nil { model.langCode = lang }
        if let sample = d.string(forKey: "demo") {
            for name in sample.split(separator: ",").map(String.init) {
                if let url = model.sampleURL(name) { await model.open(url: url, name: name) }
            }
        }
    }
}
