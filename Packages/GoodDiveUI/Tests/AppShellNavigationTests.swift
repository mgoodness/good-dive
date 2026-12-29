import Testing
@testable import GoodDiveUI

@Suite("App shell navigation")
struct AppShellNavigationTests {
    @Test("Equipment & weights is hidden from v1: three primary sections plus Settings")
    func sectionInventory() {
        #expect(
            AppSection.allCases == [
                .diveLog,
                .equipmentAndWeights,
                .gasPlan,
                .importDives,
                .settings,
            ])
        #expect(
            AppSection.primarySections == [
                .diveLog,
                .gasPlan,
                .importDives,
            ])
        #expect(
            AppSection.visibleSections == [
                .diveLog,
                .gasPlan,
                .importDives,
                .settings,
            ])
        #expect(!AppSection.equipmentAndWeights.isPrimary)
        #expect(AppSection.diveLog.title == "Dive log")
        #expect(AppSection.equipmentAndWeights.title == "Equipment & weights")
        #expect(AppSection.gasPlan.title == "Gas plan")
        #expect(AppSection.importDives.title == "Import")
        #expect(AppSection.settings.title == "Settings")
        #expect(AppSection.diveLog.tabTitle == "Dives")
        #expect(AppSection.equipmentAndWeights.tabTitle == "Equipment")
        #expect(AppSection.gasPlan.tabTitle == "Gas plan")
        #expect(AppSection.importDives.tabTitle == "Import")
    }

    @Test("Layout resolution matches Variant A per platform and width")
    func layoutResolution() {
        #expect(NavigationLayout.resolve(platform: .macOS, availableWidth: 1180) == .sidebar(width: 220))
        #expect(NavigationLayout.resolve(platform: .iPad, availableWidth: 820) == .sidebar(width: 240))
        #expect(NavigationLayout.resolve(platform: .iPad, availableWidth: 1133) == .sidebar(width: 240))
        #expect(NavigationLayout.resolve(platform: .iPad, availableWidth: 744) == .iconRail(width: 72))
        #expect(NavigationLayout.resolve(platform: .iPad, availableWidth: 799) == .iconRail(width: 72))
        #expect(NavigationLayout.resolve(platform: .iPad, availableWidth: 800) == .sidebar(width: 240))
        #expect(NavigationLayout.resolve(platform: .iPhone, availableWidth: 392) == .tabBar)
        #expect(NavigationLayout.resolve(platform: .iPhone, availableWidth: 744) == .tabBar)
    }

    @Test("Sidebar layout describes platform chrome")
    func layoutProperties() {
        #expect(NavigationLayout.sidebar(width: 220).showsSidebar)
        #expect(NavigationLayout.iconRail(width: 72).showsSidebar)
        #expect(!NavigationLayout.tabBar.showsSidebar)
        #expect(NavigationLayout.iconRail(width: 72).showsLabels == false)
        #expect(NavigationLayout.sidebar(width: 240).showsLabels)
        #expect(NavigationLayout.tabBar.sidebarWidth == 0)
        #expect(NavigationLayout.iconRail(width: 72).sidebarWidth == 72)
    }
}
