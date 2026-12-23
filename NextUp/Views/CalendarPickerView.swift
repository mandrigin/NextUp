import SwiftUI

struct CalendarPickerView: View {
    @Environment(AppModel.self) private var model
    @State private var newCalendarInput = ""
    @State private var newCalendarAccount = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Calendars").font(.headline)
                Spacer()
                Button("All") { model.setSelection(Set(model.calendars.map(\.id))) }
                Button("None") { model.setSelection([]) }
            }
            .padding(16)

            addCalendarRow
            Divider()

            List {
                ForEach(model.calendarsByAccount, id: \.account) { group in
                    Section {
                        ChromeProfilePicker(account: group.account)
                        ForEach(group.calendars) { calendar in
                            HStack(spacing: 10) {
                                Toggle(isOn: Binding(
                                    get: { model.selectedCalendarIDs.contains(calendar.id) },
                                    set: { on in
                                        if on {
                                            model.setSelection(model.selectedCalendarIDs.union([calendar.id]))
                                    } else {
                                            model.setSelection(model.selectedCalendarIDs.subtracting([calendar.id]))
                                        }
                                    }
                                )) {
                                    HStack(spacing: 10) {
                                        Circle().fill(Color(hex: calendar.backgroundColor)).frame(width: 12, height: 12)
                                        Text(calendar.summary)
                                        if calendar.isPrimary {
                                            Text("primary").font(.caption).foregroundStyle(.secondary)
                                        }
                                        if calendar.isCustom {
                                            Text("added by ID").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .toggleStyle(.checkbox)
                                Spacer()
                                if calendar.isCustom {
                                    Button { model.removeCustomCalendar(calendar.id) } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Remove this calendar")
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(group.account).textCase(nil)
                            Spacer()
                            Button("Sign out") { model.signOut([group.account]) }
                                .controlSize(.small)
                        }
                    }
                }
            }
            .listStyle(.inset)

            Divider()

            HStack {
                Button { model.signIn() } label: {
                    Label("Add another account", systemImage: "person.badge.plus")
                }
                Spacer()
                if model.isSigningIn {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { model.cancelSignIn() }
                }
            }
            .padding(16)
        }
        .frame(width: 500, height: 560)
        .onAppear { model.reloadProfiles() }
    }

    private var addCalendarRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle").foregroundStyle(.secondary)
                TextField("Calendar ID or Google Calendar link", text: $newCalendarInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add") { add() }
                    .disabled(newCalendarInput.trimmingCharacters(in: .whitespaces).isEmpty || model.isAddingCalendar)
            }
            HStack(spacing: 10) {
                Text("Shared with").foregroundStyle(.secondary)
                Picker("Account", selection: $newCalendarAccount) {
                    Text("any signed-in account").tag("")
                    ForEach(model.accounts, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 280)
                if model.isAddingCalendar {
                    ProgressView().controlSize(.small)
                }
            }
            if let error = model.addCalendarError {
                Text(error).foregroundStyle(.orange).lineLimit(2)
            } else {
                Text("For calendars shared with you that aren't in your Google list. Everything else is listed below already.")
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func add() {
        let input = newCalendarInput
        let account = newCalendarAccount
        Task {
            await model.addCalendar(from: input, account: account)
            if model.addCalendarError == nil { newCalendarInput = "" }
        }
    }
}
