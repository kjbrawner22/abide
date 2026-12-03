// Target: AbideShieldConfig (Shield Configuration Extension).
// Also add ../Shared/AbideShared.swift to this target.

import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Apple draws the shield; we supply its words. A verse, not a scolding.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        make()
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        make()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        make()
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        make()
    }

    private func make() -> ShieldConfiguration {
        let window = ShieldReconciler.strictestActiveWindow()
        let passage = AbideShared.currentPassage()
        let ink = UIColor(red: 0.93, green: 0.91, blue: 0.88, alpha: 1)
        let muted = UIColor(red: 0.60, green: 0.58, blue: 0.55, alpha: 1)
        let accent = UIColor(red: 0.66, green: 0.72, blue: 0.60, alpha: 1)
        let subtitle = passage.map { "\($0.text)\n— \($0.reference)\n\nWhat are you hoping to find?" }
            ?? "What are you hoping to find?"
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.07, green: 0.067, blue: 0.063, alpha: 0.92),
            icon: nil,
            title: ShieldConfiguration.Label(text: window?.name ?? "A quiet moment", color: muted),
            subtitle: ShieldConfiguration.Label(text: subtitle, color: ink),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: UIColor(red: 0.07, green: 0.067, blue: 0.063, alpha: 1)),
            primaryButtonBackgroundColor: accent,
            secondaryButtonLabel: ShieldConfiguration.Label(text: "Pause with Abide", color: muted)
        )
    }
}
