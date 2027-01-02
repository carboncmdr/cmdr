import AppKit
import SwiftUI
import Testing
@testable import cmdr_DEV

/// Regression coverage for the AppKit sidebar accessibility ownership boundary.
@Suite(.serialized)
@MainActor
struct SidebarAccessibilityTreeTests {
    @Test
    func treeWalkReadsLegacyAttributeText() {
        let child = LegacyAccessibilityFixture(text: "Legacy file.swift")
        let root = LegacyAccessibilityFixture(children: [child])
        var walk = SidebarAccessibilityTreeWalk()
        walk.visit(root)
        #expect(walk.cycle == nil)
        #expect(walk.visited.contains(ObjectIdentifier(child)))
        #expect(walk.textValues.contains("Legacy file.swift"))
    }

    @Test
    func treeWalkReadsModernChildrenWithoutRequiringAnAppKitElementSubclass() {
        let child = ModernAccessibilityFixture(text: "Modern file.swift")
        let root = ModernAccessibilityFixture(children: [child])
        var walk = SidebarAccessibilityTreeWalk()
        walk.visit(root)
        #expect(walk.cycle == nil)
        #expect(walk.visited.contains(ObjectIdentifier(child)))
        #expect(walk.textValues.contains("Modern file.swift"))
    }


    @Test(arguments: [1, 2, 12])
    func plainTextRemainsReadableWithoutCellChildren(lines: Int) throws {
        let field = SidebarRowTextView(lines: lines)
        field.configurePlainText("Workspace context", font: .systemFont(ofSize: 12), color: .labelColor)
        let elements = NSAccessibility.unignoredChildren(from: [field])
        let text = try #require(elements.first as? NSObject)
        #expect(text.value(forKey: "accessibilityValue") as? String == "Workspace context")
        #expect(text.value(forKey: "accessibilityRole") as? String == NSAccessibility.Role.staticText.rawValue)
    }

    @Test
    func readingLinkChildrenDoesNotRewriteRenderedText() throws {
        let field = try Self.makeLinkedField()
        let rendered = NSAttributedString(attributedString: field.attributedStringValue)
        let children = field.accessibilityChildren() ?? []
        let link = try #require(children.compactMap { $0 as? SidebarRowTextAccessibilityLink }.first)

        #expect(field.attributedStringValue.isEqual(to: rendered))
        #expect((link.accessibilityParent() as AnyObject?) === field)
        #expect(link.accessibilityURL()?.absoluteString == "https://example.com/context")
        #expect(!link.accessibilityFrameInParentSpace().isEmpty)
    }

    @Test
    func attributedAccessibilityTextUsesOwnedLinksWithoutRewritingDisplay() throws {
        let field = try Self.makeLinkedField()
        let rendered = NSAttributedString(attributedString: field.attributedStringValue)
        let range = NSRange(location: 0, length: rendered.length)
        let attributed = try #require(field.accessibilityAttributedString(for: range))
        let link = try #require(attributed.attribute(.accessibilityLink, at: 0, effectiveRange: nil)
            as? SidebarRowTextAccessibilityLink)
        let children = field.accessibilityChildren() ?? []

        #expect(children.contains { ($0 as AnyObject) === link })
        #expect(attributed.string == rendered.string)
        #expect(field.attributedStringValue.isEqual(to: rendered))
        #expect(field.accessibilityNumberOfCharacters() == rendered.length)
        #expect(field.accessibilityVisibleCharacterRange() == range)
        #expect(field.accessibilityAttributedString(for: NSRange(location: NSNotFound, length: 1)) == nil)
    }

    private static func makeLinkedField() throws -> SidebarRowTextView {
        let source = NSAttributedString(
            string: "Documentation",
            attributes: [.link: try #require(URL(string: "https://example.com/context"))]
        )
        let field = SidebarRowTextView(lines: 1)
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 40)
        field.configureAttributedText(
            try AttributedString(source, including: AttributeScopes.AppKitAttributes.self),
            font: .systemFont(ofSize: 12), color: .labelColor, linkColor: .linkColor
        )
        return field
    }

    private static func contains(url: URL, in attributedString: NSAttributedString) -> Bool {
        guard attributedString.length > 0 else { return false }
        var location = 0
        while location < attributedString.length {
            var range = NSRange(location: 0, length: 0)
            let value = attributedString.attribute(
                .sidebarRowLink,
                at: location,
                effectiveRange: &range
            )
            if let valueURL = value as? URL, valueURL == url { return true }
            location = max(location + 1, range.location + max(range.length, 1))
        }
        return false
    }

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    private static func makeTableActions() -> SidebarWorkspaceTableActions {
        SidebarWorkspaceTableActions(
            attachScrollView: { _ in },
            closeWorkspace: { _ in },
            createWorkspaceAtEnd: {},
            createEmptyWorkspaceGroup: {},
            beginWorkspaceDrag: { _ in },
            movingWorkspaceCount: { _ in 1 },
            endWorkspaceDrag: {},
            isValidWorkspaceDrag: { true },
            updateWorkspaceDrag: { _, _, _ in nil },
            performWorkspaceDrop: { _, _, _ in false },
            commitWorkspaceDropPlan: { _ in false },
            clearWorkspaceDropIndicator: {},
            currentDropIndicator: { nil },
            currentDropIndicatorScope: { .raw },
            canPerformBonsplitAction: { _, _ in false },
            moveBonsplitToExistingWorkspace: { _, _ in false },
            moveBonsplitToNewWorkspace: { _, _ in nil },
            didMoveBonsplitToWorkspace: { _ in },
            updateDragAutoscroll: {},
            setBonsplitDropTargetCollectionActive: { _ in },
            setBonsplitDropIndicator: { _ in }
        )
    }

    private static func flushStagedTableMutations() async {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                continuation.resume()
            }
        }
    }

    private static let projectFixture = """
    {
        archiveVersion = 1;
        objectVersion = 56;
        objects = {
            P0 = {isa = PBXProject; mainGroup = G0; targets = (); };
            G0 = {isa = PBXGroup; children = (F0); sourceTree = "<group>"; };
            F0 = {isa = PBXFileReference; path = Context.swift; sourceTree = "<group>"; };
        };
        rootObject = P0;
    }
    """
}

private final class LegacyAccessibilityFixture: NSObject {
    let text: String?
    let children: [Any]

    init(text: String? = nil, children: [Any] = []) {
        self.text = text
        self.children = children
        super.init()
    }

    override func accessibilityIsIgnored() -> Bool { false }

    override func accessibilityAttributeNames() -> [NSAccessibility.Attribute] {
        [.children, .value]
    }

    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .children: return children
        case .value: return text
        default: return nil
        }
    }
}

private final class ModernAccessibilityFixture: NSObject {
    let text: String?
    let children: [Any]

    init(text: String? = nil, children: [Any] = []) {
        self.text = text
        self.children = children
        super.init()
    }

    override func accessibilityIsIgnored() -> Bool { false }
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? { nil }
    @objc func accessibilityChildren() -> [Any]? { children }
    @objc func accessibilityValue() -> Any? { text }
}
