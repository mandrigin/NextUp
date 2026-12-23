import SwiftUI

struct UpcomingAgenda: View {
    @Environment(AppModel.self) private var model
    let week: AgendaWeek
    let now: Date
    let rowHeight: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            if week.featured == nil {
                HStack {
                    Text("Next \(AgendaWeek.dayCount) days")
                        .font(.system(size: rowHeight * 0.6, weight: .bold))
                        .foregroundStyle(Instrument.ivory)
                    Spacer()
                    if !model.stale {
                        Text("No meetings in the next \(Glance.windowHours) hours")
                            .font(.system(size: rowHeight * 0.35, weight: .medium))
                            .foregroundStyle(Instrument.muted)
                    }
                }
            }
            ScrollView(.vertical) {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(week.days) { day in
                        Section {
                            ForEach(day.blocks) { block in
                                VStack(spacing: 0) {
                                    if let gap = block.freeBefore, !model.stale {
                                        freeTime(gap)
                                    }
                                    calls(block, today: day.offset == 0)
                                }
                            }
                        } header: {
                            heading(day)
                        }
                    }
                }
                .padding(.trailing, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicatorsFlash(onAppear: true)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, Instrument.caseColor], startPoint: .top, endPoint: .bottom)
                    .frame(height: rowHeight * 0.25)
                    .allowsHitTesting(false)
            }
            .accessibilityLabel("Upcoming meetings for the next \(AgendaWeek.dayCount) days")
        }
    }

    private func heading(_ day: AgendaWeek.Day) -> some View {
        let accent = day.offset == 0 ? Instrument.amber : Instrument.ivory
        return HStack(spacing: 12) {
            Group {
                switch day.offset {
                case 0: Text("Today")
                case 1: Text("Tomorrow")
                default: Text(day.date.formatted(.dateTime.weekday(.wide)))
                }
            }
            .foregroundStyle(accent)
            .fontWeight(.bold)
            Text(day.date.formatted(day.offset < 2 ? .dateTime.weekday(.abbreviated).day().month(.abbreviated)
                                                   : .dateTime.day().month(.abbreviated)))
            Rectangle().fill(accent.opacity(0.3)).frame(height: 1)
            if day.blocks.isEmpty && !model.stale {
                Text(day.includesFeatured ? "No other meetings" : "No meetings")
                    .fontWeight(.regular)
            }
        }
        .font(.system(size: rowHeight * 0.37, weight: .medium))
        .foregroundStyle(Instrument.muted)
        .frame(height: rowHeight * 0.9)
        .background { Instrument.caseColor.padding(.vertical, -1) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var detailSize: CGFloat { max(12, rowHeight * 0.31) }

    private func duration(_ interval: DateInterval) -> String {
        interval.duration < 60 ? "<1 min" : RelativeTime.duration(Int(interval.duration / 60))
    }

    private func freeTime(_ gap: DateInterval) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "cup.and.saucer")
            Text("\(duration(gap)) free").fontWeight(.semibold)
            Text(RelativeTime.range(of: gap)).monospacedDigit().foregroundStyle(Instrument.muted)
            Rectangle().fill(Instrument.mint.opacity(0.17)).frame(height: 1)
        }
        .font(.system(size: detailSize))
        .foregroundStyle(Instrument.mint)
        .padding(.leading, 12)
        .frame(height: rowHeight * 0.64)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func calls(_ block: AgendaWeek.Block, today: Bool) -> some View {
        if block.overlaps {
            OverlapCalendar(block: block, now: now, featured: week.featured?.id, rowHeight: rowHeight)
        } else {
            rows(block, today: today)
        }
    }

    private func rows(_ block: AgendaWeek.Block, today: Bool) -> some View {
        let grouped = block.count > 1
        let accent = Instrument.amber
        return VStack(spacing: 0) {
            if grouped {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                    Text("Back to back").fontWeight(.bold)
                    Text("\(block.count) calls · \(duration(block.interval))")
                    Spacer()
                    Text(RelativeTime.range(of: block.interval)).monospacedDigit()
                }
                .lineLimit(1)
                .font(.system(size: detailSize, weight: .medium))
                .foregroundStyle(accent)
                .padding(.top, 6)
                .frame(height: rowHeight * 0.7)
                .accessibilityElement(children: .combine)
            }
            ForEach(block.meetings) { meeting in
                row(meeting, today: today)
                    .modifier(LiveSwipe(meeting: meeting, now: now))
                    .contentShape(Rectangle())
                    .contextMenu { MeetingTitleMenu(meeting: meeting) }
            }
        }
        .padding(.horizontal, 12)
        .background {
            if grouped {
                LinearGradient(colors: [accent.opacity(0.14), accent.opacity(0.035)], startPoint: .leading, endPoint: .trailing)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 3) }
            }
        }
    }

    private func row(_ meeting: Meeting, today: Bool) -> some View {
        let live = meeting.isLive(at: now)
        let fontSize = rowHeight * 0.4
        return HStack(spacing: 14) {
            Text(live ? RelativeTime.clock(meeting.start, relativeTo: now) : meeting.start.formatted(.dateTime.hour().minute()))
                .foregroundStyle(Instrument.muted)
                .monospacedDigit()
                .frame(minWidth: fontSize * 3, alignment: .trailing)
                .layoutPriority(1)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: meeting.calendarColor))
                .frame(width: 5, height: rowHeight * 0.46)
            if let label = meeting.response?.label {
                Text(label)
                    .font(.system(size: max(12, rowHeight * 0.29), weight: .semibold))
                    .layoutPriority(1)
            }
            Text(meeting.title).help(meeting.title + " · " + meeting.calendarName)
            Spacer(minLength: 0)
            Group {
                if live {
                    Text("Live · \(RelativeTime.countdown(to: meeting.end, now: now)) left")
                } else if meeting.id == week.featured?.id {
                    Text("Up next").foregroundStyle(Instrument.amber)
                } else if today {
                    Text("in \(RelativeTime.countdown(to: meeting.start, now: now))")
                } else {
                    Text("Ends \(RelativeTime.clock(meeting.end, relativeTo: meeting.start))")
                }
            }
            .foregroundStyle(live ? Instrument.mint : Instrument.muted)
            .monospacedDigit()
            .layoutPriority(1)
            MeetingMenuButton(meeting: meeting)
        }
        .lineLimit(1)
        .foregroundStyle(Instrument.ivory)
        .font(.system(size: fontSize, weight: .semibold))
        .frame(height: rowHeight)
    }
}
