import FoundationModelsExtras
import Operations

extension CodedError {
    /// The text of the error for a model: the code, then the message.
    ///
    /// Each operation of the tool answers a coded error with this one text:
    /// a wrong `limit` or `cursor` (`PageError`), a query that does not
    /// parse (`SearchQueryError`), and each other coded error. Thus no two
    /// operations can differ on its form.
    internal var correctiveText: String {
        "\(code): \(message)"
    }
}

/// The lists of the pages of a skill: the name and the parts of each
/// `PageList`. A cursor holds the key of its list, thus a cursor of one list
/// gives `INVALID_CURSOR` in another. The tool and the endpoint of one list
/// read the same name here, thus their cursors agree.
internal enum SkillPageList {
    /// The name of the list of the search of the skills.
    internal static let searchName = "searchSkills"

    /// The list of one search of the skills: its filter is a part of it, thus
    /// a cursor of one filter is not a cursor of another.
    ///
    /// - Parameter filter: The text of the filter, or `nil`.
    /// - Returns: The list.
    internal static func search(filter: String?) -> PageList {
        PageList(searchName, filter: filter)
    }


    /// The list of the files of one skill.
    ///
    /// - Parameter id: The id of the skill.
    /// - Returns: The list.
    internal static func resources(of id: String) -> PageList {
        PageList(resourcesName, parts: [id])
    }

    /// The name of the list of the skills: the root field `skills`. The
    /// shared `SearchQuery.listPage` of the registry adds the filter as a part
    /// of the list.
    internal static let skillsName = "skills"

    /// The name of the list of the files of a skill: the root field
    /// `listResources`.
    private static let resourcesName = "listResources"
}
/// The page parameters of an operation of the tool: their names, and their
/// names in the endpoint. Each list operation and the endpoint read these
/// names, thus the tool and the endpoint cannot differ on them.
internal enum PageParameter {
    /// The tool name of the page size.
    internal static let limit = "limit"

    /// The tool name of the cursor.
    internal static let cursor = "cursor"

    /// The name in the tool, then the name in the endpoint, of each page
    /// parameter.
    internal static let renames = [limit: GraphQLPage.firstArgument, cursor: GraphQLPage.afterArgument]

    /// The `limit` parameter, with the name of the endpoint as its alias.
    ///
    /// An operation whose noun has no alias table of the tool, such as `list
    /// resource` or `list diagnostics`, gets no alias from a table, thus it
    /// declares the alias here.
    internal static let limitMeta = ParamMeta(
        name: limit, type: .integer, required: false, description: SharedParameterText.limit,
        aliases: [GraphQLPage.firstArgument])

    /// The `cursor` parameter, with the name of the endpoint as its alias.
    internal static let cursorMeta = ParamMeta(
        name: cursor, type: .string, required: false, description: SharedParameterText.cursor,
        aliases: [GraphQLPage.afterArgument])
}
