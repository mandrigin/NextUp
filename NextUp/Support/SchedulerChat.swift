import Foundation
import Observation

@Observable @MainActor
final class SchedulerChat {
    struct Turn: Identifiable {
        let id = UUID()
        let question: String
        var answer: String
        var slots: [CallSlot] = []
        var prompt: String?
        var source = ""
        var updated: Date?
        var target: AIConversation.Target?
    }

    var draft = ""
    private(set) var turns: [Turn] = []
    private(set) var searching = false
    private var context = CallConversation()
    private var conversation = AIConversation()
    private var activeProvider: SchedulerProvider?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let ask: @Sendable (SchedulerPrompt, SchedulerProvider) async throws -> SchedulerReply

    init(ask: @escaping @Sendable (SchedulerPrompt, SchedulerProvider) async throws -> SchedulerReply = SchedulerCLI.chat) {
        self.ask = ask
    }

    func clear() {
        stop()
        turns = []
        draft = ""
        context = CallConversation()
        conversation = AIConversation()
        activeProvider = nil
    }

    func stop() {
        guard searching else { return }
        work?.cancel()
        work = nil
        searching = false
        turns[turns.count - 1].answer = "Stopped."
    }

    func send(_ message: String, provider: SchedulerProvider?, privateTerms: Set<String> = [],
              availability: @escaping @MainActor (DateInterval) throws -> AgendaAvailability) {
        let question = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        stop()
        draft = ""
        if activeProvider != provider {
            // Local-only messages and another provider's history must never cross modes.
            context = CallConversation()
            conversation = AIConversation()
            activeProvider = provider
        }
        guard let provider else { return checkLocally(question, availability: availability) }

        let now = Date.now
        let calendar = Calendar.current
        let window = DateInterval(start: calendar.startOfDay(for: now), end: AgendaWeek.end(from: now))
        let index = turns.count
        turns.append(Turn(question: question, answer: "Thinking…"))
        let input: SchedulerPrompt
        do {
            let agenda = try availability(window)
            input = try conversation.request(question, agenda: agenda, window: window, now: now,
                                             calendar: calendar, privateTerms: privateTerms)
            turns[index].updated = agenda.updated
            turns[index].prompt = input.prompt
            turns[index].source = provider.name
        } catch {
            turns[index].answer = Self.failure(error, provider: provider)
            return
        }
        searching = true
        work = Task {
            guard !Task.isCancelled else { return }
            defer {
                if !Task.isCancelled {
                    searching = false
                    work = nil
                }
            }
            do {
                let reply = try await ask(input, provider)
                try Task.checkCancellation()
                // The normal refresh may have added a meeting during inference.
                let current = try availability(window)
                let choices = try reply.validated(in: window, agenda: current, now: .now, calendar: calendar)
                if let action = reply.action {
                    guard choices.isEmpty, let target = conversation.target(action, for: input, agenda: current,
                                                                            now: .now, calendar: calendar) else {
                        turns[index].answer = "I couldn’t match a single meeting. Which title and start time did you mean?"
                        return
                    }
                    turns[index].target = target
                    _ = conversation.accept(reply, for: input)
                    turns[index].answer = target.kind == .join ? "Open this meeting in Chrome?" : "Review this invitation before replying."
                } else {
                    turns[index].answer = conversation.accept(reply, for: input)
                }
                turns[index].slots = choices
                turns[index].updated = current.updated
            } catch {
                guard !Task.isCancelled else { return }
                turns[index].answer = Self.failure(error, provider: provider)
            }
        }
    }

    private static func failure(_ error: Error, provider: SchedulerProvider?) -> String {
        switch error {
        case AgendaAvailability.Failure.noSelection:
            return "Choose at least one calendar with ⌘K so I can check your agenda."
        case AgendaAvailability.Failure.outsideWeek(let end):
            let last = end.addingTimeInterval(-1).formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
            return "Your local agenda goes through \(last). Which day in that range works for you?"
        case AgendaAvailability.Failure.incomplete:
            return "The local agenda hasn’t finished syncing all selected calendars. Try again after the next update."
        case SchedulerCLI.Failure.conflict:
            return "I couldn’t verify those times against your latest agenda. Please ask again or use Check only."
        case SchedulerCLI.Failure.tooLarge:
            return "The conversation and agenda are too long. Start a new chat or use Check only."
        case SchedulerCLI.Failure.invalidReply:
            return "I couldn’t read the reply. Try asking again or use Check only."
        case SchedulerCLI.Failure.timeout:
            return "The reply took too long. Try again or use Check only."
        default:
            return "I couldn’t reach \(provider?.name ?? "the assistant"). Check your CLI sign-in or choose Check only for a local search."
        }
    }

    private func checkLocally(_ question: String, availability: (DateInterval) throws -> AgendaAvailability) {
        if question.lowercased().contains(/^why\b/), turns.last?.prompt == nil,
           let slot = turns.last?.slots.first {
            let gap = slot.gap
            let text = "Your agenda is free from \(Self.clock(gap.start)) to \(Self.clock(gap.end)) on \(slot.id.formatted(.dateTime.weekday(.wide))). That gives you \(RelativeTime.duration(Int(gap.duration / 60))) for the call and any breaks."
            turns.append(Turn(question: question, answer: text))
            return
        }
        let calendar = Calendar.current
        let now = Date.now
        func reply(_ text: String) {
            turns.append(Turn(question: question, answer: text))
        }
        let request: CallRequest
        switch context.receive(question, now: now, calendar: calendar) {
        case .reply(let text): return reply(text)
        case .search(let value): request = value
        }
        let day = request.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        guard let window = request.window(now: now, calendar: calendar) else {
            return reply("There isn’t enough time left in that window on \(day). Try another day or a wider time range.")
        }

        let agenda: AgendaAvailability
        do {
            agenda = try availability(window)
        } catch { return reply(Self.failure(error, provider: nil)) }

        let options = CallSlot.candidates(in: window, busy: agenda.blocks.map(\.interval), minutes: request.minutes,
                                          now: now, calendar: calendar)
        guard let first = options.first else {
            let answer = "I couldn’t fit \(request.minutes) minutes on \(day) between \(Self.clock(window.start)) and \(Self.clock(window.end)). Want to try another time?"
            turns.append(Turn(question: question, answer: answer, updated: agenda.updated))
            return
        }
        context.best = first.interval
        var answer = "I’d pick \(Self.clock(first.id)) on \(day) for \(request.minutes) minutes."
        let prior = first.interval.start.timeIntervalSince(first.gap.start) <= 5400
            ? agenda.blocks.first(where: { $0.interval.end == first.gap.start })?.title : nil
        let next = first.gap.end.timeIntervalSince(first.interval.end) <= 5400
            ? agenda.blocks.first(where: { $0.interval.start == first.gap.end })?.title : nil
        switch (prior, next) {
        case let (a?, b?): answer += " Between “\(a)” and “\(b)”."
        case let (a?, nil): answer += " After “\(a)”."
        case let (nil, b?): answer += " Before “\(b)”."
        default: break
        }
        turns.append(Turn(question: question, answer: answer, slots: Array(options.prefix(3)), updated: agenda.updated))
    }

    private static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
