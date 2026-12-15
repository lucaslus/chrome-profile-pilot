struct PermissionChecklist {
    private(set) var fileAccessDenied = false
    private(set) var trusted = false
    private(set) var isVisible = false

    var grantedCount: Int { (fileAccessDenied ? 0 : 1) + (trusted ? 1 : 0) }
    var isComplete: Bool { !fileAccessDenied && trusted }

    mutating func update(fileAccessDenied: Bool, trusted: Bool, openingPanel: Bool = false) {
        let accessibilityRevoked = self.trusted && !trusted
        self.fileAccessDenied = fileAccessDenied
        self.trusted = trusted
        if fileAccessDenied || (!trusted && (openingPanel || accessibilityRevoked)) {
            isVisible = true
        }
    }

    mutating func continueToProfiles() {
        if !fileAccessDenied { isVisible = false }
    }
}
