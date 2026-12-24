import SwiftUI
import GoodDiveDomain

/// Settings card for reusable metadata management (SPEC §2.4): edit sites
/// (including location/coordinates), teammates (including notes) and labels,
/// or delete them with propagation to dives.
struct MetadataManagementSection: View {
    @State private var model: MetadataManagementViewModel
    @State private var siteTarget: SiteEditorTarget?
    @State private var teammateTarget: TeammateEditorTarget?
    @State private var labelTarget: LabelEditorTarget?

    init(store: any GoodDiveStore) {
        _model = State(initialValue: MetadataManagementViewModel(store: store))
    }

    var body: some View {
        SettingsCard(title: "Sites, teammates & labels") {
            if !model.isLoaded {
                ProgressView()
            } else {
                if let errorMessage = model.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                siteList
                Divider()
                teammateList
                Divider()
                labelList
            }
        }
        .task { await model.load() }
        .sheet(item: $siteTarget) { target in
            SiteEditorSheet(target: target) { name, location, coordinates in
                Task {
                    if target.site == nil {
                        _ = await model.createSite(
                            name: name,
                            location: location,
                            coordinates: coordinates
                        )
                    } else if var site = target.site {
                        site.name = name
                        site.location = location
                        site.coordinates = coordinates
                        _ = await model.updateSite(site)
                    }
                }
            }
        }
        .sheet(item: $teammateTarget) { target in
            TeammateEditorSheet(target: target) { name, notes in
                Task {
                    if target.teammate == nil {
                        _ = await model.createTeammate(name: name, notes: notes)
                    } else if var teammate = target.teammate {
                        teammate.name = name
                        teammate.notes = notes
                        _ = await model.updateTeammate(teammate)
                    }
                }
            }
        }
        .sheet(item: $labelTarget) { target in
            LabelEditorSheet(target: target) { name in
                Task {
                    if let label = target.label {
                        _ = await model.renameLabel(id: label.id, to: name)
                    } else {
                        _ = await model.createLabel(name: name)
                    }
                }
            }
        }
    }

    private var siteList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Dive sites")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add site") {
                    siteTarget = SiteEditorTarget(site: nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            ForEach(model.sites) { site in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(site.name)
                        if let location = site.location, !location.isEmpty {
                            Text(location)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if site.coordinates != nil {
                            Text("Coordinates set")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Edit") {
                        siteTarget = SiteEditorTarget(site: site)
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) {
                        Task { await model.deleteSite(id: site.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(site.name)")
                }
            }
        }
    }

    private var teammateList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Teammates")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add teammate") {
                    teammateTarget = TeammateEditorTarget(teammate: nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            ForEach(model.teammates) { teammate in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(teammate.name)
                        if let notes = teammate.notes, !notes.isEmpty {
                            Text(notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Edit") {
                        teammateTarget = TeammateEditorTarget(teammate: teammate)
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) {
                        Task { await model.deleteTeammate(id: teammate.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(teammate.name)")
                }
            }
        }
    }

    private var labelList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Labels")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add label") {
                    labelTarget = LabelEditorTarget(label: nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            ForEach(model.labels) { label in
                HStack {
                    Text(label.name)
                    Spacer()
                    Button("Edit") {
                        labelTarget = LabelEditorTarget(label: label)
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) {
                        Task { await model.deleteLabel(id: label.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(label.name)")
                }
            }
        }
    }
}

private struct SiteEditorTarget: Identifiable {
    let id = UUID()
    let site: DiveSite?
}

private struct TeammateEditorTarget: Identifiable {
    let id = UUID()
    let teammate: Teammate?
}

private struct LabelEditorTarget: Identifiable {
    let id = UUID()
    let label: GoodDiveDomain.Label?
}

private struct SiteEditorSheet: View {
    let target: SiteEditorTarget
    let onSave: (String, String?, GeoCoordinates?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var location: String
    @State private var latitude: String
    @State private var longitude: String

    init(
        target: SiteEditorTarget,
        onSave: @escaping (String, String?, GeoCoordinates?) -> Void
    ) {
        self.target = target
        self.onSave = onSave
        _name = State(initialValue: target.site?.name ?? "")
        _location = State(initialValue: target.site?.location ?? "")
        _latitude = State(initialValue: target.site?.coordinates.map { "\($0.latitude)" } ?? "")
        _longitude = State(initialValue: target.site?.coordinates.map { "\($0.longitude)" } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Location (optional)", text: $location)
                TextField("Latitude (optional)", text: $latitude)
                TextField("Longitude (optional)", text: $longitude)
            }
            .navigationTitle(target.site == nil ? "New dive site" : "Edit dive site")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let coordinates: GeoCoordinates?
                        if let lat = Decimal(string: latitude.trimmingCharacters(in: .whitespaces)),
                           let lon = Decimal(string: longitude.trimmingCharacters(in: .whitespaces))
                        {
                            coordinates = GeoCoordinates(latitude: lat, longitude: lon)
                        } else {
                            coordinates = nil
                        }
                        onSave(
                            name,
                            location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : location,
                            coordinates
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 340, minHeight: 240)
    }
}

private struct TeammateEditorSheet: View {
    let target: TeammateEditorTarget
    let onSave: (String, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var notes: String

    init(target: TeammateEditorTarget, onSave: @escaping (String, String?) -> Void) {
        self.target = target
        self.onSave = onSave
        _name = State(initialValue: target.teammate?.name ?? "")
        _notes = State(initialValue: target.teammate?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Notes (optional)", text: $notes, axis: .vertical)
                    .lineLimit(2...5)
            }
            .navigationTitle(target.teammate == nil ? "New teammate" : "Edit teammate")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(
                            name,
                            notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 340, minHeight: 220)
    }
}

private struct LabelEditorSheet: View {
    let target: LabelEditorTarget
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(target: LabelEditorTarget, onSave: @escaping (String) -> Void) {
        self.target = target
        self.onSave = onSave
        _name = State(initialValue: target.label?.name ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
            }
            .navigationTitle(target.label == nil ? "New label" : "Rename label")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 320, minHeight: 160)
    }
}
