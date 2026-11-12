import CockpitPhoneUI
import SwiftUI

@main struct CockpitPhoneApp: App {
  private let sample = Bundle.main.url(forResource: "synthetic", withExtension: "xml")

  var body: some Scene {
    WindowGroup {
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--phone-capture"), let sample {
        PhoneCaptureHost(fixture: sample)
      } else {
        PhoneRootView(sampleURL: sample)
      }
      #else
      PhoneRootView(sampleURL: sample)
      #endif
    }
  }
}
