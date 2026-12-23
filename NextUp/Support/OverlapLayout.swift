import Foundation

/// A miniature day view for a single connected group of calls.
struct OverlapLayout {
    struct Card: Identifiable {
        let meeting: Meeting
        let interval: DateInterval
        let column: Int
        var span = 1
        var id: String { meeting.id }
    }

    struct Tick: Identifiable {
        let date: Date
        let y: CGFloat
        var id: Date { date }
    }

    let cards: [Card]
    let columns: Int
    let ticks: [Tick]
    let conflicts: [DateInterval]
    let height: CGFloat
    var overlapDuration: TimeInterval { conflicts.reduce(0) { $0 + $1.duration } }

    init(block: AgendaWeek.Block, rowHeight: CGFloat) {
        let bounds = block.interval
        var columns: [[DateInterval]] = []
        var cards: [Card] = []
        var changes: [Date: Int] = [:]
        var startsEndingAt: [Date: Date] = [:]
        let ordered = block.meetings.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end > $1.end }
            return $0.id < $1.id
        }
        for meeting in ordered {
            let start = max(bounds.start, meeting.start)
            let end = min(bounds.end, meeting.end)
            guard end > start else { continue }
            let interval = DateInterval(start: start, end: end)
            // Touching endpoints may use the same column.
            let lane = columns.firstIndex { $0.last!.end <= start } ?? columns.count
            if lane == columns.count { columns.append([]) }
            columns[lane].append(interval)
            cards.append(Card(meeting: meeting, interval: interval, column: lane))
            changes[start, default: 0] += 1
            changes[end, default: 0] -= 1
            startsEndingAt[end] = max(startsEndingAt[end] ?? start, start)
        }
        // Give a meeting the unused space to its right when the whole span is clear.
        for index in cards.indices {
            let card = cards[index]
            for other in columns.dropFirst(card.column + 1) {
                if other.contains(where: { $0.start < card.interval.end && $0.end > card.interval.start }) { break }
                cards[index].span += 1
            }
        }
        self.cards = cards
        self.columns = max(1, columns.count)

        // Normally minutes are proportional. In long groups a very short event
        // needs room for its title. Stretch the shared axis at its end so every
        // column still lines up, and no card covers the next one.
        let minimum = max(52, rowHeight * 1.1)
        let shortest = cards.map(\.interval.duration).min() ?? 1
        let duration = max(1, bounds.duration)
        let natural = max(rowHeight * 2.4, duration / 60 * rowHeight / 28, minimum * duration / shortest)
        let scale = min(rowHeight * 4.8, natural) / duration
        var positions: [Date: CGFloat] = [:]
        var time = bounds.start
        var y: CGFloat = 0
        var active = 0
        var overlapStart: Date?
        var conflicts: [DateInterval] = []
        var ticks: [Tick] = []
        for date in changes.keys.sorted() {
            y += date.timeIntervalSince(time) * scale
            if let start = startsEndingAt[date], let top = positions[start] {
                y = max(y, top + minimum)
            }
            positions[date] = y
            ticks.append(Tick(date: date, y: y))
            time = date
            active += changes[date, default: 0]
            if active >= 2 && overlapStart == nil {
                overlapStart = date
            } else if active < 2, let start = overlapStart {
                conflicts.append(DateInterval(start: start, end: date))
                overlapStart = nil
            }
        }
        self.ticks = ticks
        self.conflicts = conflicts
        height = y
    }

    /// Interpolate between actual event boundaries for the moving current-time line.
    func position(_ date: Date) -> CGFloat {
        guard let next = ticks.firstIndex(where: { $0.date >= date }) else { return height }
        guard next > 0 else { return 0 }
        let a = ticks[next - 1], b = ticks[next]
        let fraction = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return a.y + fraction * (b.y - a.y)
    }

    func labels(minimumSpacing: CGFloat) -> [Tick] {
        guard let first = ticks.first, let last = ticks.last, first.date < last.date else { return ticks }
        var result = [first]
        for tick in ticks.dropFirst().dropLast() {
            if tick.y - result.last!.y >= minimumSpacing && last.y - tick.y >= minimumSpacing {
                result.append(tick)
            }
        }
        return result + [last]
    }
}
