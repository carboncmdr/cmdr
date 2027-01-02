import CmdrFoundation
import AppKit
import CmdrSettings
import CmdrSidebar
import SwiftUI
import Testing
@testable import cmdr_DEV

/// Behavior tests for the pure-AppKit workspace row cell: hover enforcement
/// (authoritative sweep) and optimistic selection paint semantics.
@Suite(.serialized)
@MainActor
struct SidebarAppKitRowCellTests {
    private static func makeSnapshot(
        title: String = "Workspace",
        customDescription: String? = nil,
        isPinned: Bool = false,
        metadataEntries: [SidebarStatusEntry] = [],
        metadataBlocks: [SidebarMetadataBlock] = [],
        compactStatusGlyph: SidebarCompactStatusGlyph? = nil
    ) -> SidebarWorkspaceSnapshotBuilder.Snapshot {
        SidebarWorkspaceSnapshotBuilder.Snapshot(
            presentationKey: SidebarWorkspaceSnapshotFactory.presentationKey(
                settings: SidebarTabItemSettingsSnapshot(defaults: UserDefaults(suiteName: UUID().uuidString)!),
                showsAgentActivity: false,
                customColorHex: nil
            ),
            title: title,
            customDescription: customDescription,
            isPinned: isPinned,
            isMuted: false,
            customColorHex: nil,
            hasManualCustomColor: false,
            cloudWorkspaceLabel: nil,
            remoteWorkspaceSidebarText: nil,
            remoteConnectionStatusText: "",
            remoteStateHelpText: "",
            showsRemoteReconnectAffordance: false,
            copyableSidebarSSHError: nil,
            latestConversationMessage: nil,
            metadataEntries: metadataEntries,
            metadataBlocks: metadataBlocks,
            latestLog: nil,
            progress: nil,
            activeCodingAgentCount: 0,
            compactGitBranchSummaryText: nil,
            compactDirectoryCandidates: [],
            compactBranchDirectoryCandidates: [],
            branchDirectoryLines: [],
            branchLinesContainBranch: false,
            pullRequestRows: [],
            listeningPorts: [],
            finderDirectoryPath: nil,
            taskStatus: nil,
            todoStatusMenuModel: nil,
            hasManualTaskStatus: false,
            checklistItems: [],
            checklistCompletedCount: 0,
            checklistTotalCount: 0,
            checklistFirstUncheckedText: nil,
            compactStatusGlyph: compactStatusGlyph
        )
    }

