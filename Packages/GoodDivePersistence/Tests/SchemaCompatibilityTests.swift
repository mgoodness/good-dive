#if canImport(SwiftData)
    import SwiftData
    import Testing
    @testable import GoodDivePersistence

    @Suite("SwiftData schema CloudKit compatibility")
    struct SchemaCompatibilityTests {
        private let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)

        @Test("the current schema exposes every persistence entity and declares no migration plan")
        func versionedSchemaExposesEveryEntity() {
            #expect(GoodDiveSchemaV2.versionIdentifier == Schema.Version(2, 0, 0))
            #expect(schema.entities.count == GoodDiveSchemaV2.models.count)
            #expect(schema.entities.count >= 16)
            #expect(schema.entities.contains { $0.name == "PersonEntity" })
            #expect(!schema.entities.contains { $0.name == "TeammateEntity" })
            // The rename is delivered by the archive rebaseline, not a stage: an
            // unfrozen v1 schema cannot produce hashes a shipped store matches
            // (#112). Only the migration-only superset still addresses the old
            // entity, and it is deleted once every device has passed through one
            // launch.
            let migrationOnlySchema = GoodDiveMigrationSchema.schema()
            #expect(migrationOnlySchema.entities.contains { $0.name == "TeammateEntity" })
            #expect(migrationOnlySchema.entities.contains { $0.name == "PersonEntity" })
            #expect(migrationOnlySchema.entities.count == GoodDiveSchemaV2.models.count + 1)
        }

        @Test("every stored attribute is optional or defaulted and none are unique")
        func everyAttributeIsOptionalOrDefaultedAndNotUnique() {
            for entity in schema.entities {
                #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name) must not use uniqueness constraints")
                #expect(entity.superentityName == nil, "\(entity.name) must not use inheritance")
                #expect(
                    entity.attributesByName["schemaVersion"] != nil,
                    "\(entity.name) must carry a schemaVersion attribute on root records"
                )
                for attribute in entity.attributes {
                    #expect(
                        attribute.isOptional || attribute.defaultValue != nil,
                        "\(entity.name).\(attribute.name) must be optional or have a default"
                    )
                    #expect(
                        attribute.isUnique == false,
                        "\(entity.name).\(attribute.name) must not be unique"
                    )
                    #expect(
                        !attribute.options.contains(.unique),
                        "\(entity.name).\(attribute.name) must not opt into .unique"
                    )
                    // `.codable` is a macOS 27 / iOS 27 SDK symbol, so inspect the
                    // reflected option description instead of referencing it
                    // directly: the test then compiles against older runner SDKs
                    // while still catching a Codable attribute where it exists.
                    let optionsDescription = String(describing: attribute.options).lowercased()
                    #expect(
                        !optionsDescription.contains("codable"),
                        "\(entity.name).\(attribute.name) must store raw primitives, not Codable enums"
                    )
                }
            }
        }

        @Test("every relationship is optional with an explicit inverse and no deny rule")
        func everyRelationshipIsOptionalWithExplicitInverse() {
            var relationshipCount = 0
            for entity in schema.entities {
                for relationship in entity.relationships {
                    relationshipCount += 1
                    #expect(
                        relationship.isOptional,
                        "\(entity.name).\(relationship.name) relationship must be optional"
                    )
                    #expect(
                        relationship.inverseName != nil,
                        "\(entity.name).\(relationship.name) must declare an explicit inverse"
                    )
                    #expect(
                        relationship.inverseKeyPath != nil,
                        "\(entity.name).\(relationship.name) must resolve its inverse key path"
                    )
                    #expect(
                        relationship.deleteRule != .deny,
                        "\(entity.name).\(relationship.name) must not use the deny delete rule"
                    )
                    #expect(
                        relationship.isUnique == false,
                        "\(entity.name).\(relationship.name) must not be unique"
                    )
                }
            }
            #expect(relationshipCount >= 2)
        }
    }
#endif
