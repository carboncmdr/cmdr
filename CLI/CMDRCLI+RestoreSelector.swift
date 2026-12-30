extension CMDRCLI {
    /// The surface identity constraints parsed from `cmdr restore` or `cmdr fork` arguments.
    struct RestoreSelector {
        let surface: String?
        let usesCurrentSurface: Bool
        let kind: String?
        let checkpointID: String?
    }
}