    static func makeModel(
        workspaceId: UUID = UUID(),
        isActive: Bool = false,
        isPinned: Bool = false,
        canClose: Bool = true,
        settings: SidebarTabItemSettingsSnapshot? = nil,
        customDescription: String? = nil,
        metadataEntries: [SidebarStatusEntry] = [],
        metadataBlocks: [SidebarMetadataBlock] = [],
        compactStatusGlyph: SidebarCompactStatusGlyph? = nil,
        shortcutHintText: String? = nil,
        isMarkdownExpanded: Bool = false,
        colorSchemeIsDark: Bool = true
    ) -> SidebarWorkspaceRowModel {
        let resolvedSettings = settings
            ?? SidebarTabItemSettingsSnapshot(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        return SidebarWorkspaceRowModel(
            workspaceId: workspaceId,
            index: 0,
            snapshot: makeSnapshot(
                customDescription: customDescription,
                isPinned: isPinned,
                metadataEntries: metadataEntries,
                metadataBlocks: metadataBlocks,
                compactStatusGlyph: compactStatusGlyph
            ),
            settings: resolvedSettings,
            isActive: isActive,
            isMultiSelected: false,
            hasUserCustomTitle: false,
            canCloseWorkspace: canClose,
            accessibilityWorkspaceCount: 1,
            unreadCount: 0,
            latestNotificationText: nil,
            showsAgentActivity: resolvedSettings.details.showAgentActivity,
            rowSpacing: 8,
            isBeingDragged: false,
            topDropIndicatorVisible: false,
            bottomDropIndicatorVisible: false,
            isGrouped: false,
            isFirstRow: true,
            shortcutHintText: shortcutHintText,
            showsShortcutHints: shortcutHintText != nil,
            colorSchemeIsDark: colorSchemeIsDark,
            globalFontMagnificationPercent: 100,
            isChecklistExpanded: false,
            checklistAddFieldActivationToken: 0,
            isChecklistPopoverPresented: false,
            editingChecklistItemId: nil,
            todoControlsEnabled: false,
            isMetadataExpanded: false,
            isMarkdownExpanded: isMarkdownExpanded
        )
    }

    private static func makeSwiftUIRow(
        settings: SidebarTabItemSettingsSnapshot
    ) -> SidebarWorkspaceRowSnapshot {
        SidebarWorkspaceRowSnapshot(
            workspaceId: UUID(),
            groupId: nil,
            index: 0,
            workspaceCount: 1,
            workspace: makeSnapshot(),
            isActive: false,
            isMultiSelected: false,
            hasUserCustomTitle: false,
            hasCustomTitle: false,
            hasCustomDescription: false,
            customTitle: nil,
            workspaceShortcutDigit: nil,
            workspaceShortcutModifierSymbol: "⌘",
            canCloseWorkspace: true,
            unreadCount: 0,
            latestNotificationText: nil,
            showsAgentActivity: settings.details.showAgentActivity,
            rowSpacing: 8,
            showsModifierShortcutHints: false,
            isPointerHovering: false,
            isBeingDragged: false,
            topDropIndicatorVisible: false,
            bottomDropIndicatorVisible: false,
            settings: settings,
            isChecklistExpanded: false,
            checklistAddFieldActivationToken: 0,
            isChecklistPopoverPresented: false,
            contextMenu: SidebarWorkspaceContextMenuSnapshot(
                targetWorkspaceIds: [],
                remoteTargetWorkspaceIds: [],
                allRemoteTargetsConnecting: false,
                allRemoteTargetsDisconnected: false,
                pinState: nil,
                canCreateEmptyGroup: true,
                eligibleGroupTargetIds: [],
                allEligibleTargetsGroupId: nil,
                hasGroupedEligibleTarget: false,
                todoStatusLanes: [],
                canMarkRead: false,
                canMarkUnread: false,
                hasLatestNotification: false,
                allNotificationsMuted: false,
                hasManualCustomColor: false,
                notifications: []
            )
        )
    }

    private static func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "SidebarAppKitRowCellTests.\(UUID().uuidString)")!
    }




    static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    private static func textView(in cell: SidebarWorkspaceRowTableCellView, linkedTo url: URL) -> SidebarRowTextView? {
        descendants(of: cell)
            .compactMap { $0 as? SidebarRowTextView }
            .first { view in
                attributedString(view.attributedStringValue, containsLink: url)
            }
    }

    private static func attributedString(_ attributedString: NSAttributedString, containsLink url: URL) -> Bool {
        guard attributedString.length > 0 else { return false }
        var location = 0
        while location < attributedString.length {
            var range = NSRange(location: 0, length: 0)
            let value = attributedString.attribute(.sidebarRowLink, at: location, effectiveRange: &range)
            if linkURL(from: value) == url {
                return true
            }
            location = max(location + 1, range.location + max(range.length, 1))
        }
        return false
    }

    private static func linkURL(from value: Any?) -> URL? {
        switch value {
        case let url as URL:
            return url
        case let url as NSURL:
            return url as URL
        case let string as String:
            return URL(string: string)
        default:
            return nil
        }
    }

    private static func accessibilityLinks(
        in textView: SidebarRowTextView
    ) -> [SidebarRowTextAccessibilityLink] {
        (textView.accessibilityChildren() ?? []).compactMap {
            $0 as? SidebarRowTextAccessibilityLink
        }
    }

    @discardableResult
    private static func layoutCell(
        _ cell: SidebarWorkspaceRowTableCellView,
        model: SidebarWorkspaceRowModel,
        width: CGFloat = 440
    ) -> NSWindow {
        let height = cell.layoutContent(model: model, width: width, apply: false)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        window.contentView = host
        cell.frame = host.bounds
        host.addSubview(cell)
        cell.needsLayout = true
        cell.layoutSubtreeIfNeeded()
        return window
    }

    @discardableResult
    private static func click(_ view: NSView, in window: NSWindow, at point: NSPoint) throws -> NSView {
        #expect(view.window === window)
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let windowPoint = view.convert(point, to: nil)
        let windowNumber = window.windowNumber
        let timestamp = ProcessInfo.processInfo.systemUptime
        let down = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: windowPoint,
            modifierFlags: [],
            timestamp: timestamp,
            windowNumber: windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        let up = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: windowPoint,
            modifierFlags: [],
            timestamp: timestamp + 0.01,
            windowNumber: windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0
        ))
        let hitView = try #require(window.contentView?.hitTest(windowPoint))
        window.sendEvent(down)
        window.sendEvent(up)
        return hitView
    }

    private static let linkedMetadataMarkdown =
        "[acme/widgets](https://github.com/acme/widgets/tree/branch) • " +
        "[PR#123](https://github.com/acme/widgets/pull/123) • " +
        "[dev-7](http://127.0.0.1:53000/workspaces/7)"

    private static let linkedMetadataURLs = [
        URL(string: "https://github.com/acme/widgets/tree/branch")!,
        URL(string: "https://github.com/acme/widgets/pull/123")!,
        URL(string: "http://127.0.0.1:53000/workspaces/7")!,
    ]

    private static func links(in textView: NSTextView) -> [(range: NSRange, url: URL)] {
        var links: [(range: NSRange, url: URL)] = []
        let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? 0)
        textView.textStorage?.enumerateAttribute(.link, in: fullRange) { value, range, _ in
            let url: URL?
            if let value = value as? URL {
                url = value
            } else if let value = value as? String {
                url = URL(string: value)
            } else {
                url = nil
            }
            if let url {
                links.append((range, url))
            }
        }
        return links
    }

    @discardableResult
    private static func activateLink(
        _ link: (range: NSRange, url: URL),
        in textView: NSTextView
    ) -> Bool {
        textView.delegate?.textView?(
            textView,
            clickedOnLink: link.url,
            at: link.range.location
        ) ?? false
    }

    private static func hitTestPoint(
        forCharacterAt characterIndex: Int,
        in textView: NSTextView
    ) throws -> NSPoint {
        let layoutManager = try #require(textView.layoutManager)
        let textContainer = try #require(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: characterIndex, length: 1),
            actualCharacterRange: nil
        )
        let glyphBounds = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let localPoint = NSPoint(
            x: textView.textContainerOrigin.x + glyphBounds.midX,
            y: textView.textContainerOrigin.y + glyphBounds.midY
        )
        return textView.convert(localPoint, to: textView.superview)
    }


    @Test(arguments: zip(["codex", "claude_code"], ["Running", "Needs input"]))
    func metadataStatusTextOmitsRawAgentKey(_ key: String, _ status: String) throws {
        let model = Self.makeModel()
        let row = SidebarRowIconTextLine()

        row.configureMetadataEntry(
            SidebarStatusEntry(key: key, value: status, icon: "bolt.fill"),
            model: model,
            color: .labelColor,
            onOpenURL: { _ in }
        )

        let textView = try #require(row.subviews.compactMap { $0 as? SidebarRowTextView }.first)
        #expect(textView.stringValue == status)
        #expect(!textView.stringValue.contains(key))
    }


    @Test
    func rowPaletteSemanticColorsRemainDynamicAcrossAppearances() throws {
        let lightAppearance = try #require(NSAppearance(named: .aqua))
        let darkAppearance = try #require(NSAppearance(named: .darkAqua))
        let semanticColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? .white
                : .black
        }
        let palette = SidebarRowPalette(model: Self.makeModel())
        let colors = [
            (palette.semantic(semanticColor), CGFloat(1)),
            (palette.semantic(semanticColor, opacity: 0.6), CGFloat(0.6)),
        ]

        for (color, expectedAlpha) in colors {
            let light = try Self.resolvedColor(color, in: lightAppearance)
            let dark = try Self.resolvedColor(color, in: darkAppearance)

            // SidebarRowPalette resolves semantic colors against the row's
            // concrete cmdr scheme before AppKit paints the detached cell.
            // Ambient light/dark appearance must therefore not change the
            // already-resolved color.
            #expect(Self.distance(light, dark) < 0.001)
            #expect(abs(light.alphaComponent - expectedAlpha) < 0.001)
            #expect(abs(dark.alphaComponent - expectedAlpha) < 0.001)
        }
    }



    @Test
    func rightAlignedAccessibilityLinkFrameMatchesPointerHitRegion() throws {
        let url = try #require(URL(string: "https://cmdr.com"))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let source = NSAttributedString(
            string: "cmdr",
            attributes: [
                .link: url,
                .paragraphStyle: paragraph,
            ]
        )
        let attributed = try AttributedString(
            source,
            including: AttributeScopes.AppKitAttributes.self
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        let textView = SidebarRowTextView(lines: 1)
        textView.frame = host.bounds
        textView.onOpenLink = { _ in }
        host.addSubview(textView)
        textView.configureAttributedText(
            attributed,
            font: .systemFont(ofSize: 12),
            color: .labelColor,
            linkColor: .linkColor
        )
        host.layoutSubtreeIfNeeded()

        let accessibilityLink = try #require(
            Self.accessibilityLinks(in: textView).first { $0.accessibilityURL() == url }
        )
        let linkFrame = accessibilityLink.accessibilityFrameInParentSpace()
        #expect(textView.bounds.contains(linkFrame))
        #expect(linkFrame.midX > textView.bounds.midX)
        let linkPointInHost = textView.convert(
            NSPoint(x: linkFrame.midX, y: linkFrame.midY),
            to: host
        )
        #expect(textView.hitTest(linkPointInHost) === textView)
    }

    @Test
    func accessibilityLinkFrameResolvesOnDemandBeforeViewLayout() throws {
        let url = try #require(URL(string: "https://cmdr.com"))
        let source = NSAttributedString(
            string: "cmdr",
            attributes: [.link: url]
        )
        let attributed = try AttributedString(
            source,
            including: AttributeScopes.AppKitAttributes.self
        )
        let textView = SidebarRowTextView(lines: 1)
        textView.frame = NSRect(x: 0, y: 0, width: 240, height: 30)
        textView.configureAttributedText(
            attributed,
            font: .systemFont(ofSize: 12),
            color: .labelColor,
            linkColor: .linkColor
        )

        let accessibilityLink = try #require(
            Self.accessibilityLinks(in: textView).first { $0.accessibilityURL() == url }
        )
        let frame = accessibilityLink.accessibilityFrameInParentSpace()

        #expect(!frame.isEmpty)
        #expect(textView.bounds.contains(frame))
    }

    @Test
    func attachedRowDefersAccessibilityLinkProxyUntilAccessibilityQuery() throws {
        let url = try #require(URL(string: "https://cmdr.com"))
        let source = NSAttributedString(
            string: "cmdr",
            attributes: [.link: url]
        )
        let attributed = try AttributedString(
            source,
            including: AttributeScopes.AppKitAttributes.self
        )
        let textView = SidebarRowTextView(lines: 1)
        textView.frame = NSRect(x: 0, y: 0, width: 240, height: 30)
        let host = NSView(frame: textView.frame)
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        host.addSubview(textView)
        window.orderFront(nil)
        defer { window.close() }
        textView.configureAttributedText(
            attributed,
            font: .systemFont(ofSize: 12),
            color: .labelColor,
            linkColor: .linkColor
        )
        let linkLocation = try #require(Self.firstRowLinkLocation(in: textView.attributedStringValue))

        host.layoutSubtreeIfNeeded()
        #expect(textView.window === window)
        #expect(
            Self.linkURL(
                from: textView.attributedStringValue.attribute(
                    .sidebarRowLink,
                    at: linkLocation,
                    effectiveRange: nil
                )
            ) == url
        )
        #expect(
            textView.attributedStringValue.attribute(
                .accessibilityLink,
                at: linkLocation,
                effectiveRange: nil
            ) == nil
        )

        let accessibilityLink = try #require(
            Self.accessibilityLinks(in: textView).first { $0.accessibilityURL() == url }
        )
        let attributedAccessibilityLink = try #require(
            textView.accessibilityAttributedString(
                for: NSRange(location: linkLocation, length: 1)
            )?.attribute(.accessibilityLink, at: 0, effectiveRange: nil)
                as? SidebarRowTextAccessibilityLink
        )

        #expect(accessibilityLink === attributedAccessibilityLink)
    }

    @Test
    func truncatedLinkIsRemovedFromAccessibilityAndCannotActivate() throws {
        let url = try #require(URL(string: "https://cmdr.com"))
        let prefix = "A long visible prefix that pushes the link away "
        let source = NSMutableAttributedString(string: prefix + "cmdr")
        source.addAttribute(
            .link,
            value: url,
            range: NSRange(location: (prefix as NSString).length, length: 4)
        )
        let attributed = try AttributedString(
            source,
            including: AttributeScopes.AppKitAttributes.self
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 30))
        let textView = SidebarRowTextView(lines: 1)
        textView.frame = host.bounds
        var openedURL: URL?
        textView.onOpenLink = { openedURL = $0 }
        host.addSubview(textView)
        textView.configureAttributedText(
            attributed,
            font: .systemFont(ofSize: 12),
            color: .labelColor,
            linkColor: .linkColor
        )
        host.layoutSubtreeIfNeeded()

        let formerlyVisibleLink = try #require(
            Self.accessibilityLinks(in: textView).first { $0.accessibilityURL() == url }
        )
        #expect(!formerlyVisibleLink.accessibilityFrameInParentSpace().isEmpty)

        textView.frame.size.width = 40
        textView.needsLayout = true
        textView.layoutSubtreeIfNeeded()

        #expect(Self.accessibilityLinks(in: textView).isEmpty)
        #expect(formerlyVisibleLink.accessibilityParent() == nil)
        #expect(formerlyVisibleLink.accessibilityFrameInParentSpace().isEmpty)
        #expect(!formerlyVisibleLink.accessibilityPerformPress())
        #expect(openedURL == nil)
    }

    @Test
    func multilineLastLineTruncationHidesLinkFromAccessibilityAndPointer() throws {
        let url = try #require(URL(string: "https://cmdr.com"))
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let filler = String(repeating: "a", count: 500)
        let probeStorage = NSTextStorage(string: filler, attributes: [.font: font])
        let probeLayoutManager = NSLayoutManager()
        let probeContainer = NSTextContainer(size: NSSize(width: 120, height: 1_000))
        probeContainer.lineFragmentPadding = 0
        probeContainer.maximumNumberOfLines = 12
        probeContainer.lineBreakMode = .byTruncatingTail
        probeLayoutManager.addTextContainer(probeContainer)
        probeStorage.addLayoutManager(probeLayoutManager)
        probeLayoutManager.ensureLayout(for: probeContainer)
        let probeGlyphRange = probeLayoutManager.glyphRange(for: probeContainer)
        var truncatedRange = NSRange(location: NSNotFound, length: 0)
        probeLayoutManager.enumerateLineFragments(forGlyphRange: probeGlyphRange) {
            _, _, _, lineGlyphRange, _ in
            let candidate = probeLayoutManager.truncatedGlyphRange(
                inLineFragmentForGlyphAt: lineGlyphRange.location
            )
            if candidate.location != NSNotFound {
                truncatedRange = candidate
            }
        }
        #expect(truncatedRange.location != NSNotFound)
        #expect(truncatedRange.length >= 4)
        let truncatedCharacterRange = probeLayoutManager.characterRange(
            forGlyphRange: truncatedRange,
            actualGlyphRange: nil
        )
        let prefix = String(repeating: "a", count: truncatedCharacterRange.location)
        let source = NSMutableAttributedString(
            string: prefix + "cmdr" + String(repeating: "z", count: 100),
            attributes: [.font: font]
        )
        source.addAttribute(
            .link,
            value: url,
            range: NSRange(location: (prefix as NSString).length, length: 4)
        )
        let attributed = try AttributedString(
            source,
            including: AttributeScopes.AppKitAttributes.self
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 1_000))
        let textView = SidebarRowTextView(lines: 12)
        textView.frame = host.bounds
        var openedURL: URL?
        textView.onOpenLink = { openedURL = $0 }
        host.addSubview(textView)
        textView.configureAttributedText(
            attributed,
            font: font,
            color: .labelColor,
            linkColor: .linkColor
        )
        host.layoutSubtreeIfNeeded()

        #expect(textView.lineBreakMode == .byWordWrapping)
        #expect(textView.cell?.truncatesLastVisibleLine == true)
        #expect(Self.accessibilityLinks(in: textView).isEmpty)

        let textRect = textView.cell?.titleRect(forBounds: textView.bounds) ?? textView.bounds
        let pointerStorage = NSTextStorage(attributedString: textView.attributedStringValue)
        let pointerLayoutManager = NSLayoutManager()
        let pointerContainer = NSTextContainer(size: textRect.size)
        pointerContainer.lineFragmentPadding = 0
        pointerContainer.maximumNumberOfLines = textView.maximumNumberOfLines
        pointerContainer.lineBreakMode = .byTruncatingTail
        pointerLayoutManager.addTextContainer(pointerContainer)
        pointerStorage.addLayoutManager(pointerLayoutManager)
        pointerLayoutManager.ensureLayout(for: pointerContainer)
        let pointerGlyphRange = pointerLayoutManager.glyphRange(for: pointerContainer)
        var pointerTruncatedRange = NSRange(location: NSNotFound, length: 0)
        pointerLayoutManager.enumerateLineFragments(forGlyphRange: pointerGlyphRange) {
            _, _, _, lineGlyphRange, _ in
            let candidate = pointerLayoutManager.truncatedGlyphRange(
                inLineFragmentForGlyphAt: lineGlyphRange.location
            )
            if candidate.location != NSNotFound {
                pointerTruncatedRange = candidate
            }
        }
        #expect(pointerTruncatedRange.location != NSNotFound)
        let ellipsisRect = pointerLayoutManager.boundingRect(
            forGlyphRange: pointerTruncatedRange,
            in: pointerContainer
        )
        #expect(!ellipsisRect.isEmpty)
        let ellipsisPoint = NSPoint(x: ellipsisRect.midX, y: ellipsisRect.midY)
        let ellipsisGlyphIndex = pointerLayoutManager.glyphIndex(
            for: ellipsisPoint,
            in: pointerContainer
        )
        #expect(NSLocationInRange(ellipsisGlyphIndex, pointerTruncatedRange))
        let ellipsisCharacterIndex = pointerLayoutManager.characterIndexForGlyph(
            at: ellipsisGlyphIndex
        )
        #expect(
            Self.linkURL(
                from: textView.attributedStringValue.attribute(
                    .sidebarRowLink,
                    at: ellipsisCharacterIndex,
                    effectiveRange: nil
                )
            ) == url
        )
        let ellipsisPointInHost = textView.convert(
            NSPoint(x: textRect.minX + ellipsisPoint.x, y: textRect.minY + ellipsisPoint.y),
            to: host
        )
        #expect(textView.hitTest(ellipsisPointInHost) == nil)
        #expect(openedURL == nil)
    }


    private static func metadataBlock(_ markdown: String, key: String = "notes") -> SidebarMetadataBlock {
        SidebarMetadataBlock(
            key: key,
            markdown: markdown,
            priority: 0,
            timestamp: Date(timeIntervalSince1970: 0)
        )
    }




    private static func firstRowLinkLocation(in attributed: NSAttributedString) -> Int? {
        var location: Int?
        attributed.enumerateAttribute(
            .sidebarRowLink,
            in: NSRange(location: 0, length: attributed.length)
        ) { value, range, stop in
            guard value != nil else { return }
            location = range.location
            stop.pointee = true
        }
        return location
    }

    private static func descriptionTextView(
        in cell: SidebarWorkspaceRowTableCellView,
        showing text: String
    ) -> SidebarRowTextView? {
        descendants(of: cell)
            .compactMap { $0 as? SidebarRowTextView }
            .first { !$0.isHidden && $0.stringValue == text }
    }

    static func resolvedColor(
        _ color: @autoclosure () -> NSColor,
        in appearance: NSAppearance
    ) throws -> NSColor {
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = color().usingColorSpace(.sRGB)
        }
        return try #require(resolved)
    }

    /// Composites the text field over `background` so glyph pixels can be
    /// compared against a concrete color instead of a transparent bitmap.
    private static func raster(
        of view: NSView,
        background: NSColor,
        appearance: NSAppearance? = nil
    ) throws -> NSBitmapImageRep {
        let size = view.bounds.size
        #expect(size.width > 0 && size.height > 0)
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(ceil(size.width)),
                pixelsHigh: Int(ceil(size.height)),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        let draw = {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = context
            background.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
            view.displayIgnoringOpacity(view.bounds, in: context)
        }
        if let appearance {
            appearance.performAsCurrentDrawingAppearance(draw)
        } else {
            draw()
        }
        return rep
    }

    /// Highest-coverage glyph pixel, selected as the pixel farthest from the
    /// row background. Comparing this one pixel to both candidate colors keeps
    /// antialiased edge blends from masquerading as a system-link-color glyph.
    private static func mostVisibleGlyphColor(
        in raster: NSBitmapImageRep,
        horizontallyWithin bounds: NSRect? = nil,
        excluding background: NSColor
    ) throws -> NSColor {
        let ignored = try #require(background.usingColorSpace(.sRGB))
        let xRange: Range<Int>
        if let bounds {
            let lowerBound = max(0, Int(floor(bounds.minX)))
            let upperBound = min(raster.pixelsWide, Int(ceil(bounds.maxX)))
            try #require(lowerBound < upperBound, "glyph bounds must intersect the raster")
            xRange = lowerBound ..< upperBound
        } else {
            xRange = 0 ..< raster.pixelsWide
        }
        var mostVisible: NSColor?
        var greatestDistance = CGFloat.zero
        for y in 0 ..< raster.pixelsHigh {
            for x in xRange {
                guard let pixel = raster.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let backgroundDistance = distance(pixel, ignored)
                if backgroundDistance > greatestDistance {
                    greatestDistance = backgroundDistance
                    mostVisible = pixel
                }
            }
        }
        #expect(greatestDistance > 0.02, "raster contained no visible text pixels")
        return try #require(mostVisible)
    }

    static func distance(_ lhs: NSColor, _ rhs: NSColor) -> CGFloat {
        let dr = lhs.redComponent - rhs.redComponent
        let dg = lhs.greenComponent - rhs.greenComponent
        let db = lhs.blueComponent - rhs.blueComponent
        return sqrt(dr * dr + dg * dg + db * db)
    }




    @Test
    func markdownMetadataOnlyCapturesClicksOnLinkGlyphs() throws {
        let row = SidebarRowIconTextLine()
        row.configureMetadataEntry(
            SidebarStatusEntry(
                key: "links",
                value: "plain [link](https://example.com)",
                format: .markdown
            ),
            model: Self.makeModel(),
            color: .secondaryLabelColor,
            onOpenURL: { _ in }
        )

        let height = row.measuredHeight(width: 220)
        row.frame = NSRect(x: 0, y: 0, width: 220, height: height)
        row.layoutSubtreeIfNeeded()
        let textView = try #require(
            Self.descendants(of: row)
                .compactMap { $0 as? NSTextView }
                .first { !$0.isHidden }
        )
        let links = Self.links(in: textView)
        #expect(links.count == 1)
        let link = try #require(links.first)
        let plainPoint = try Self.hitTestPoint(forCharacterAt: 0, in: textView)
        let linkPoint = try Self.hitTestPoint(forCharacterAt: link.range.location, in: textView)

        #expect(textView.hitTest(plainPoint) == nil)
        #expect(textView.hitTest(linkPoint) === textView)
    }



    @Test
    func markdownMetadataStaysSingleLineAndHeightStable() throws {
        let markdown = (1...20)
            .map { "[workspace-\($0)](https://example.com/workspaces/\($0))" }
            .joined(separator: " • ")
        let row = SidebarRowIconTextLine()
        row.configureMetadataEntry(
            SidebarStatusEntry(key: "links", value: markdown, format: .markdown),
            model: Self.makeModel(),
            color: .secondaryLabelColor,
            onOpenURL: { _ in }
        )

        let beforeLayout = row.measuredHeight(width: 120)
        row.frame = NSRect(x: 0, y: 0, width: 120, height: beforeLayout)
        row.layoutSubtreeIfNeeded()
        let afterLayout = row.measuredHeight(width: 120)
        let textView = try #require(
            Self.descendants(of: row)
                .compactMap { $0 as? NSTextView }
                .first { !$0.isHidden }
        )

        #expect(textView.textContainer?.maximumNumberOfLines == 1)
        #expect(textView.textContainer?.lineBreakMode == .byTruncatingTail)
        #expect(afterLayout == beforeLayout)
    }

    @Test
    func markdownMetadataTextContainerHasDrawableHeight() throws {
        let row = SidebarRowIconTextLine()
        row.configureMetadataEntry(
            SidebarStatusEntry(
                key: "repo_workspace",
                value: Self.linkedMetadataMarkdown,
                format: .markdown
            ),
            model: Self.makeModel(),
            color: .secondaryLabelColor,
            onOpenURL: { _ in }
        )

        let height = row.measuredHeight(width: 220)
        row.frame = NSRect(x: 0, y: 0, width: 220, height: height)
        row.layoutSubtreeIfNeeded()
        let textView = try #require(
            Self.descendants(of: row)
                .compactMap { $0 as? NSTextView }
                .first { !$0.isHidden }
        )
        let textContainer = try #require(textView.textContainer)
        let layoutManager = try #require(textView.layoutManager)

        layoutManager.ensureLayout(for: textContainer)
        #expect(textContainer.containerSize.height > 0)
        #expect(layoutManager.usedRect(for: textContainer).height > 0)
    }

    @Test
    func metadataRowReconfigurationClearsMutuallyExclusiveState() throws {
        let row = SidebarRowIconTextLine()
        let model = Self.makeModel()
        var firstOpened = 0
        row.configureMetadataEntry(
            SidebarStatusEntry(
                key: "repo_workspace",
                value: Self.linkedMetadataMarkdown,
                format: .markdown
            ),
            model: model,
            color: .secondaryLabelColor,
            onOpenURL: { _ in firstOpened += 1 }
        )
        let markdownView = try #require(
            Self.descendants(of: row).compactMap { $0 as? NSTextView }.first
        )
        let staleLink = try #require(Self.links(in: markdownView).first)

        row.configureMetadataEntry(
            SidebarStatusEntry(key: "plain", value: "plain value"),
            model: model,
            color: .secondaryLabelColor,
            onOpenURL: { _ in }
        )
        #expect(markdownView.isHidden)
        #expect(markdownView.string.isEmpty)
        #expect(Self.links(in: markdownView).isEmpty)
        #expect(!Self.activateLink(staleLink, in: markdownView))
        #expect(firstOpened == 0)

        let explicitURL = try #require(URL(string: "https://example.com/plain"))
        row.configureMetadataEntry(
            SidebarStatusEntry(key: "plain-link", value: "plain link", url: explicitURL),
            model: model,
            color: .secondaryLabelColor,
            onOpenURL: { _ in }
        )
        #expect(markdownView.isHidden)
        #expect(markdownView.string.isEmpty)

        var secondOpened: URL?
        row.configureMetadataEntry(
            SidebarStatusEntry(
                key: "markdown-again",
                value: "[again](https://example.com/again)",
                format: .markdown
            ),
            model: model,
            color: .secondaryLabelColor,
            onOpenURL: { secondOpened = $0 }
        )
        let currentLink = try #require(Self.links(in: markdownView).first)
        #expect(!markdownView.isHidden)
        #expect(markdownView.string == "again")
        #expect(Self.activateLink(currentLink, in: markdownView))
        #expect(secondOpened == URL(string: "https://example.com/again"))
        #expect(firstOpened == 0)
    }





    @Test
    func shortcutHintPillKeepsVisibleDuringFadeOut() async throws {
        let pill = SidebarShortcutHintPillView(reduceMotionProvider: { false })
        pill.configure(text: "⌘1", fontSize: 10, emphasis: 1, colorScheme: .dark)

        pill.configure(text: nil, fontSize: 10, emphasis: 1, colorScheme: .dark)

        #expect(!pill.isHidden)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while !pill.isHidden, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(pill.isHidden)
    }

    @Test
    func shortcutHintPillFadesIn() {
        let pill = SidebarShortcutHintPillView(reduceMotionProvider: { false })

        pill.configure(text: "⌘1", fontSize: 9, emphasis: 1, colorScheme: .dark)

        #expect(!pill.isHidden)
        #expect(pill.layer?.opacity == 1)
        let fadeIn = (pill.layer?.animationKeys() ?? []).compactMap {
            pill.layer?.animation(forKey: $0) as? CABasicAnimation
        }.first { $0.keyPath == "opacity" }
        #expect((fadeIn?.fromValue as? Float) == 0)
        #expect((fadeIn?.toValue as? Float) == 1)
    }

    @Test
    func shortcutHintPillAppearsAtOnceUnderReduceMotion() {
        let pill = SidebarShortcutHintPillView(reduceMotionProvider: { true })

        pill.configure(text: "⌘1", fontSize: 9, emphasis: 1, colorScheme: .dark)

        #expect(pill.layer?.opacity == 1)
        #expect((pill.layer?.animationKeys() ?? []).isEmpty)
    }

    @Test
    func shortcutHintPillFadesOutWithExplicitOpacityAnimationInsideDisabledTransaction() {
        let pill = SidebarShortcutHintPillView(reduceMotionProvider: { false })
        pill.configure(text: "⌘1", fontSize: 9, emphasis: 1, colorScheme: .dark)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pill.configure(text: nil, fontSize: 9, emphasis: 1, colorScheme: .dark)
        CATransaction.commit()

        let hasOpacityAnimation = (pill.layer?.animationKeys() ?? []).contains { key in
            (pill.layer?.animation(forKey: key) as? CABasicAnimation)?.keyPath == "opacity"
        }
        #expect(hasOpacityAnimation)
    }

    @Test
    func shortcutHintPillAppliesReducedMotionVisibilityImmediately() {
        let pill = SidebarShortcutHintPillView(reduceMotionProvider: { true })

        pill.configure(text: "⌘1", fontSize: 9, emphasis: 1, colorScheme: .dark)
        #expect(!pill.isHidden)
        #expect(pill.layer?.opacity == 1)
        #expect((pill.layer?.animationKeys() ?? []).isEmpty)

        pill.configure(text: nil, fontSize: 9, emphasis: 1, colorScheme: .dark)
        #expect(pill.isHidden)
        #expect(pill.layer?.opacity == 0)
        #expect((pill.layer?.animationKeys() ?? []).isEmpty)
    }


    @Test
    func shortcutHintPillNeverInterceptsPointerEvents() {
        let pill = SidebarShortcutHintPillView()
        pill.frame = NSRect(x: 0, y: 0, width: 32, height: 18)
        pill.configure(text: "⌘1", fontSize: 9, emphasis: 1, colorScheme: .dark)
        pill.layoutSubtreeIfNeeded()

        #expect(pill.hitTest(NSPoint(x: 16, y: 9)) == nil)
    }

    @Test
    func shortcutHintPillUsesCompactHorizontalPadding() throws {
        let pill = SidebarShortcutHintPillView()
        pill.configure(text: "⌘1", fontSize: 9, emphasis: 1, colorScheme: .dark)
        let label = try #require(Self.descendants(of: pill).compactMap { $0 as? NSTextField }.first)

        #expect(pill.fittingPillSize().width == ceil(label.sidebarNaturalCellSize.width) + 8)
    }

    @Test
    func shortcutHintPillKeepsAnOpaqueCapsuleUnderItsText() throws {
        let pill = SidebarShortcutHintPillView()
        pill.frame = NSRect(x: 0, y: 0, width: 36, height: 18)
        pill.configure(text: "⌘1", fontSize: 10, emphasis: 1, colorScheme: .dark)
        pill.layoutSubtreeIfNeeded()

        let glass = pill.subviews.first { $0.className == "NSGlassEffectView" }
        let fill = try #require(pill.subviews.first {
            $0.className != "NSGlassEffectView" && !($0 is NSTextField)
        })
        let rim = glass == nil ? 0 : ShortcutHintPalette.glassRimWidth
        // Glass takes its color from the backdrop, so the text's contrast
        // comes from this opaque palette fill on every OS.
        #expect(fill.layer?.backgroundColor == ShortcutHintPalette.background(for: .dark).cgColor)
        #expect(fill.layer?.masksToBounds == true)
        #expect(fill.frame == pill.bounds.insetBy(dx: rim, dy: rim))
        #expect(fill.layer?.cornerRadius == pill.bounds.height / 2 - rim)
        if let glass {
            #expect(glass.frame == pill.bounds)
            #expect(pill.subviews.firstIndex(of: glass)! < pill.subviews.firstIndex(of: fill)!)
        }
    }





    @Test
    func defaultSettingsResolveTheSameStackedVerticalBranchLayoutForBothRows() {
        let settings = SidebarTabItemSettingsSnapshot(defaults: Self.makeDefaults())
        let swiftUIRow = Self.makeSwiftUIRow(settings: settings)
        let appKitRow = Self.makeModel(settings: settings)

        #expect(settings.branchDirectory.branchLayout == .vertical)
        #expect(settings.branchDirectory.branchDirectoryPlacement == .stacked)
        #expect(!settings.branchDirectory.usesLastSegmentPath)
        #expect(!settings.wrapsWorkspaceTitles)
        #expect(swiftUIRow.settings.branchDirectory == settings.branchDirectory)
        #expect(appKitRow.settings.branchDirectory == settings.branchDirectory)
    }

    @Test(arguments: [false, true])
    func storedLegacyBranchLayoutControlsBothRows(_ usesVerticalLayout: Bool) {
        let defaults = Self.makeDefaults()
        defaults.set(usesVerticalLayout, forKey: "sidebarBranchVerticalLayout")
        defaults.set(false, forKey: "sidebarBranchDirectoryStacked")
        let settings = SidebarTabItemSettingsSnapshot(defaults: defaults)
        let expectedLayout: SidebarWorkspaceBranchDirectorySettings.BranchLayout = usesVerticalLayout
            ? .vertical
            : .inline
        let expectedPlacement: SidebarWorkspaceBranchDirectorySettings.BranchDirectoryPlacement = usesVerticalLayout
            ? .stacked
            : .inline

        #expect(settings.branchDirectory.branchLayout == expectedLayout)
        #expect(settings.branchDirectory.branchDirectoryPlacement == expectedPlacement)
        #expect(Self.makeSwiftUIRow(settings: settings).settings.branchDirectory == settings.branchDirectory)
        #expect(Self.makeModel(settings: settings).settings.branchDirectory == settings.branchDirectory)
    }

    @Test(arguments: [false, true])
    func storedBranchDirectoryPlacementRemainsAnIndependentSetting(_ stacks: Bool) {
        let defaults = Self.makeDefaults()
        defaults.set(false, forKey: "sidebarBranchVerticalLayout")
        defaults.set(stacks, forKey: "sidebarBranchDirectoryStacked")
        let settings = SidebarTabItemSettingsSnapshot(defaults: defaults)
        let expected: SidebarWorkspaceBranchDirectorySettings.BranchDirectoryPlacement = stacks
            ? .stacked
            : .inline

        #expect(settings.branchDirectory.branchLayout == .inline)
        #expect(settings.branchDirectory.branchDirectoryPlacement == expected)
        #expect(Self.makeSwiftUIRow(settings: settings).settings.branchDirectory == settings.branchDirectory)
        #expect(Self.makeModel(settings: settings).settings.branchDirectory == settings.branchDirectory)
    }

    @Test(arguments: [false, true])
    func storedPathAndTitlePreferencesAreSharedByBothRows(_ enabled: Bool) {
        let defaults = Self.makeDefaults()
        defaults.set(enabled, forKey: "sidebarPathLastSegmentOnly")
        defaults.set(enabled, forKey: SidebarWorkspaceTitleWrapSettings.key)
        let settings = SidebarTabItemSettingsSnapshot(defaults: defaults)
        let swiftUISettings = Self.makeSwiftUIRow(settings: settings).settings
        let appKitSettings = Self.makeModel(settings: settings).settings

        #expect(settings.branchDirectory.usesLastSegmentPath == enabled)
        #expect(settings.wrapsWorkspaceTitles == enabled)
        #expect(swiftUISettings.branchDirectory.usesLastSegmentPath == enabled)
        #expect(swiftUISettings.wrapsWorkspaceTitles == enabled)
        #expect(appKitSettings.branchDirectory.usesLastSegmentPath == enabled)
        #expect(appKitSettings.wrapsWorkspaceTitles == enabled)
    }

    @Test
    func everyWorkspaceDetailSettingUsesCatalogDefaultsInBothRows() {
        let settings = SidebarTabItemSettingsSnapshot(defaults: Self.makeDefaults())
        let swiftUIDetails = Self.makeSwiftUIRow(settings: settings).settings.details
        let appKitDetails = Self.makeModel(settings: settings).settings.details
        let keys: [KeyPath<SidebarWorkspaceDetailSettings, Bool>] = [
            \.showBranchDirectory,
            \.showPullRequests,
            \.watchGitStatus,
            \.showSSH,
            \.showPorts,
            \.showLog,
            \.showProgress,
            \.showAgentActivity,
            \.showCustomMetadata,
        ]

        for key in keys {
            #expect(settings.details[keyPath: key])
            #expect(swiftUIDetails[keyPath: key] == settings.details[keyPath: key])
            #expect(appKitDetails[keyPath: key] == settings.details[keyPath: key])
        }
    }

    @Test
    func everyStoredWorkspaceDetailPreferenceIsHonoredInBothRows() {
        let cases: [(String, KeyPath<SidebarWorkspaceDetailSettings, Bool>)] = [
            ("sidebarShowBranchDirectory", \.showBranchDirectory),
            ("sidebarShowPullRequest", \.showPullRequests),
            ("sidebarWatchGitStatus", \.watchGitStatus),
            ("sidebarShowSSH", \.showSSH),
            ("sidebarShowPorts", \.showPorts),
            ("sidebarShowLog", \.showLog),
            ("sidebarShowProgress", \.showProgress),
            ("sidebarShowAgentActivity", \.showAgentActivity),
            ("sidebarShowStatusPills", \.showCustomMetadata),
        ]

        for (defaultsKey, detailKey) in cases {
            let defaults = Self.makeDefaults()
            defaults.set(false, forKey: defaultsKey)
            let settings = SidebarTabItemSettingsSnapshot(defaults: defaults)

            #expect(!settings.details[keyPath: detailKey])
            #expect(!Self.makeSwiftUIRow(settings: settings).settings.details[keyPath: detailKey])
            #expect(!Self.makeModel(settings: settings).settings.details[keyPath: detailKey])
        }
    }
}

