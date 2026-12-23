@preconcurrency import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Screen { case setup, signIn, meetings }

    private static let refreshInterval: TimeInterval = 60
    private static let selectionKey = "selectedCalendarIDs"
    private static let knownKey = "knownCalendarIDs"
    private static let customKey = "customCalendars"
    private static let palette = ["#8ab4f8", "#f28b82", "#fdd663", "#81c995", "#c58af9", "#78909c", "#ffb74d", "#4db6ac"]

    private(set) var client: OAuthClient?
    private(set) var screen: Screen = .setup
    private(set) var accounts: [String] = []
    private(set) var calendars: [GCalCalendar] = []
    var selectedCalendarIDs: Set<String> {
        didSet { defaults.set(Array(selectedCalendarIDs), forKey: Self.selectionKey) }
    }
    private var knownCalendarIDs: Set<String> {
        didSet { defaults.set(Array(knownCalendarIDs), forKey: Self.knownKey) }
    }
    private var customCalendars: [CustomCalendar] {
        didSet {
            let data = try? JSONEncoder().encode(customCalendars)
            defaults.set(data, forKey: Self.customKey)
        }
    }
    var hiddenMeetings: HiddenMeetings {
        didSet { updateMeetings() }
    }
    private var syncedMeetings: [Meeting] = []
    private var dismissals = LiveDismissals()
    var meetings: [Meeting] { syncedMeetings.filter { !dismissals.contains($0) } }

    // Keep the complete snapshot so showing a title works immediately, even offline.
    private func updateMeetings() {
        syncedMeetings = hiddenMeetings.visible(cache.meetings)
        dismissals.prune(syncedMeetings, at: .now)
    }

    func dismissLive(_ meeting: Meeting) {
        guard syncedMeetings.contains(meeting), dismissals.dismiss(meeting, at: .now) else { return }
        dim.dimNow()
    }

    func canUndoDismissal(at now: Date) -> Bool {
        syncedMeetings.contains { $0.isLive(at: now) && dismissals.contains($0) }
    }

    func undoDismissal() {
        dismissals.prune(syncedMeetings, at: .now)
        dismissals.undo()
    }

    private(set) var lastUpdated: Date?
    private(set) var isRefreshing = false
    private(set) var isSigningIn = false
    private(set) var isAddingCalendar = false
    var addCalendarError: String?
    var showCalendars = false
    var showSettings = false
    var showScheduler = false
    var meetingPanel: MeetingPanelRequest?
    var chromeProfiles: [ChromeProfile] = []
    private var profileChoices: [String: String] {
        didSet { defaults.set(profileChoices, forKey: "chromeProfileByAccount") }
    }
    var canStartGuard: Bool {
        screen == .meetings && !dim.active && !showSettings && !showScheduler && !isSigningIn && meetingPanel == nil
    }
    var notice: String?
    var errorMessage: String?
    let power: PowerKeeper
    private let dockIcon = DockIcon()
    private let lockMonitor = LockMonitor()
    let dim: DimMode
    private var cache = AgendaCache()
    private var revision = 0
    private var pendingRefresh = false
    private var listUpdated: Date?
    private var listError: String?
    private var listAuthError = false
    private var started = false
    private(set) var needsSignIn = false
    private(set) var verifying = true
    var stale: Bool { errorMessage != nil || verifying }

    private let defaults: UserDefaults
    private let tokens: TokenStore
    private let session: URLSession
    private var sessions: [GoogleAccountSession] = []
    private var refreshLoop: Task<Void, Never>?
    private var signInTask: Task<Void, Never>?
    init(defaults: UserDefaults = .standard, tokens: TokenStore = .default, session: URLSession = GoogleAuth.productionSession) {
        self.defaults = defaults
        profileChoices = defaults.dictionary(forKey: "chromeProfileByAccount") as? [String: String] ?? [:]
        self.tokens = tokens
        self.session = session
        hiddenMeetings = HiddenMeetings(defaults: defaults)
        selectedCalendarIDs = Set(defaults.stringArray(forKey: Self.selectionKey) ?? [])
        knownCalendarIDs = Set(defaults.stringArray(forKey: Self.knownKey) ?? [])
        customCalendars = defaults.data(forKey: Self.customKey).flatMap { try? JSONDecoder().decode([CustomCalendar].self, from: $0) } ?? []
        let keeper = PowerKeeper(defaults: defaults)
        power = keeper
        dim = DimMode(defaults: defaults, power: keeper, lockMonitor: lockMonitor)
    }

    var calendarsByAccount: [(account: String, calendars: [GCalCalendar])] {
        Dictionary(grouping: calendars, by: \.account)
            .map { (account: $0.key, calendars: $0.value.sorted { ($0.summary, $0.id) < ($1.summary, $1.id) }) }
            .sorted { $0.account < $1.account }
    }

    var selectedCalendars: [GCalCalendar] {
        calendars.filter { selectedCalendarIDs.contains($0.id) }
    }

    func availability(in window: DateInterval) throws -> AgendaAvailability {
        try cache.availability(in: window, selected: selectedCalendarIDs, now: .now, hidden: hiddenMeetings)
    }

    // Local denylist for literals pasted into a message, including events that have
    // already ended or are hidden. None of these fields are serialized for the CLI.
    var schedulerRedactions: Set<String> {
        var terms = Set(accounts + hiddenMeetings.titles)
        for calendar in calendars {
            terms.insert(calendar.id)
            terms.insert(calendar.summary)
        }
        for snapshot in cache.snapshots.values {
            for event in snapshot.meetings {
                terms.insert(event.title)
                terms.insert(event.id)
                if let id = event.id.split(separator: "/").last { terms.insert(String(id)) }
                if let uid = event.invitationID?.split(separator: "|").first { terms.insert(String(uid)) }
            }
        }
        return terms
    }

    var statusLine: String? {
        if let notice { return notice }
        if let errorMessage { return errorMessage }
        return nil
    }

    // MARK: Lifecycle

    func start() async {
        guard !started else { return }
        started = true
        power.start()
        dockIcon.start(self)
        lockMonitor.screenChanged = { [weak self] locked in self?.dim.systemLockChanged(locked) }
        lockMonitor.start { [weak self] in self?.notice = "An audio output couldn’t be muted while locked." }
        await lookupClient()
    }

    func lookupClient() async {
        do {
            client = try ClientFile.find()
            errorMessage = nil
        } catch OAuthError.clientFileMissing {
            client = nil
            screen = .setup
            return
        } catch {
            client = nil
            errorMessage = error.localizedDescription
            screen = .setup
            return
        }
        await boot()
    }

    func installClientFile(from url: URL) async {
        do {
            client = try ClientFile.install(from: url)
            errorMessage = nil
            await boot()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func boot() async {
        await loadAccounts()
        guard refreshLoop == nil else { return }
        refreshLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(Self.refreshInterval))
            }
        }
    }

    private func loadAccounts() async {
        let tokens = tokens
        accounts = await Task.detached { tokens.accounts() }.value
        guard let client, !accounts.isEmpty else {
            screen = .signIn
            return
        }
        revision += 1
        if screen != .meetings { cache = AgendaCache.read() }
        cache.retain(accounts: accounts, selected: selectedCalendarIDs, now: .now)
        calendars = cache.calendars
        updateMeetings()
        lastUpdated = cache.lastUpdated
        listUpdated = nil
        verifying = true
        screen = .meetings
        await readSessions(client)
    }

    private func readSessions(_ client: OAuthClient) async {
        let version = revision
        let fetched: [GoogleAccountSession] = await Task.detached { [tokens, accounts, session] in
            accounts.compactMap { account in
                tokens.refreshToken(for: account).map {
                    GoogleAccountSession(account: account, auth: GoogleAuth(client: client, session: session), refreshToken: $0)
                }
            }
        }.value
        guard version == revision else { return }
        sessions = fetched
    }

    func retry() async {
        if let client, accounts.count > sessions.count { await readSessions(client) }
        await refresh(reloadList: true)
    }


    private func loadCalendars() async {
        let version = revision
        var lists = calendars.filter { !$0.isCustom }
        var failures: [String] = []
        var authError = false
        let missing = accounts.filter { account in !sessions.contains { $0.account == account } }
        if !missing.isEmpty {
            failures.append("Keychain access needed for \(Self.joined(missing)).")
            authError = true
        }
        await withTaskGroup(of: (String, Result<[GCalCalendar], Error>).self) { group in
            for session in sessions { group.addTask { await Self.fetchCalendars(session) } }
            for await (account, outcome) in group {
                switch outcome {
                case .success(let list):
                    lists.removeAll { $0.account == account }
                    lists += list
                case .failure(let error):
                    authError = authError || Self.isAuthFailure(error)
                    failures.append("\(account) · \(error.localizedDescription)")
                }
            }
        }
        guard version == revision else { return }
        listError = failures.first
        listAuthError = authError
        listUpdated = failures.isEmpty ? .now : nil
        let listed = Set(lists.map(\.id))
        lists += customCalendars
            .filter { !listed.contains($0.id) && accounts.contains($0.account) }
            .map { GCalCalendar(id: $0.id, account: $0.account, summary: $0.summary, backgroundColor: $0.color, isPrimary: false, isSelectedInGoogle: true, isCustom: true) }
        calendars = lists.sorted { ($0.account, $0.summary, $0.id) < ($1.account, $1.summary, $1.id) }
        reconcileSelections()
    }

    func addCalendar(from input: String, account: String) async {
        guard let id = CalendarReference.calendarID(from: input) else {
            addCalendarError = "That doesn't look like a calendar ID or a Google Calendar link."
            return
        }
        if calendars.contains(where: { $0.id == id }) {
            setSelection(selectedCalendarIDs.union([id]))
            addCalendarError = nil
            return
        }
        guard !sessions.isEmpty else {
            addCalendarError = "Sign in to a Google account first."
            return
        }
        isAddingCalendar = true
        defer { isAddingCalendar = false }
        addCalendarError = nil
        let order = accounts.filter { $0 == account } + accounts.filter { $0 != account }
        for candidate in order {
            guard let session = sessions.first(where: { $0.account == candidate }) else { continue }
            do {
                let info = try await session.calendar(id: id)
                guard accounts.contains(candidate) else { return }
                let summary = (info.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                customCalendars.append(CustomCalendar(
                    id: id,
                    account: candidate,
                    summary: summary.isEmpty ? id : summary,
                    color: Self.palette[customCalendars.count % Self.palette.count]
                ))
                selectedCalendarIDs.insert(id)
                await refresh(reloadList: true)
                return
            } catch OAuthError.api(403, _), OAuthError.api(404, _) {
                continue
            } catch {
                addCalendarError = error.localizedDescription
                return
            }
        }
        addCalendarError = "No access to “\(id)” with the signed-in accounts. It must be shared with one of them."
    }

    func removeCustomCalendar(_ id: String) {
        customCalendars.removeAll { $0.id == id }
        calendars.removeAll { $0.isCustom && $0.id == id }
        setSelection(selectedCalendarIDs.subtracting([id]))
    }

    private static func fetchCalendars(_ session: GoogleAccountSession) async -> (String, Result<[GCalCalendar], Error>) {
        do {
            return (session.account, .success(try await session.calendars()))
        } catch {
            return (session.account, .failure(error))
        }
    }

    private static func isAuthFailure(_ error: Error) -> Bool {
        (error as? OAuthError)?.isAuthFailure ?? false
    }

    private static func joined(_ accounts: [String]) -> String {
        accounts.formatted(.list(type: .and))
    }

    func signOut(_ removed: [String], reason: String? = nil) {
        revision += 1
        for account in removed { profileChoices[account] = nil }
        for account in removed { tokens.removeRefreshToken(for: account) }
        accounts.removeAll { removed.contains($0) }
        calendars.removeAll { removed.contains($0.account) }
        sessions.removeAll { removed.contains($0.account) }
        customCalendars.removeAll { removed.contains($0.account) }
        selectedCalendarIDs = selectedCalendarIDs.intersection(Set(calendars.map(\.id)))
        publish()
        if !accounts.isEmpty { Task { await refresh(reloadList: true) } }
        if let reason { notice = reason }
        if accounts.isEmpty {
            dim.leave()
            syncedMeetings = []
            lastUpdated = nil
            screen = .signIn
        }
    }

    func signIn(forRepliesTo expected: String? = nil) {
        guard let client, signInTask == nil else { return }
        notice = nil
        errorMessage = nil
        let tokens = tokens
        let session = session
        signInTask = Task {
            self.isSigningIn = true
            defer {
                self.isSigningIn = false
                self.signInTask = nil
            }
            let auth = GoogleAuth(client: client, session: session, replyAccount: expected)
            do {
                let refreshToken = try await SignInFlow(auth: auth).run { url in
                    Task { @MainActor in
                        if let expected, let profile = self.chromeProfile(for: expected),
                           self.launchChrome(url, profile: profile) { return }
                        NSWorkspace.shared.open(url)
                    }
                }
                let probe = GoogleAccountSession(account: "", auth: auth, refreshToken: refreshToken)
                let account = try await probe.calendars().first { $0.isPrimary }?.id ?? "account-\(UUID().uuidString.prefix(8))"
                if let expected {
                    guard account == expected, self.accounts.contains(account) else { throw InvitationError.wrongAccount }
                    guard try await probe.canRespond() else { throw InvitationError.permission }
                }
                try Task.checkCancellation()
                try tokens.setRefreshToken(refreshToken, for: account)
                await self.loadAccounts()
                await self.refresh()
            } catch {
                self.notice = error.localizedDescription
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
    }

    // MARK: Invitation and browser actions

    func reloadProfiles() { chromeProfiles = ChromeProfile.installed() }
    func profileChoice(for account: String) -> String { profileChoices[account] ?? "" }
    func chooseProfile(_ value: String, for account: String) {
        profileChoices[account] = value.isEmpty ? nil : value
    }
    func chromeProfile(for account: String) -> ChromeProfile? {
        ChromeProfile.match(account, among: chromeProfiles, selection: profileChoices[account])
    }

    func currentMeeting(_ meeting: Meeting) -> Meeting? {
        meetings.first { $0.id == meeting.id && $0.start == meeting.start && $0.end == meeting.end &&
            $0.account == meeting.account && $0.title == meeting.title && $0.invitationID == meeting.invitationID }
    }

    func review(_ meeting: Meeting, proposal: RSVP? = nil) {
        guard !dim.active, let current = currentMeeting(meeting) else { return }
        reloadProfiles()
        meetingPanel = MeetingPanelRequest(meeting: current, proposal: proposal, destination: nil)
    }

    func canReply(to meeting: Meeting) async throws -> Bool {
        guard let session = sessions.first(where: { $0.account == meeting.account }),
              meeting.canRespond else { throw InvitationError.unavailable }
        return try await session.canRespond()
    }

    func respond(to meeting: Meeting, with response: RSVP) async throws {
        guard !dim.active, !isSigningIn, meeting.end > .now, let current = currentMeeting(meeting),
              current.access?.replyAddress == meeting.access?.replyAddress, current.response == meeting.response,
              let session = sessions.first(where: { $0.account == meeting.account }) else { throw InvitationError.changed }
        try await session.respond(to: current, with: response)
        // Discard any concurrent refresh started before Google's confirmation.
        revision += 1
        await refresh()
    }

    func open(_ destination: URL, for meeting: Meeting) {
        guard !dim.active, let current = currentMeeting(meeting),
              destination == current.access?.join || destination == current.access?.calendar,
              let url = MeetingLink.accountURL(destination, account: current.account) else {
            notice = "This meeting changed. Refresh the agenda."
            return
        }
        reloadProfiles()
        guard let profile = chromeProfile(for: current.account) else {
            meetingPanel = MeetingPanelRequest(meeting: current, proposal: nil, destination: destination)
            return
        }
        meetingPanel = nil
        if !launchChrome(url, profile: profile) { notice = "Install Google Chrome to open this meeting." }
    }

    private func launchChrome(_ url: URL, profile: ChromeProfile) -> Bool {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--profile-directory=\(profile.id)", "--new-tab", url.absoluteString]
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { [weak self] _, error in
            if error != nil { Task { @MainActor in self?.notice = "Chrome couldn’t open the selected profile." } }
        }
        return true
    }

    // MARK: Selections

    private func reconcileSelections() {
        let ids = Set(calendars.map(\.id))
        let newcomers = ids.subtracting(knownCalendarIDs)
        var selection = listError == nil ? selectedCalendarIDs.intersection(ids) : selectedCalendarIDs
        if !newcomers.isEmpty {
            selection.formUnion(calendars.filter { newcomers.contains($0.id) && $0.isSelectedInGoogle }.map(\.id))
            if selection.isEmpty, knownCalendarIDs.isEmpty { selection = ids }
        }
        knownCalendarIDs = listError == nil ? ids : knownCalendarIDs.union(ids)
        selectedCalendarIDs = selection
    }

    // MARK: Meetings

    func setSelection(_ ids: Set<String>) {
        guard selectedCalendarIDs != ids else { return }
        selectedCalendarIDs = ids
        revision += 1
        verifying = true
        publish()
        Task { await refresh() }
    }

    private func publish() {
        cache.calendars = calendars
        cache.retain(accounts: accounts, selected: selectedCalendarIDs, now: .now)
        updateMeetings()
        lastUpdated = cache.lastUpdated
        do { try cache.save() }
        catch { notice = "Couldn’t save the offline schedule." }
    }

    func refresh(reloadList: Bool = false) async {
        guard screen == .meetings else { return }
        if reloadList { listUpdated = nil }
        if isRefreshing {
            pendingRefresh = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            pendingRefresh = false
            if listUpdated.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
                await loadCalendars()
            }
            guard screen == .meetings else { return }
            let version = revision
            let now = Date()
            let through = AgendaWeek.end(from: now)
            let result = await MeetingLoader.load(
                sessions: sessions, calendars: calendars, selected: selectedCalendarIDs,
                from: now, to: through
            )
            guard version == revision else { continue }
            cache.apply(result, at: now, through: through)
            needsSignIn = listAuthError || result.errors.contains(where: \.isAuthFailure)
            errorMessage = listError ?? result.errors.first?.message
            verifying = false
            publish()
        } while pendingRefresh
    }
}
