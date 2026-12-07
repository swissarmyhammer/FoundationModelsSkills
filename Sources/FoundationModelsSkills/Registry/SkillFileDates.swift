import Foundation

/// The dates of one `SKILL.md`, for a search by date.
///
/// Extras gives the text of a file and no date, thus this type reads the
/// attributes of the file itself. It reads no content.
struct SkillFileDates: Sendable, Equatable {
    /// When the file was made, or `nil` when the file system does not know.
    let created: Date?

    /// When the file last changed, or `nil` when the file system does not know.
    let updated: Date?

    /// Reads the dates of a file. A file with no readable attributes has no
    /// dates.
    ///
    /// - Parameter file: The file.
    init(of file: URL) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        created = attributes?[.creationDate] as? Date
        updated = attributes?[.modificationDate] as? Date
    }
}
