import SwiftUI
import GoodDiveDomain

/// Variant A shell chrome around the currently selected section/route.
struct AppShellView: View {
    let model: AppShellViewModel
    let platform: AppPlatform

    var body: some View {
        GeometryReader { proxy in
            let layout = NavigationLayout.resolve(
                platform: platform,
                availableWidth: proxy.size.width
            )
            if layout.showsSidebar {
                HStack(spacing: 0) {
                    SidebarView(model: model, layout: layout)
                    Divider()
                    contentColumn(layout: layout)
                }
            } else {
                VStack(spacing: 0) {
                    contentColumn(layout: layout)
                    Divider()
                    BottomTabBar(model: model)
                }
            }
        }
    }

    private func contentColumn(layout: NavigationLayout) -> some View {
        NavigationStack(
            path: Binding(
                get: { model.path },
                set: { model.path = $0 }
            )
        ) {
            sectionContent
                .navigationTitle(model.highlightedSection.title)
                .toolbar { shellToolbar }
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case let .diveDetail(id):
                        DiveDetailScreen(diveID: id)
                    case .managePeople:
                        PersonManagementScreen()
                    case .manageOperators:
                        OperatorManagementScreen()
                    case .manageTrips:
                        TripManagementScreen()
                    }
                }
        }
    }

    @ToolbarContentBuilder
    private var syncStatusToolbarItem: some ToolbarContent {
        if #available(iOS 26.0, macOS 26.0, *) {
            // Liquid Glass toolbars otherwise wrap the chip in a shared capsule.
            ToolbarItem(placement: .status) {
                SyncStatusChip(status: model.syncStatus)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .status) {
                SyncStatusChip(status: model.syncStatus)
            }
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch model.selectedSection {
        case .diveLog:
            DiveLogScreen()
        case .equipmentAndWeights:
            EquipmentAndWeightsScreen()
        case .gasPlan:
            GasPlanScreen()
        case .importDives:
            ImportScreen()
        case .settings:
            SettingsScreen()
        }
    }

    @ToolbarContentBuilder
    private var shellToolbar: some ToolbarContent {
        syncStatusToolbarItem
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.select(.importDives)
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .accessibilityLabel("Import")
            Button {
                model.select(.gasPlan)
            } label: {
                Label("New plan", systemImage: "plus")
            }
            .accessibilityLabel("New plan")
            Button {
                model.select(.settings)
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .accessibilityLabel("Settings")
        }
    }
}

private struct SidebarView: View {
    let model: AppShellViewModel
    let layout: NavigationLayout

    var body: some View {
        VStack(alignment: layout.showsLabels ? .leading : .center, spacing: 2) {
            if layout.showsLabels {
                Text("Good Dive")
                    .font(.headline)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)
                    .padding(.bottom, 8)
            }

            ForEach(AppSection.visibleSections) { section in
                let isSelected = model.highlightedSection == section
                Button {
                    model.select(section)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: section.systemImage)
                            .frame(width: 20)
                        if layout.showsLabels {
                            Text(section.title)
                                .lineLimit(1)
                        }
                        if layout.showsLabels {
                            Spacer(minLength: 0)
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .padding(.horizontal, layout.showsLabels ? 8 : 4)
                    .padding(.vertical, 8)
                    .frame(
                        maxWidth: .infinity,
                        alignment: layout.showsLabels ? .leading : .center
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, layout.showsLabels ? 10 : 6)
        .padding(.top, layout.showsLabels ? 8 : 10)
        .frame(width: layout.sidebarWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.secondary.opacity(0.08))
    }
}

private struct BottomTabBar: View {
    let model: AppShellViewModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppSection.tabBarSections) { section in
                let isSelected = model.highlightedSection == section
                Button {
                    model.select(section)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: section.systemImage)
                            .font(.system(size: 16))
                        Text(section.tabTitle)
                            .font(.caption2)
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
            }
        }
        .frame(minHeight: 52)
        .background(Color.secondary.opacity(0.08))
    }
}
