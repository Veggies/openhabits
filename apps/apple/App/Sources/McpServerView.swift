import HabitsCore
import SwiftUI

/// Settings › MCP Server: lets AI tools that speak the Model Context
/// Protocol read and update OpenHabits through the server, with an API key
/// per tool. The switch is the server owner's; everyone makes their own
/// keys, which only reach their own data.
struct McpServerView: View {
    @Environment(AppModel.self) private var app
    @State private var settings: Result<McpSettings, Error>?
    @State private var keys: [ApiKey] = []
    @State private var creating = false
    @State private var revoking: ApiKey?
    @State private var problem: String?

    var body: some View {
        Form {
            switch settings {
            case nil:
                ProgressView().frame(maxWidth: .infinity)
            case .failure(let error):
                Section {
                    Text(error.localizedDescription)
                }
            case .success(let s):
                switchSection(s)
                if s.enabled {
                    ConnectionSection(settings: s, homeUrl: app.sync.mcpHomeUrl ?? "")
                    ToolsSection()
                    SetupSection(homeUrl: app.sync.mcpHomeUrl ?? "", remoteUrl: s.remoteUrl, key: nil)
                    keysSection
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("MCP Server")
        .inlineTitle()
        .task { await load() }
        .sheet(isPresented: $creating, onDismiss: { Task { await loadKeys() } }) {
            CreateApiKeyView(homeUrl: app.sync.mcpHomeUrl ?? "",
                remoteUrl: (try? settings?.get())?.remoteUrl)
        }
        .confirmationDialog("Revoke \(revoking?.name ?? "this key")?",
            isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
            titleVisibility: .visible, presenting: revoking
        ) { key in
            Button("Revoke Key", role: .destructive) { Task { await revoke(key) } }
        } message: { _ in
            Text("Anything using this key stops working straight away. Changes it already made stay as they are.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder private func switchSection(_ s: McpSettings) -> some View {
        Section {
            if s.canChange {
                Toggle(isOn: Binding(get: { s.enabled }, set: { on in Task { await setEnabled(on) } })) {
                    Text("Turn on the MCP server")
                    if s.enabled { Text("Running").foregroundStyle(.green) }
                }
            } else {
                LabeledContent("MCP server", value: s.enabled ? "On" : "Off")
            }
        } footer: {
            Text(s.canChange
                ? "Lets AI tools that support the Model Context Protocol, like Gemini CLI, Claude Code and LM Studio, read and update OpenHabits data. Each tool connects with an API key you create. This switch is for the whole server, and a key only reaches the data of the person who made it."
                : s.enabled
                ? "AI tools that support the Model Context Protocol, like Gemini CLI, Claude Code and LM Studio, can connect to your habits with an API key you create below."
                : "Only your server's owner can turn this on. Once it's on, you can make API keys here for AI tools like Gemini CLI or Claude Code.")
        }
    }

    private var keysSection: some View {
        Section {
            ForEach(keys) { key in
                ApiKeyRow(key: key) { revoking = key }
            }
            Button("Create API Key…", systemImage: "plus") { creating = true }
        } header: {
            Text("Your API Keys")
        } footer: {
            Text("A key only works for the MCP server, never for signing in or syncing.")
        }
    }

    private func load() async {
        do {
            let s = try await app.sync.mcpSettings()
            settings = .success(s)
            if s.enabled { await loadKeys() }
        } catch {
            settings = .failure(error)
        }
    }

    private func loadKeys() async {
        do { keys = try await app.sync.apiKeys() } catch { problem = error.localizedDescription }
    }

    private func setEnabled(_ on: Bool) async {
        do {
            let s = try await app.sync.setMcpEnabled(on)
            withAnimation { settings = .success(s) }
            if s.enabled { await loadKeys() }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func revoke(_ key: ApiKey) async {
        do {
            try await app.sync.revokeApiKey(key.id)
            withAnimation { keys.removeAll { $0.id == key.id } }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// The tools an AI tool sees, as the server offers them (mcp_server.dart).
/// Read-only keys only get the ones that don't write.
let mcpToolList: [(name: String, writes: Bool, about: String)] = [
    ("get_summary", false, "Today, streaks and the last few weeks, in one go"),
    ("list_habits", false, "Every habit, with its days and time"),
    ("get_habit_history", false, "One habit's days between two dates"),
    ("list_tasks", false, "Open and finished tasks, with due dates and boxes"),
    ("get_weekly_review", false, "A week's review and your scorecard"),
    ("check_in", true, "Mark a day done, not done, or a day off"),
    ("add_task", true, "Add a task, with a due date or importance"),
    ("update_task", true, "Rename, change the date, finish or reopen a task"),
    ("save_weekly_review", true, "Fill in this week's review"),
]

private struct ConnectionSection: View {
    let settings: McpSettings
    let homeUrl: String

    var body: some View {
        Section {
            CopyRow(label: "Endpoint (home)", value: homeUrl)
            if let remote = settings.remoteUrl {
                CopyRow(label: "Endpoint (remote)", value: remote)
            }
            LabeledContent("Transport", value: "Streamable HTTP")
            LabeledContent("Authentication") {
                Text("Authorization: Bearer <API key>").font(.callout.monospaced())
            }
        } header: {
            Text("Connection")
        } footer: {
            if settings.remoteUrl == nil {
                Text("This only works on your home network. To use it away from home, give your server an address with a normal certificate (a reverse proxy address, on its setup page under Advanced).")
            }
        }
    }
}

private struct ToolsSection: View {
    var body: some View {
        Section {
            ForEach(mcpToolList, id: \.name) { tool in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tool.name).font(.callout.monospaced())
                        Text(tool.about).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    AccessBadge(writes: tool.writes, short: true)
                }
            }
        } header: {
            Text("Tools")
        } footer: {
            Text("A read-only key only sees the Read tools. No tool can delete anything, or create, edit or delete habits.")
        }
    }
}

/// "Read" or "Write", or for a key, "Read only" or "Read and write".
struct AccessBadge: View {
    let writes: Bool
    var short = false

    var body: some View {
        Text(short ? (writes ? "Write" : "Read") : (writes ? "Read and write" : "Read only"))
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(writes ? Color.orange : Color.blue)
            .background((writes ? Color.orange : Color.blue).opacity(0.15), in: .rect(cornerRadius: 4))
    }
}

/// The AI tools there's ready-made setup for.
private enum McpClient: String, CaseIterable, Identifiable {
    case gemini = "Gemini CLI", claudeCode = "Claude Code", lmStudio = "LM Studio", openWebUI = "Open WebUI"
    var id: Self { self }

    /// Where the setup goes, in a sentence.
    var where_: String {
        switch self {
        case .gemini: "Add this to ~/.gemini/settings.json"
        case .claudeCode: "Run this in Terminal"
        case .lmStudio: "Add this to mcp.json (Program › Edit mcp.json)"
        case .openWebUI: "In Admin Settings › External Tools, add a connection with these details"
        }
    }

    func setup(url: String, key: String) -> String {
        switch self {
        case .gemini:
            """
            {
              "mcpServers": {
                "openhabits": {
                  "httpUrl": "\(url)",
                  "headers": { "Authorization": "Bearer \(key)" }
                }
              }
            }
            """
        case .claudeCode:
            "claude mcp add --transport http openhabits \(url) --header \"Authorization: Bearer \(key)\""
        case .lmStudio:
            """
            {
              "mcpServers": {
                "openhabits": {
                  "url": "\(url)",
                  "headers": { "Authorization": "Bearer \(key)" }
                }
              }
            }
            """
        case .openWebUI:
            """
            Type: MCP (Streamable HTTP)
            URL: \(url)
            Auth: Bearer
            Key: \(key)
            """
        }
    }
}

/// Copy-and-paste setup for each AI tool, with [key] filled in when it's
/// known (right after making one) or a placeholder.
private struct SetupSection: View {
    let homeUrl: String
    /// The address away from home, if the server has one AI tools accept.
    let remoteUrl: String?
    let key: String?
    @State private var client = McpClient.gemini
    @State private var away = false
    @State private var copied = false

    var body: some View {
        let url = away ? (remoteUrl ?? homeUrl) : homeUrl
        let text = client.setup(url: url, key: key ?? "<API key>")
        Section {
            Picker("AI tool", selection: $client) {
                ForEach(McpClient.allCases) { Text($0.rawValue).tag($0) }
            }
            if remoteUrl != nil {
                Picker("Connect from", selection: $away) {
                    Text("Home network").tag(false)
                    Text("Away from home").tag(true)
                }
                .pickerStyle(.segmented)
            }
            Text(client.where_ + (key == nil ? ", with one of your API keys in place of <API key>." : "."))
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                copyToClipboard(text)
                copied = true
            }
        } header: {
            Text("Setup")
        }
        .onChange(of: client) { copied = false }
        .onChange(of: away) { copied = false }
    }
}

private struct CopyRow: View {
    let label: String
    let value: String
    @State private var copied = false

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                Text(value).font(.callout.monospaced()).textSelection(.enabled).lineLimit(1)
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    copyToClipboard(value)
                    copied = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
    }
}

private struct ApiKeyRow: View {
    let key: ApiKey
    let revoke: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(key.name).fontWeight(.medium)
                    Text("oh_…\(key.lastFour)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                AccessBadge(writes: key.canWrite)
                Text(details).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Revoke…", role: .destructive, action: revoke)
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
        }
        .padding(.vertical, 2)
    }

    private var details: String {
        let created = date(key.createdAt).map { "Created \($0.formatted(.dateTime.month(.abbreviated).day()))" }
        let used = date(key.lastUsed).map { "Last used \($0.formatted(.relative(presentation: .named)))" }
            ?? "Not used yet"
        let expires = date(key.expiresAt).map { "Expires \($0.formatted(.dateTime.month(.abbreviated).day().year()))" }
            ?? "Never expires"
        return [created, used, expires].compactMap { $0 }.joined(separator: " · ")
    }

    private func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

/// Make an API key: a name, an expiry and the access. Then the key, shown
/// once, with the setup filled in.
private struct CreateApiKeyView: View {
    let homeUrl: String
    let remoteUrl: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var canWrite = false
    @State private var expiry: Int? = nil
    @State private var working = false
    @State private var problem: String?
    @State private var made: (key: String, info: ApiKey)?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                if let made {
                    created(made)
                } else {
                    form
                }
            }
            .formStyle(.grouped)
            .navigationTitle(made == nil ? "Create API Key" : "API Key Created")
            .inlineTitle()
            .toolbar {
                if made == nil {
                    // Kept until the key comes back, so its one-time value
                    // isn't lost.
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.disabled(working)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create Key") { Task { await create() } }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
        .interactiveDismissDisabled(working)
    }

    @ViewBuilder private var form: some View {
        Section {
            HintField("Name, e.g. Gemini CLI", text: $name)
            Picker("Expires", selection: $expiry) {
                Text("Never").tag(Int?.none)
                Text("In 30 days").tag(Int?.some(30))
                Text("In 90 days").tag(Int?.some(90))
                Text("In a year").tag(Int?.some(365))
            }
        }
        Section {
            Picker("Access", selection: $canWrite) {
                accessOption(writes: false,
                    about: "Your habits and their history, plans and identity, tasks, and weekly reviews with the scorecard.")
                    .tag(false)
                accessOption(writes: true,
                    about: "Everything above, plus checking habits in (done, not done or a day off), adding, editing, finishing and reopening tasks, and filling in this week's review.")
                    .tag(true)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Access")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Neither can delete anything, create, edit or delete habits, or change your identity, plans or settings.")
                if let problem { Text(problem).foregroundStyle(.red) }
            }
        }
    }

    private func accessOption(writes: Bool, about: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(writes ? "Read and write" : "Read only")
            Text(about).font(.caption).foregroundStyle(.secondary)
            Text(mcpToolList.filter { writes || !$0.writes }.map(\.name).joined(separator: " "))
                .font(.caption2.monospaced())
                .foregroundStyle(writes ? .orange : .blue)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func created(_ made: (key: String, info: ApiKey)) -> some View {
        Section {
            Label("Copy this key now. You won't be able to see it again. If you lose it, revoke it and create a new one.",
                systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        Section {
            Text(made.key)
                .font(.callout.monospaced())
                .textSelection(.enabled)
            Button(copied ? "Copied" : "Copy Key", systemImage: copied ? "checkmark" : "doc.on.doc") {
                copyToClipboard(made.key)
                copied = true
            }
        } header: {
            Text(made.info.name)
        } footer: {
            HStack(spacing: 6) {
                AccessBadge(writes: made.info.canWrite)
                Text(made.info.expiresAt == nil ? "Never expires" : "Expires in \(expiry ?? 0) days")
            }
        }
        SetupSection(homeUrl: homeUrl, remoteUrl: remoteUrl, key: made.key)
    }

    private func create() async {
        working = true
        defer { working = false }
        do {
            let result = try await app.sync.createApiKey(
                name: name.trimmingCharacters(in: .whitespaces), canWrite: canWrite, expiresInDays: expiry)
            withAnimation { made = result }
        } catch {
            problem = error.localizedDescription
        }
    }
}

func copyToClipboard(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #else
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
}