@Suite
@MainActor
struct SidebarPinnedIndicatorColorTests {
    @Test
    func pinnedGroupUsesWorkspacePinColor() throws {
        let workspaceCell = SidebarAppKitRowCellTests.configuredCell(
            model: SidebarAppKitRowCellTests.makeModel(isPinned: true)
        )
        let groupCell = SidebarGroupHeaderTableCellView()
        groupCell.configurePresentation(model: SidebarGroupHeaderRowModel(
            groupId: UUID(),
            anchorWorkspaceId: UUID(),
            name: "Group",
            iconSymbol: "folder",
            tintHex: nil,
            isCollapsed: false,
            isPinned: true,
            isAnchorActive: false,
            isMultiSelected: false,
            multiSelectionBackgroundStyle: .clear,
            memberCount: 1,
            anchorUnreadCount: 0,
            canMarkRead: false,
            canMarkUnread: false,
            hasLatestNotifications: false,
            canMarkAllRead: false,
            canMarkAllUnread: false,
            shortcutHintText: nil,
            shortcutHintXOffset: 0,
            shortcutHintYOffset: 0,
            fontScale: 1,
            globalFontMagnificationPercent: 100,
            cwdContextMenuItems: [],
            rowSpacing: 2,
            isFirstRow: true,
            isBeingDragged: false,
            topDropIndicatorVisible: false,
            bottomDropIndicatorVisible: false,
            colorSchemeIsDark: true,
            notificationBadgeColorHex: nil
        ))

        let workspacePin = try #require(
            SidebarAppKitRowCellTests.descendants(of: workspaceCell)
                .compactMap { $0 as? NSImageView }
                .first { !$0.isHidden && $0.toolTip != nil }
        )
        let groupPin = try #require(
            SidebarAppKitRowCellTests.descendants(of: groupCell)
                .compactMap { $0 as? NSImageView }
                .first { !$0.isHidden && $0.toolTip != nil }
        )

        #expect(groupPin.contentTintColor == workspacePin.contentTintColor)
    }
}

