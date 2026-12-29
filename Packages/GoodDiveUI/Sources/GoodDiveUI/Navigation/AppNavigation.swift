import Foundation
import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// The five top-level destinations of the Variant A shell (SPEC §6.2).
///
/// The first four are the primary sections (sidebar entries and iPhone tab-bar
/// items); Settings is available from the sidebar and the iPhone tab bar.
public enum AppSection: String, CaseIterable, Hashable, Identifiable, Sendable {
    case diveLog
    case equipmentAndWeights
    case gasPlan
    case importDives
    case settings

    public var id: String { rawValue }

    /// The primary sections (sidebar entry order before Settings).
    ///
    /// Post-v1 (UI hidden, #69): `.equipmentAndWeights` stays in the enum so
    /// its screen and code survive, but no sidebar, rail or tab entry reaches it.
    public static let primarySections: [AppSection] = [
        .diveLog,
        .gasPlan,
        .importDives,
    ]

    /// Every section reachable from the sidebar or icon rail.
    public static let visibleSections: [AppSection] = primarySections + [.settings]

    /// Sections shown in the iPhone bottom tab bar: the primary sections
    /// plus Settings (SPEC §6.2).
    public static let tabBarSections: [AppSection] = [
        .diveLog,
        .gasPlan,
        .importDives,
        .settings,
    ]

    /// Full sidebar/tab title.
    public var title: String {
        switch self {
        case .diveLog: "Dive log"
        case .equipmentAndWeights: "Equipment & weights"
        case .gasPlan: "Gas plan"
        case .importDives: "Import"
        case .settings: "Settings"
        }
    }

    /// Compact title used inside the iPhone tab bar.
    public var tabTitle: String {
        switch self {
        case .diveLog: "Dives"
        case .equipmentAndWeights: "Equipment"
        case .gasPlan: "Gas plan"
        case .importDives: "Import"
        case .settings: "Settings"
        }
    }

    /// SF Symbol used by the sidebar, icon rail and tab bar.
    public var systemImage: String {
        switch self {
        case .diveLog: "book.closed"
        case .equipmentAndWeights: "scalemass"
        case .gasPlan: "gauge.with.dots.needle.67percent"
        case .importDives: "square.and.arrow.down"
        case .settings: "gearshape"
        }
    }

    public var isPrimary: Bool {
        Self.primarySections.contains(self)
    }
}

/// Pushed destinations inside a section's navigation stack.
///
/// Feature tickets #40–#43 fill in the screens behind these routes; the shell
/// owns pushing/popping so those tickets never redo navigation.
public enum AppRoute: Hashable, Sendable {
    /// Dive detail pushed from the dive log (SPEC §6.2).
    case diveDetail(id: UUID)
    /// Person management pushed from Settings (ticket #105).
    case managePeople
    /// Operator management pushed from Settings (ticket #107).
    case manageOperators
    /// Trip management pushed from Settings (ticket #108).
    case manageTrips

    public var screen: AppScreen {
        switch self {
        case let .diveDetail(id): .diveDetail(id: id)
        case .managePeople: .managePeople
        case .manageOperators: .manageOperators
        case .manageTrips: .manageTrips
        }
    }
}

/// The screen currently visible in the content column.
public enum AppScreen: Hashable, Sendable {
    case section(AppSection)
    case diveDetail(id: UUID)
    case managePeople
    case manageOperators
    case manageTrips

    /// The section whose sidebar/tab item should be highlighted.
    public var highlightedSection: AppSection {
        switch self {
        case let .section(section): section
        case .diveDetail: .diveLog
        case .managePeople: .settings
        case .manageOperators: .settings
        case .manageTrips: .settings
        }
    }
}

/// Runtime platform family for shell layout selection.
public enum AppPlatform: Equatable, Hashable, Sendable {
    case macOS
    case iPad
    case iPhone

    /// The platform this process is running on.
    @MainActor
    public static var current: AppPlatform {
        #if os(macOS)
            return .macOS
        #elseif canImport(UIKit)
            return UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        #else
            return .macOS
        #endif
    }
}

/// Variant A navigation chrome for a platform at an available content width
/// (SPEC §6.2; prototype resolution on issue #18).
///
/// - macOS: full sidebar + window toolbar.
/// - iPad: full sidebar at wide widths; 72 pt icon rail below the iPad mini
///   breakpoint so content keeps its width in portrait (744 pt) and landscape.
/// - iPhone: bottom tab bar for the four primary sections + Settings.
public enum NavigationLayout: Equatable, Sendable {
    case sidebar(width: Double)
    case iconRail(width: Double)
    case tabBar

    /// Below this width an iPad collapses the sidebar to the 72 pt icon rail
    /// (iPad mini portrait is 744 pt; regular iPad portrait is 820 pt).
    public static let iPadSidebarBreakpoint: Double = 800
    public static let macOSSidebarWidth: Double = 220
    public static let iPadSidebarWidth: Double = 240
    public static let iconRailWidth: Double = 72

    public static func resolve(platform: AppPlatform, availableWidth: Double) -> NavigationLayout {
        switch platform {
        case .macOS:
            return .sidebar(width: macOSSidebarWidth)
        case .iPad:
            if availableWidth < iPadSidebarBreakpoint {
                return .iconRail(width: iconRailWidth)
            }
            return .sidebar(width: iPadSidebarWidth)
        case .iPhone:
            return .tabBar
        }
    }

    public var showsSidebar: Bool {
        switch self {
        case .sidebar, .iconRail: true
        case .tabBar: false
        }
    }

    public var showsLabels: Bool {
        switch self {
        case .sidebar: true
        case .iconRail, .tabBar: false
        }
    }

    public var sidebarWidth: Double {
        switch self {
        case let .sidebar(width), let .iconRail(width): width
        case .tabBar: 0
        }
    }

    public var showsTabBar: Bool {
        self == .tabBar
    }
}
