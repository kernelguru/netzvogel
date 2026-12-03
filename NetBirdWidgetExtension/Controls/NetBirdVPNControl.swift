import SwiftUI
import WidgetKit

@available(iOS 18.0, *)
struct NetBirdVPNControl: ControlWidget {

    static let kind = WidgetConstants.controlKind

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(
            kind: Self.kind,
            provider: VPNControlProvider()
        ) { state in
            ControlWidgetToggle(
                isOn: state.isActive,
                action: SetVPNStateIntent()
            ) { 
                Label("Netzvogel", systemImage: "bird.fill")
            }
            .tint(Color(red: 1.0, green: 0.76, blue: 0.10))
        }
        .displayName("Netzvogel")
        .description("Netzvogel im Kontrollzentrum verbinden oder trennen.")
    }
}