@Suite
@MainActor
struct SidebarGroupHeaderSelectionEdgeTests {
    private static func edgeWidth(
        subtleSelection: Bool,
        isAnchorActive: Bool,
        isMultiSelected: Bool
    ) -> CGFloat {
        let multiSelectionStyle = sidebarWorkspaceRowBackgroundStyle(
            activeTabIndicatorStyle: .leftRail,
            isActive: false,
            isMultiSelected: true,
            customColorHex: nil,
            colorScheme: .dark,
            sidebarSelectionColorHex: nil,
            subtleSelection: subtleSelection
        )
        let anchorActiveEdgeColor = sidebarGroupHeaderAnchorActiveEdgeNSColor(
            activeTabIndicatorStyle: .leftRail,
            subtleSelection: subtleSelection,
            sidebarSelectionColorHex: nil,
            colorScheme: .dark,
            increaseContrast: false
        )
        let cell = SidebarGroupHeaderTableCellView()
        cell.configurePresentation(model: SidebarGroupHeaderRowModel(
            groupId: UUID(),
            anchorWorkspaceId: UUID(),
            name: "Group",
            iconSymbol: "folder",
            tintHex: nil,
            isCollapsed: false,
            isPinned: false,
            isAnchorActive: isAnchorActive,
            isMultiSelected: isMultiSelected,
            multiSelectionBackgroundStyle: multiSelectionStyle,
            anchorActiveEdgeColor: anchorActiveEdgeColor,
            memberCount: 1,
            anchorUnreadCount: 0,
            canMarkRead: false,
            canMarkUnread: false,
            hasLatestNotifications: false,
            canMarkAllRead: false,
            canMarkAllUnread: false,
            shortcutHintText: nil,
            shortcutHintXOffset: 0,
            shortcutHintYOffset: 0,
            fontScale: 1,
            globalFontMagnificationPercent: 100,
            cwdContextMenuItems: [],
            rowSpacing: 2,
            isFirstRow: true,
            isBeingDragged: false,
            topDropIndicatorVisible: false,
            bottomDropIndicatorVisible: false,
            colorSchemeIsDark: true,
            notificationBadgeColorHex: nil
        ))
        return cell.backgroundView.layer?.borderWidth ?? 0
    }

