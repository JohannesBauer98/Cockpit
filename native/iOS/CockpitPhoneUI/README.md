# CockpitPhoneUI

The SwiftUI library linked by the iPhone app. Its root composes the shared document session with the compact app's navigation, file pickers and feature views.

- `AppShell/` owns navigation, document pickers and composition.
- `DesignSystem/` holds common iPhone controls and layout.
- `Features/` groups views by workflow within the same SwiftPM target.
- `Preview/` holds the debug screenshot scenes and renderer.

Use [shared state and presentation](../../Shared/README.md) when the Mac and
iPhone need the same behavior. Keep screen layout and system controls here.
