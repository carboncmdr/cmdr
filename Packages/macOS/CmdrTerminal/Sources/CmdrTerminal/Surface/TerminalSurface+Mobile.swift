public import Foundation
public import GhosttyKit

// MARK: - Paired-iPhone (mobile) input and grid export

extension TerminalSurface {
    /// Forward a mobile scroll gesture to this real surface. libghostty does the
    /// mode-correct thing: a normal screen moves the viewport into scrollback;
    /// an alt screen with mouse reporting encodes mouse-wheel to the PTY for the
    /// program (vim/less/htop). `col`/`row` is the grid cell under the finger so
    /// the alt-screen wheel reports at the right cell. Runs on the main actor
    /// like the desktop's own scroll path.
    @MainActor
    public func mobileScroll(deltaLines: Double, col: Int, row: Int) {
        guard deltaLines != 0 else { return }
        didReceiveExplicitInput()
        mobileScrollAfterInputNotification(
            deltaLines: deltaLines,
            col: col,
            row: row
        )
    }

    @MainActor
    private func mobileScrollAfterInputNotification(
        deltaLines: Double,
        col: Int,
        row: Int
    ) {
        if deferInputDuringRuntimeClipboardRead(
            estimatedBytes: MemoryLayout<Double>.size
                + (2 * MemoryLayout<Int>.size),
            replay: { [weak self] in
                self?.mobileScrollAfterInputNotification(
                    deltaLines: deltaLines,
                    col: col,
                    row: row
                )
            }
        ) {
            return
        }
        guard let surface = liveSurfaceForGhosttyAccess(reason: "mobileScroll") else { return }
        let size = ghostty_surface_size(surface)
        // The surface is sized in backing pixels; `ghostty_surface_mouse_pos`
        // wants points, so divide the cell size by the content scale.
        let scale = max(Double(lastXScale), 1)
        let cellWidthPt = Double(size.cell_width_px) / scale
        let cellHeightPt = Double(size.cell_height_px) / scale
        let posX = (Double(col) + 0.5) * cellWidthPt
        let posY = (Double(row) + 0.5) * cellHeightPt
        ghostty_surface_mouse_pos(surface, posX, posY, GHOSTTY_MODS_NONE)
        ghostty_surface_mouse_scroll(surface, 0, deltaLines, 0)
        didAcceptExplicitInput()
    }

    /// Forward a mobile tap to this real surface as a left mouse click at the
    /// given grid cell. libghostty does the mode-correct thing: a program with
    /// mouse reporting (alt-screen TUIs like lazygit/htop/fzf) gets an encoded
    /// click report to its PTY; a normal screen treats it as an empty selection,
    /// which is harmless. `col`/`row` is the grid cell under the finger. Runs on
    /// the main actor like the desktop's own click path.
    @MainActor
    public func mobileClick(col: Int, row: Int) {
        didReceiveExplicitInput()
        mobileClickAfterInputNotification(col: col, row: row)
    }

    @MainActor
    private func mobileClickAfterInputNotification(col: Int, row: Int) {
        if deferInputDuringRuntimeClipboardRead(
            estimatedBytes: 2 * MemoryLayout<Int>.size,
            replay: { [weak self] in
                self?.mobileClickAfterInputNotification(col: col, row: row)
            }
        ) {
            return
        }
        guard let surface = liveSurfaceForGhosttyAccess(reason: "mobileClick") else { return }
        let clickRuntimeGeneration = runtimeSurfaceGeneration
        surfaceView.positionMobilePointer(
            on: surface,
            column: col,
            row: row,
            contentScale: lastXScale
        )
        withRuntimeClipboardPasteIntent {
            surfaceView.sendMobileMouseButton(
                GHOSTTY_MOUSE_PRESS,
                on: surface
            )
            guard runtimeSurfaceGeneration == clickRuntimeGeneration,
                  let releaseSurface = liveSurfaceForGhosttyAccess(
                    reason: "mobileClickRelease"
                  ) else {
                return
            }
            surfaceView.sendMobileMouseButton(
                GHOSTTY_MOUSE_RELEASE,
                on: releaseSurface
            )
        }
        didAcceptExplicitInput()
    }
}
