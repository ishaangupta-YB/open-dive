import Foundation

/// The colours of our ordinary windows: settings, setup and the main one. They look like the Mac's own, and only what is
/// chosen, switched on or the main thing to do has our pink ("Settings A", the owner's choice of 27 December 2026).
/// The bar and what lies over other apps keep the colours of `Theme`.
public enum Pane: String, Sendable, Hashable, CaseIterable {
    /// Behind everything, behind a group of rows, and behind the list of pages.
    case ground, group, side
    /// Words, and the smaller line under them.
    case ink, second
    /// Links and small signs in our colour.
    case link
    /// The page that is chosen and the main button, and the words on them.
    case fill, onFill
    /// A switch that is on.
    case control
    /// Something is wrong, or needs care.
    case warning
    /// Between two things. Says nothing by itself, so it may be faint.
    case line

    public func color(_ mode: Theme.Mode, isStrong: Bool = false) -> Paint.RGB {
        let pair: (light: Int, dark: Int) = switch self {
        case .ground: (0xFFFFFF, 0x1F1D21)
        // In light mode darker than in the owner's picture (#F5F4F6), so that the groups stand apart as it was meant.
        case .group: (0xEFEDF1, 0x2A282D)
        case .side: (0xF1EEF2, 0x2A272D)
        // With "Increase contrast" on, words are black or white and lines can be seen.
        case .ink: isStrong ? (0x000000, 0xFFFFFF) : (0x1D1D1F, 0xF2F0F4)
        case .second: isStrong ? (0x2B2930, 0xE6E3EA) : (0x5A5760, 0xB5B1BA)
        case .link: isStrong ? (0x7A1F47, 0xFFC2DB) : (0xA23B67, 0xF08DB8)
        case .fill: isStrong ? (0x7A1F47, 0xC0457D) : (0xA23B67, 0xC0457D)
        case .onFill: (0xFFFFFF, 0xFFFFFF)
        case .control: isStrong ? (0x7A1F47, 0xF08DB8) : (0xA23B67, 0xD0508A)
        case .warning: isStrong ? (0x8F1600, 0xFFB49A) : (0xB3261E, 0xFF9B80)
        case .line: isStrong ? (0x807C86, 0x8E8A95) : (0xDDDADF, 0x3D3A41)
        }
        return Paint.RGB(mode == .light ? pair.light : pair.dark)
    }
}
