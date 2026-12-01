import XCTest
import AppKit
@testable import Monitor

final class MonitorCoreTests: XCTestCase {
    func testBadgePollingRecoversFromPermissionChangesAndDockRestart() {
        let originalPIDProvider = MonitorService.dockProcessIdentifier
        let originalAttributeReader = MonitorService.copyAttributeValue
        let appName = "Test Viber"
        defer {
            MonitorService.unObserve(appName: appName)
            MonitorService.dockProcessIdentifier = originalPIDProvider
            MonitorService.copyAttributeValue = originalAttributeReader
        }

        var pid: pid_t? = 999999
        var allowed = true
        var iconPresent = true
        var badge: String? = "3"
        var badgeUpdates: [String?] = []
        let icon = AXUIElementCreateApplication(999998)
        let otherItem = AXUIElementCreateApplication(999996)
        MonitorService.dockProcessIdentifier = { pid }
        MonitorService.copyAttributeValue = { element, attribute, output in
            guard allowed else { return .apiDisabled }
            switch attribute as String {
            case kAXChildrenAttribute:
                let isItem = CFEqual(element, icon) || CFEqual(element, otherItem)
                output.pointee = (isItem ? [] : [iconPresent ? icon : otherItem]) as CFArray
            case kAXTitleAttribute:
                output.pointee = (CFEqual(element, icon) ? appName : "Other app") as CFString
            case "AXStatusLabel":
                guard let badge = badge else { return .noValue }
                output.pointee = badge as CFString
            default:
                return .attributeUnsupported
            }
            return .success
        }
        MonitorService.observe(appName: appName) { badgeUpdates.append($0) }

        // The fake PID cannot register Dock notifications; polling must still work.
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .readable)
        XCTAssertEqual(badgeUpdates.last!, "3")

        badge = nil
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .readable)
        XCTAssertNil(badgeUpdates.last!)

        allowed = false
        let updateCount = badgeUpdates.count
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .unavailable)
        XCTAssertEqual(badgeUpdates.count, updateCount, "Denied access must not be reported as an empty badge")

        allowed = true
        badge = "8"
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .readable)
        XCTAssertEqual(badgeUpdates.last!, "8")

        pid = nil
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .dockNotRunning)

        pid = 999997
        iconPresent = false
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .appNotInDock)
        XCTAssertNil(badgeUpdates.last!)

        iconPresent = true
        badge = "12"
        MonitorService.refreshBadges()
        XCTAssertEqual(MonitorService.dockReadStatus.value, .readable)
        XCTAssertEqual(badgeUpdates.last!, "12")
    }
}
