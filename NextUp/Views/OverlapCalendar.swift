import SwiftUI

/// A time axis stays visible even when many simultaneous calls require horizontal scrolling.
struct OverlapCalendar: View {
    private static let coral = Color(hex: "FF937B")
    private let block: AgendaWeek.Block
    private let layout: OverlapLayout
    private let now: Date
    private let featured: String?
    private let rowHeight: CGFloat

    init(block: AgendaWeek.Block, now: Date, featured: String?, rowHeight: CGFloat) {
        self.block = block
        self.now = now
        self.featured = featured
        self.rowHeight = rowHeight
        layout = OverlapLayout(block: block, rowHeight: rowHeight)
    }

    private var detail: CGFloat { max(12, min(18, rowHeight * 0.30)) }
    private var currentY: CGFloat? {
        now >= block.interval.start && now < block.interval.end ? layout.position(now) : nil
    }
    private var overlap: String {
        let seconds = layout.overlapDuration
        return seconds < 60 ? "<1 min" : RelativeTime.duration(Int(seconds / 60))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "square.on.square")
                Text("\(overlap) overlap").fontWeight(.bold)
                Text("·  \(block.count) calls").foregroundStyle(Instrument.muted)
                Spacer(minLength: 4)
                Text(RelativeTime.range(of: block.interval))
                    .monospacedDigit().foregroundStyle(Instrument.muted)
            }
            .foregroundStyle(Self.coral)
            .lineLimit(1).minimumScaleFactor(0.8)
            .font(.system(size: detail + 1, weight: .medium))
            .frame(height: rowHeight * 0.72)
            .accessibilityElement(children: .combine)

            GeometryReader { area in
                let gutter = detail * 5.7
                let available = max(1, area.size.width - gutter)
                let minimum = CGFloat(layout.columns) * 156
                HStack(spacing: 0) {
                    axis.frame(width: gutter)
                    if minimum <= available {
                        chart(width: available, scrolling: false)
                    } else {
                        ScrollView(.horizontal) {
                            chart(width: minimum, scrolling: true)
                        }
                        .scrollIndicatorsFlash(onAppear: true)
                    }
                }
            }
            .frame(height: layout.height)
            .padding(.vertical, detail * 0.72)
        }
        .padding(.horizontal, 12).padding(.top, 3).padding(.bottom, 6)
        .background(
            RoundedRectangle(cornerRadius: 10).fill(Color(hex: "151819"))
                .overlay { RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.07)) }
        )
        .padding(.vertical, 4)
    }

    private var axis: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            Rectangle().fill(.white.opacity(0.14)).frame(width: 1).padding(.trailing, 10)
            ForEach(layout.conflicts, id: \.start) { interval in
                let top = layout.position(interval.start)
                Capsule().fill(Self.coral)
                    .frame(width: 4, height: max(2, layout.position(interval.end) - top))
                    .padding(.trailing, 8.5).offset(y: top)
            }
            ForEach(layout.labels(minimumSpacing: detail * 1.65)) { tick in
                Text(tick.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: detail, weight: .medium).monospacedDigit())
                    .foregroundStyle(Instrument.muted)
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .frame(height: detail * 1.5)
                    .padding(.trailing, 20)
                    .offset(y: tick.y - detail * 0.75)
            }
            if let currentY {
                Circle().fill(Instrument.mint).frame(width: 9, height: 9)
                    .padding(.trailing, 6).offset(y: currentY - 4.5)
            }
        }
        .accessibilityHidden(true)
    }

    private func chart(width: CGFloat, scrolling: Bool) -> some View {
        let gap: CGFloat = 6
        let unit = (width + gap) / CGFloat(layout.columns)
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(layout.labels(minimumSpacing: detail * 1.65)) { tick in
                Rectangle().fill(.white.opacity(0.11)).frame(height: 1).offset(y: tick.y)
            }
            if let currentY {
                Rectangle().fill(Instrument.mint.opacity(0.55)).frame(height: 1)
                    .offset(y: currentY).allowsHitTesting(false)
            }
            ForEach(layout.cards) { item in
                let top = layout.position(item.interval.start)
                let cardHeight = layout.position(item.interval.end) - top - 4
                let cardWidth = unit * CGFloat(item.span) - gap
                CalendarCard(meeting: item.meeting, featured: item.id == featured, now: now,
                             width: cardWidth, height: cardHeight, detail: detail, scrolling: scrolling)
                    .offset(x: CGFloat(item.column) * unit, y: top + 2)
            }
        }
        .frame(width: width, height: layout.height)
    }
}

private struct CalendarCard: View {
    let meeting: Meeting
    let featured: Bool
    let now: Date
    let width: CGFloat
    let height: CGFloat
    let detail: CGFloat
    let scrolling: Bool

    private var accent: Color { Color(hex: meeting.calendarColor) }
    private var interval: String { RelativeTime.range(of: DateInterval(start: meeting.start, end: meeting.end)) }
    private var live: Bool { meeting.isLive(at: now) }

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: meeting.title)
                    .font(.system(size: min(20, detail + 3), weight: .semibold))
                    .lineLimit(height >= detail * 5.5 ? 2 : 1)
                    .minimumScaleFactor(0.82)
                    .foregroundStyle(Instrument.ivory)
                HStack(spacing: 6) {
                    Text(interval).monospacedDigit().minimumScaleFactor(0.75)
                    if live {
                        if width >= 310 {
                            Text("Live · \(RelativeTime.countdown(to: meeting.end, now: now)) left")
                                .foregroundStyle(Instrument.mint)
                        } else {
                            Circle().fill(Instrument.mint).frame(width: 7, height: 7).accessibilityLabel("Live")
                        }
                    } else if featured && width >= 240 {
                        Text("Up next").foregroundStyle(Instrument.amber)
                    } else if let status = meeting.response?.label, width >= 265 {
                        Text(status).foregroundStyle(Instrument.muted)
                    } else if meeting.unconfirmed {
                        Image(systemName: meeting.response == .tentative ? "questionmark.circle" : "envelope")
                            .foregroundStyle(Instrument.amber)
                            .accessibilityLabel(meeting.response?.label ?? "")
                    }
                }
                .font(.system(size: detail, weight: .medium)).foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            MeetingMenuButton(meeting: meeting)
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .padding(.top, height >= 64 ? 9 : 5)
        .frame(width: width, height: height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 7).fill(Color(hex: "151819"))
                .overlay { RoundedRectangle(cornerRadius: 7).fill(accent.opacity(0.19)) }
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(accent.opacity(0.34)) }
                .overlay(alignment: .leading) { Rectangle().fill(accent).frame(width: 4) }
                .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .contentShape(Rectangle())
        .help("\(meeting.title) · \(interval) · \(meeting.calendarName)")
        .accessibilityElement(children: .contain)
        .contextMenu { MeetingTitleMenu(meeting: meeting) }
        .modifier(LiveSwipe(meeting: scrolling ? nil : meeting, now: now))
    }
}