    @Test
    func selectedGroupHeadersDrawTheSubtleSelectionHairline() {
        #expect(Self.edgeWidth(subtleSelection: true, isAnchorActive: true, isMultiSelected: false) == 1)
        #expect(Self.edgeWidth(subtleSelection: true, isAnchorActive: false, isMultiSelected: true) == 1)
        #expect(Self.edgeWidth(subtleSelection: true, isAnchorActive: false, isMultiSelected: false) == 0)
    }

    @Test
    func legacySelectionGroupHeadersDrawNoHairline() {
        #expect(Self.edgeWidth(subtleSelection: false, isAnchorActive: true, isMultiSelected: false) == 0)
        #expect(Self.edgeWidth(subtleSelection: false, isAnchorActive: false, isMultiSelected: true) == 0)
    }
}

@Suite
@MainActor
struct SidebarGroupHeaderBadgeColorTests {
    private static func badgeFill(notificationBadgeColorHex: String?) throws -> CGColor {
        let cell = SidebarGroupHeaderTableCellView()
        cell.configurePresentation(model: SidebarGroupHeaderRowModel(
            groupId: UUID(),
            anchorWorkspaceId: UUID(),
            name: "Group",
            iconSymbol: "folder",
            tintHex: nil,
            isCollapsed: false,
            isPinned: false,
            isAnchorActive: false,
            isMultiSelected: false,
            multiSelectionBackgroundStyle: .clear,
            memberCount: 1,
            anchorUnreadCount: 3,
            canMarkRead: true,
            canMarkUnread: false,
            hasLatestNotifications: true,
            canMarkAllRead: false,
            canMarkAllUnread: false,
            shortcutHintText: nil,
            shortcutHintXOffset: 0,
            shortcutHintYOffset: 0,
            fontScale: 1,
            globalFontMagnificationPercent: 100,
            cwdContextMenuItems: [],
            rowSpacing: 2,
            isFirstRow: true,
            isBeingDragged: false,
            topDropIndicatorVisible: false,
            bottomDropIndicatorVisible: false,
            colorSchemeIsDark: true,
            notificationBadgeColorHex: notificationBadgeColorHex
        ))
        let badge = try #require(
            SidebarAppKitRowCellTests.descendants(of: cell)
                .compactMap { $0 as? SidebarRowUnreadBadgeView }
                .first { !$0.isHidden }
        )
        return try #require(badge.layer?.backgroundColor)
    }

    @Test
    func groupBadgeUsesNotificationBadgeColorSetting() throws {
        let expected = try #require(NSColor(hex: "#E5484D"))
        #expect(try Self.badgeFill(notificationBadgeColorHex: "#E5484D") == expected.cgColor)
    }

    @Test
    func groupBadgeFallsBackToCmdrAccentNotSystemAccent() throws {
        #expect(try Self.badgeFill(notificationBadgeColorHex: nil) == CmdrAccentColor().nsColor(isDark: true).cgColor)
    }

    @Test
    func badgeResolverIgnoresInvalidHex() {
        let fallback = NSColor.systemPurple
        #expect(cmdrNotificationBadgeNSColor(hex: "not a color", fallback: fallback) == fallback)
        #expect(cmdrNotificationBadgeNSColor(hex: nil, fallback: fallback) == fallback)
    }
}
