import Foundation

/// Compare small grids of luma samples. Subtract a global exposure shift so a change
/// in screen brightness alone is less likely to wake the display again.
struct MotionDetector {
    private var previous: [Int] = []
    private var consecutive = 0

    mutating func observe(_ grid: [Int], threshold: Int) -> Bool {
        defer { previous = grid }
        guard !grid.isEmpty, grid.count == previous.count else {
            consecutive = 0
            return false
        }
        let delta = zip(grid, previous).map(-)
        let shift = delta.reduce(0, +) / delta.count
        let changed = delta.filter { abs($0 - shift) > threshold }.count
        consecutive = changed * 100 >= grid.count * 4 ? consecutive + 1 : 0
        if consecutive >= 2 {
            consecutive = 0
            return true
        }
        return false
    }
}
