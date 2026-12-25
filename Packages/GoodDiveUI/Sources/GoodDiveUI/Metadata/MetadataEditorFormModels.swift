import Foundation
import GoodDiveDomain
import Observation

/// Validation failures shared by the metadata add/edit dialogs (SPEC §2.4).
public enum MetadataEditorValidationIssue: String, Hashable, Sendable {
    case missingName
    case incompleteCoordinates
    case invalidLatitude
    case invalidLongitude
    case latitudeOutOfRange
    case longitudeOutOfRange

    public var message: String {
        switch self {
        case .missingName:
            return "Name is required."
        case .incompleteCoordinates:
            return "Enter both latitude and longitude, or leave both blank."
        case .invalidLatitude:
            return "Latitude must be a number."
        case .invalidLongitude:
            return "Longitude must be a number."
        case .latitudeOutOfRange:
            return "Latitude must be between -90 and 90."
        case .longitudeOutOfRange:
            return "Longitude must be between -180 and 180."
        }
    }
}

/// Shared required-name state composed by the Dive site, Teammate and Label
/// editor forms (SPEC §2.4).
struct NamedEntityFormFields: Equatable {
    var name: String = ""

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var validationIssues: [MetadataEditorValidationIssue] {
        trimmedName.isEmpty ? [.missingName] : []
    }

    var isValid: Bool {
        validationIssues.isEmpty
    }

    var nameValidationMessage: String? {
        trimmedName.isEmpty ? MetadataEditorValidationIssue.missingName.message : nil
    }
}

/// Validated values produced by the Dive site editor.
public struct SiteEditorValues: Equatable, Sendable {
    public let name: String
    public let location: String?
    public let coordinates: GeoCoordinates?
}

/// Validated values produced by the Teammate editor.
public struct TeammateEditorValues: Equatable, Sendable {
    public let name: String
    public let notes: String?
}

/// Validated values produced by the Label editor.
public struct LabelEditorValues: Equatable, Sendable {
    public let name: String
}

/// `@MainActor` form state for creating or editing a **Dive site**
/// (GLOSSARY: Dive site; SPEC §2.4). Coordinates are both-or-neither and
/// validated numerically before saving.
@MainActor
@Observable
public final class SiteEditorFormModel {
    private var named = NamedEntityFormFields()
    public var location: String
    public var latitudeText: String
    public var longitudeText: String

    public var name: String {
        get { named.name }
        set { named.name = newValue }
    }

    public init(site: DiveSite? = nil) {
        location = site?.location ?? ""
        latitudeText = site?.coordinates.map { "\($0.latitude)" } ?? ""
        longitudeText = site?.coordinates.map { "\($0.longitude)" } ?? ""
        named.name = site?.name ?? ""
    }

    public var trimmedName: String {
        named.trimmedName
    }

    public var validationIssues: [MetadataEditorValidationIssue] {
        var issues = named.validationIssues

        let latitude = latitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let longitude = longitudeText.trimmingCharacters(in: .whitespacesAndNewlines)

        if latitude.isEmpty != longitude.isEmpty {
            issues.append(.incompleteCoordinates)
        }
        if !latitude.isEmpty {
            if let value = Self.parseCoordinate(latitude) {
                if value < -90 || value > 90 {
                    issues.append(.latitudeOutOfRange)
                }
            } else {
                issues.append(.invalidLatitude)
            }
        }
        if !longitude.isEmpty {
            if let value = Self.parseCoordinate(longitude) {
                if value < -180 || value > 180 {
                    issues.append(.longitudeOutOfRange)
                }
            } else {
                issues.append(.invalidLongitude)
            }
        }
        return issues
    }

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    public var nameValidationMessage: String? {
        named.nameValidationMessage
    }

    public var latitudeValidationMessage: String? {
        let trimmed = latitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Self.parseCoordinate(trimmed) else {
            return MetadataEditorValidationIssue.invalidLatitude.message
        }
        if value < -90 || value > 90 {
            return MetadataEditorValidationIssue.latitudeOutOfRange.message
        }
        return nil
    }

    public var longitudeValidationMessage: String? {
        let trimmed = longitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Self.parseCoordinate(trimmed) else {
            return MetadataEditorValidationIssue.invalidLongitude.message
        }
        if value < -180 || value > 180 {
            return MetadataEditorValidationIssue.longitudeOutOfRange.message
        }
        return nil
    }

    public var coordinatesValidationMessage: String? {
        let latitude = latitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let longitude = longitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        if latitude.isEmpty != longitude.isEmpty {
            return MetadataEditorValidationIssue.incompleteCoordinates.message
        }
        return nil
    }

    /// Trimmed, validated values; nil while any validation issue remains.
    public func makeValues() -> SiteEditorValues? {
        guard isValid else { return nil }
        let trimmedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let latitude = latitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let longitude = longitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let coordinates: GeoCoordinates?
        if latitude.isEmpty && longitude.isEmpty {
            coordinates = nil
        } else if let lat = Self.parseCoordinate(latitude),
            let lon = Self.parseCoordinate(longitude)
        {
            coordinates = GeoCoordinates(latitude: lat, longitude: lon)
        } else {
            coordinates = nil
        }
        return SiteEditorValues(
            name: trimmedName,
            location: trimmedLocation.isEmpty ? nil : trimmedLocation,
            coordinates: coordinates
        )
    }

    /// Strict decimal-degrees parser: rejects partial parses such as
    /// `"36.6abc"` that `Decimal(string:)` would otherwise accept.
    static func parseCoordinate(_ text: String) -> Decimal? {
        StrictDecimal.parse(text)
    }
}

/// `@MainActor` form state for creating or editing a **Teammate**
/// (GLOSSARY: Teammate; SPEC §2.4).
@MainActor
@Observable
public final class TeammateEditorFormModel {
    private var named = NamedEntityFormFields()
    public var notes: String

    public var name: String {
        get { named.name }
        set { named.name = newValue }
    }

    public init(teammate: Teammate? = nil) {
        notes = teammate?.notes ?? ""
        named.name = teammate?.name ?? ""
    }

    public var trimmedName: String {
        named.trimmedName
    }

    public var validationIssues: [MetadataEditorValidationIssue] {
        named.validationIssues
    }

    public var isValid: Bool {
        named.isValid
    }

    public var nameValidationMessage: String? {
        named.nameValidationMessage
    }

    /// Trimmed, validated values; nil while the required name is blank.
    public func makeValues() -> TeammateEditorValues? {
        guard isValid else { return nil }
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return TeammateEditorValues(
            name: trimmedName,
            notes: trimmedNotes.isEmpty ? nil : trimmedNotes
        )
    }
}

/// `@MainActor` form state for creating or renaming a **Label**
/// (GLOSSARY: Label; SPEC §2.4).
@MainActor
@Observable
public final class LabelEditorFormModel {
    private var named = NamedEntityFormFields()

    public var name: String {
        get { named.name }
        set { named.name = newValue }
    }

    public init(label: Label? = nil) {
        named.name = label?.name ?? ""
    }

    public var trimmedName: String {
        named.trimmedName
    }

    public var validationIssues: [MetadataEditorValidationIssue] {
        named.validationIssues
    }

    public var isValid: Bool {
        named.isValid
    }

    public var nameValidationMessage: String? {
        named.nameValidationMessage
    }

    /// Trimmed, validated values; nil while the required name is blank.
    public func makeValues() -> LabelEditorValues? {
        guard isValid else { return nil }
        return LabelEditorValues(name: trimmedName)
    }
}
