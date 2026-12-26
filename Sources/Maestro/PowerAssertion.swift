import IOKit.pwr_mgt
import Foundation

/// Optionally prevents display sleep so lyrics stay visible ("Keep Screen Awake").
final class PowerAssertion {
    private var id: IOPMAssertionID = 0
    private(set) var active = false

    func setActive(_ on: Bool) {
        guard on != active else { return }
        if on {
            let ok = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Maestro keeping lyrics visible" as CFString,
                &id)
            active = (ok == kIOReturnSuccess)
        } else {
            IOPMAssertionRelease(id)
            id = 0
            active = false
        }
    }
}
