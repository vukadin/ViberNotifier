import AppKit
import Combine

let checkInterval: TimeInterval = 1.0

public enum DockReadStatus: Equatable {
    case checking
    case readable
    case appNotInDock
    case unavailable
    case dockNotRunning
}

public struct MonitorService {
    public static let dockReadStatus = CurrentValueSubject<DockReadStatus, Never>(.checking)
    public static let observerStatus = PassthroughSubject<Bool, Never>()
    // Injectable system calls keep permission and Dock restart handling testable.
    static var dockProcessIdentifier: () -> pid_t? = {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").last?.processIdentifier
    }
    static var copyAttributeValue = AXUIElementCopyAttributeValue
    private static var observedAppInfos: [String: ObservedAppInfo] = [:]
    private static var timer: Timer?
    private static var wakeObserver: NSObjectProtocol?
    private static var dockPID: pid_t?
    private static var dockObserver: AXObserver?

    public static func setupObservers() {
        guard timer == nil else { return }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            resetDockConnection()
            refreshBadges()
        }
        let pollTimer = Timer(timeInterval: checkInterval, repeats: true) { _ in
            refreshBadges()
        }
        timer = pollTimer
        RunLoop.main.add(pollTimer, forMode: .default)
        pollTimer.fire()
    }

    public static func observe(appName: String, bundleIdentifier: String? = nil, onUpdate: @escaping (String?) -> Void) {
        observedAppInfos[appName] = ObservedAppInfo(
            appElement: nil,
            bundleIdentifier: bundleIdentifier,
            onBadgeUpdate: onUpdate
        )
    }

    public static func unObserve(appName: String) {
        print("Un observe \(appName)")
        observedAppInfos.removeValue(forKey: appName)
    }

    public static func isMonitoredAppRunning(bundleIdentifier: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    public static func getBadgeText(appName: String) -> String? {
        guard let element = observedAppInfos[appName]?.appElement else { return nil }
        return try? readAttribute("AXStatusLabel" as CFString, from: element) as? String
    }

    private static func resetDockConnection() {
        if let observer = dockObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        dockObserver = nil
        dockPID = nil
        invalidateAppElements()
    }

    private static func invalidateAppElements() {
        for name in observedAppInfos.keys {
            observedAppInfos[name]?.appElement = nil
        }
    }

    static func refreshBadges() {
        let pid = dockProcessIdentifier()
        if pid != dockPID {
            resetDockConnection()
            dockPID = pid
        }
        guard let pid = pid else {
            publishStatus(.dockNotRunning)
            return
        }
        // Notifications only invalidate the cache. Polling works without them.
        if dockObserver == nil {
            attachDockObserver(pid: pid)
        }

        var updates: [() -> Void] = []
        var status: DockReadStatus = .readable
        for (name, info) in observedAppInfos {
            if let element = info.appElement {
                do {
                    let badge = try readAttribute("AXStatusLabel" as CFString, from: element)
                    updates.append { info.onBadgeUpdate(badge as? String) }
                    continue
                } catch {
                    observedAppInfos[name]?.appElement = nil
                }
            }
            do {
                let element = try findAppElement(appName: name, bundleIdentifier: info.bundleIdentifier, pid: pid)
                let badge = try element.flatMap { try readAttribute("AXStatusLabel" as CFString, from: $0) }
                observedAppInfos[name]?.appElement = element
                updates.append { info.onBadgeUpdate(badge as? String) }
                if element == nil && status != .unavailable {
                    status = .appNotInDock
                }
            } catch {
                // A failed read is not an empty badge. Retry automatically next tick.
                status = .unavailable
            }
        }
        if !observedAppInfos.isEmpty {
            publishStatus(status)
            updates.forEach { $0() }
        }
    }

    private static func publishStatus(_ status: DockReadStatus) {
        guard dockReadStatus.value != status else { return }
        dockReadStatus.send(status)
        observerStatus.send(status == .readable || status == .appNotInDock)
    }

    private static func attachDockObserver(pid: pid_t) {
        var candidate: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, _ in
            MonitorService.invalidateAppElements()
        }, &candidate) == .success, let observer = candidate else { return }

        let dock = AXUIElementCreateApplication(pid)
        for notification in [kAXCreatedNotification, kAXUIElementDestroyedNotification] {
            guard AXObserverAddNotification(observer, dock, notification as CFString, nil) == .success else { return }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        dockObserver = observer
    }

    private static func findAppElement(appName: String, bundleIdentifier: String?, pid: pid_t) throws -> AXUIElement? {
        let dock = AXUIElementCreateApplication(pid)
        let dockChildren = try getSubElements(root: dock)
        guard !dockChildren.isEmpty else { throw DockReadError.unavailable }

        let appURL = bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        let appPath = appURL?.standardizedFileURL.path
        let appFileName = appURL?.deletingPathExtension().lastPathComponent
        var titleMatch: AXUIElement?

        for child in dockChildren {
            if let appPath {
                let value = try readAttribute(kAXURLAttribute as CFString, from: child)
                if let dockItemURL = value as? URL {
                    if dockItemURL.standardizedFileURL.path == appPath {
                        return child
                    }
                    continue
                }
            }

            let title = try readAttribute(kAXTitleAttribute as CFString, from: child)
            if let title = title as? String, title == appName || title == appFileName {
                titleMatch = titleMatch ?? child
            }
        }

        return titleMatch
    }

    private static func getSubElements(root: AXUIElement) throws -> [AXUIElement] {
        guard let value = try readAttribute(kAXChildrenAttribute as CFString, from: root) else { return [] }
        guard let children = value as? [AXUIElement] else { throw DockReadError.unavailable }
        var result = children
        for child in children {
            result.append(contentsOf: try getSubElements(root: child))
        }
        return result
    }

    private static func readAttribute(_ attribute: CFString, from element: AXUIElement) throws -> CFTypeRef? {
        var value: CFTypeRef?
        switch copyAttributeValue(element, attribute, &value) {
        case .success:
            return value
        case .noValue, .attributeUnsupported:
            return nil
        default:
            throw DockReadError.unavailable
        }
    }
}

private enum DockReadError: Error {
    case unavailable
}

private struct ObservedAppInfo {
    var appElement: AXUIElement?
    let bundleIdentifier: String?
    let onBadgeUpdate: (String?) -> Void
}
