import Foundation

@_spi(CmdrHostTransport)
public enum CmdrExtensionValidationError: Error, Equatable, Sendable {
    case unsupportedAPIVersion(requested: CmdrExtensionAPIVersion, supported: CmdrExtensionAPIVersion)
    case emptyIdentifier
    case emptyDisplayName
    case payloadTooLarge(kind: String, actualBytes: Int, maximumBytes: Int)
}
