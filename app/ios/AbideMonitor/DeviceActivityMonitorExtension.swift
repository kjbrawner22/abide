// Target: AbideMonitor (Device Activity Monitor Extension).
// Also add ../Shared/AbideShared.swift to this target.

import DeviceActivity
import Foundation

/// Woken by the system at window boundaries and pass expiries, even when
/// Abide isn't running. Every callback just reconciles all shields.
final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        // A minute of lookahead in case the system wakes us just before the boundary.
        ShieldReconciler.reconcile(lookahead: 60)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        ShieldReconciler.reconcile(lookahead: 60)
    }
}
