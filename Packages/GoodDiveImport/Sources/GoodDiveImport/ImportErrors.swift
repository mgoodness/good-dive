import Foundation

/// Why an import was refused on the strict identity/protocol axis (ADR-0012).
public enum ImportRefusal: Equatable, Sendable {
    /// The device or PNF final record identified a model other than the
    /// supported Peregrine TX (13), or omitted the model identity.
    case unsupportedModel(UInt8?)
    /// The device advertised a protocol or log format this build cannot parse.
    case unsupportedProtocol(String)
    /// An RDBI/WDBI or manifest response was malformed.
    case malformedResponse(String)
    /// A command-response sequence violated the V1 protocol.
    case protocolViolation(String)

    public var errorCode: String {
        switch self {
        case .unsupportedModel: return "refused_unsupported_model"
        case .unsupportedProtocol: return "refused_unsupported_protocol"
        case .malformedResponse: return "refused_malformed_response"
        case .protocolViolation: return "refused_protocol_violation"
        }
    }

    public var message: String {
        switch self {
        case .unsupportedModel(let model):
            if let model {
                return "Unsupported device or protocol: unrecognised model \(model)"
            }
            return "Unsupported device or protocol: missing model identity"
        case .unsupportedProtocol(let detail):
            return "Unsupported device or protocol: \(detail)"
        case .malformedResponse(let detail):
            return "Unsupported device or protocol: malformed response (\(detail))"
        case .protocolViolation(let detail):
            return "Unsupported device or protocol: protocol violation (\(detail))"
        }
    }
}

/// Typed failures of an import session.
public enum ImportFailure: Error, Equatable, Sendable {
    /// Strict identity or protocol refusal; no partial dive is imported.
    case refused(ImportRefusal)
    /// The bounded connect attempt timed out (~20 s).
    case connectionTimeout
    /// A read/handshake timed out after the session connected.
    case sessionTimeout(importedCount: Int)
    /// The connection dropped after some dives had already been committed.
    case disconnected(importedCount: Int)

    /// Bounded connect timeout guidance (~20 s).
    public static let connectTimeoutSeconds = 20
    public static let connectTimeoutGuidance =
        "Computer not found or out of range — wake it and start Bluetooth"

    public var errorCode: String {
        switch self {
        case .refused(let refusal): refusal.errorCode
        case .connectionTimeout: "timeout"
        case .sessionTimeout: "session_timeout"
        case .disconnected: "disconnected"
        }
    }

    public var message: String {
        switch self {
        case .refused(let refusal):
            return refusal.message
        case .connectionTimeout:
            return Self.connectTimeoutGuidance
        case .sessionTimeout(let importedCount):
            let noun = importedCount == 1 ? "dive" : "dives"
            return "Import timed out after \(importedCount) \(noun) — Retry"
        case .disconnected(let importedCount):
            let noun = importedCount == 1 ? "dive" : "dives"
            return "Connection lost after \(importedCount) \(noun) — Retry"
        }
    }
}

enum ImportFailureMapper {
    static func map(_ error: Error, importedCount: Int) -> ImportFailure {
        if let failure = error as? ImportFailure {
            return failure
        }
        if let bleError = error as? BleV1Error {
            return mapBle(bleError, importedCount: importedCount)
        }
        if error is PNFManifestError {
            return .refused(.malformedResponse("Manifest response was malformed"))
        }
        if error is SlipError {
            return .refused(.protocolViolation("SLIP framing error"))
        }
        return .disconnected(importedCount: importedCount)
    }

    private static func mapBle(_ error: BleV1Error, importedCount: Int) -> ImportFailure {
        switch error {
        case .unsupportedModel(let model):
            return .refused(.unsupportedModel(model))
        case .unsupportedLogFormat(let address):
            return .refused(
                .unsupportedProtocol(String(format: "unknown log format 0x%08X", address))
            )
        case .malformedRDBI(let id):
            return .refused(
                .malformedResponse(String(format: "malformed RDBI 0x%04X", id))
            )
        case .malformedWDBI(let id):
            return .refused(
                .malformedResponse(String(format: "malformed WDBI 0x%04X", id))
            )
        case .timeout:
            return .sessionTimeout(importedCount: importedCount)
        case .invalidResponseHeader,
             .responseLengthMismatch,
             .emptyResponsePayload,
             .nak,
             .commandMismatch,
             .dataItemMismatch,
             .invalidUploadInitResponse,
             .invalidUploadExitResponse,
             .invalidBlockResponse,
             .blockNumberMismatch,
             .responseTooLarge,
             .tooManyBlocks,
             .invalidRequestPayload,
             .sizeOutOfRange:
            return .refused(.protocolViolation(error.diagnosticsCode))
        }
    }
}

extension BleV1Error {
    /// Stable short code recorded in local diagnostics (no dive content).
    var diagnosticsCode: String {
        switch self {
        case .invalidRequestPayload: "invalid_request_payload"
        case .invalidResponseHeader: "invalid_response_header"
        case .responseLengthMismatch: "response_length_mismatch"
        case .emptyResponsePayload: "empty_response_payload"
        case .malformedRDBI: "malformed_rdbi"
        case .malformedWDBI: "malformed_wdbi"
        case .nak: "nak"
        case .commandMismatch: "command_mismatch"
        case .dataItemMismatch: "data_item_mismatch"
        case .unsupportedModel: "unsupported_model"
        case .unsupportedLogFormat: "unsupported_log_format"
        case .invalidUploadInitResponse: "invalid_upload_init_response"
        case .invalidUploadExitResponse: "invalid_upload_exit_response"
        case .invalidBlockResponse: "invalid_block_response"
        case .blockNumberMismatch: "block_number_mismatch"
        case .responseTooLarge: "response_too_large"
        case .tooManyBlocks: "too_many_blocks"
        case .sizeOutOfRange: "size_out_of_range"
        case .timeout: "timeout"
        }
    }
}

extension PNFError {
    var diagnosticsCode: String {
        switch self {
        case .emptyStream: "pnf_empty_stream"
        case .invalidLength: "pnf_invalid_length"
        case .missingRequiredRecord: "pnf_missing_required_record"
        case .unsupportedUnits: "pnf_unsupported_units"
        }
    }
}

extension PNFCompressionError {
    var diagnosticsCode: String {
        switch self {
        case .bitCountNotMultipleOfNine: "lre_bit_count"
        case .emptyOutput: "lre_empty_output"
        case .invalidOutputLength: "lre_invalid_output_length"
        }
    }
}
