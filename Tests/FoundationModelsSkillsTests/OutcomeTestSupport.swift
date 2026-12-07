@testable import FoundationModelsSkills

extension CorrectiveOutcome {
    /// The value of a success, or `nil` for a corrective.
    ///
    /// A test reads it with `#require`, thus a corrective fails the test and
    /// the assertions after it do not run with no value.
    var successValue: Success? {
        guard case .success(let value) = self else { return nil }
        return value
    }
}
