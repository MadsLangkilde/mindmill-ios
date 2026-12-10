import MindmillCore
import SwiftUI

/// Creates, edits or duplicates a factory with `factory.config.get/save`: what it takes, how it builds, when it asks,
/// how it delivers and how long it runs. Problems from the Mac show at the top.
struct FactoryEditorView: View {
    @Environment(AppModel.self) private var app
    let id: String?
    let duplicate: Bool

    var body: some View {
        Loading(key: "\(id ?? "")#\(duplicate)") {
            FactoryConfig.parse(try await app.call("factory.config.get", jsonOf(("id", id))))
        } content: { cfg, _ in
            FactoryEditorForm(config: cfg, duplicate: duplicate, currentScope: app.currentScope)
        }
        .navigationTitle(id == nil ? "New factory" : duplicate ? "Duplicate factory" : "Edit factory")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FactoryEditorForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigate) private var navigate
    let config: FactoryConfig
    let duplicate: Bool
    @State private var draft: FactoryDraft
    @State private var macProblems: [String]
    @State private var saveError: String?
    @State private var showLocal = false
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var hoursText: String
    @State private var openWording: Set<String> = []

    init(config: FactoryConfig, duplicate: Bool, currentScope: String?) {
        self.config = config
        self.duplicate = duplicate
        var d = config.draft
        if duplicate {
            d = d.duplicate("\(d.name) (copy)")
        } else if d.id == nil, d.scopes.isEmpty, let s = currentScope {
            d = d.withScopes([s])
        }
        _draft = State(initialValue: d)
        _macProblems = State(initialValue: config.problems)
        _hoursText = State(initialValue: Self.format(d.hours))
    }

    private var options: FactoryOptions { config.options }
    private var asking: Bool { draft.questions != "never" }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    if let status = config.status, !duplicate {
                        Text("Status: " + factoryStatusTitle(status) + (config.running ? ". Changes apply to new work items." : ""))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !macProblems.isEmpty { WorkProblems(title: "Before it can start:", problems: macProblems) }
                    let local = draft.localProblems(options.checkpoints)
                    if showLocal && !local.isEmpty { WorkProblems(problems: local) }
                    if let saveError { Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou) }
                    TextField("Name", text: Binding(get: { draft.name }, set: { draft = draft.withName($0) }))
                        .font(.headline)
                }
                .id("top")

                workItTakes
                howItBuilds
                whenItAsks
                Section("When the code is done") {
                    let current = draft.delivery(options.delivery)
                    ForEach(options.delivery) { o in
                        Button { draft = draft.withDelivery(o) } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: o == current ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(o == current ? Brand.accent : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(o.title).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                                    if !o.summary.isEmpty {
                                        Text(o.summary).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(o == current ? [.isButton, .isSelected] : .isButton)
                    }
                }
                howLong

                Section {
                    Button {
                        Task { await save(); if saveError != nil || showLocalProblems { withAnimation { proxy.scrollTo("top", anchor: .top) } } }
                    } label: {
                        HStack {
                            if saving { ProgressView() }
                            Text(saving ? "Saving…" : draft.id == nil ? "Create factory" : "Save")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if let id = draft.id, !duplicate {
                    Section {
                        Button { navigate(.factoryEditor(id: id, duplicate: true)) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.id == nil ? "Create" : "Save") {
                        Task { await save(); if saveError != nil || showLocalProblems { withAnimation { proxy.scrollTo("top", anchor: .top) } } }
                    }
                    .disabled(saving)
                }
            }
        }
        .confirmationDialog("Delete \(draft.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let id = draft.id else { return }
                Task { if await deleteFactory(app, id: id, name: draft.name) { dismiss() } }
            }
        } message: {
            Text(factoryDeleteMessage)
        }
    }

    private var showLocalProblems: Bool { showLocal && !draft.localProblems(options.checkpoints).isEmpty }

    // MARK: Sections

    private var workItTakes: some View {
        Section("Work it takes") {
            let scopes = options.scopes.isEmpty ? app.scopes.map { ($0.id, Scopes.label($0)) } : options.scopes.map { ($0.id, $0.title) }
            VStack(alignment: .leading, spacing: 6) {
                Text("Projects").font(.subheadline).foregroundStyle(showLocal && draft.scopes.isEmpty ? Brand.needsYou : .secondary)
                if scopes.isEmpty { Text("The Mac sent no projects with a tracker.").font(.caption).foregroundStyle(.secondary) }
                FlowLayout {
                    ForEach(scopes, id: \.0) { sid, title in
                        WorkPickChip(title: title, on: draft.scopes.contains(sid)) {
                            draft = draft.withScopes(draft.scopes.contains(sid) ? draft.scopes.filter { $0 != sid } : draft.scopes + [sid])
                        }
                    }
                }
            }
            .padding(.vertical, 2)
            Toggle("Assigned to me", isOn: flag("assignedToMe", draft.assignedToMe))
            WorkToggle(title: "Unassigned too", detail: "It assigns them to you first.", isOn: flag("unassigned", draft.unassigned))
            Toggle("PBIs", isOn: flag("pbis", draft.pbis))
            Toggle("Bugs", isOn: flag("bugs", draft.bugs))
            WorkChoice(label: "Sprint", selection: draft.sprint, choices: pairs(options.sprint)) { draft = draft.setChoice("sprint", $0) }
            Toggle("Also my started items no session works on", isOn: flag("resumeStarted", draft.resumeStarted))
            WorkChoice(label: "New work items it finds", selection: draft.newWorkItems, choices: pairs(options.newWorkItems)) {
                draft = draft.setChoice("newWorkItems", $0)
            }
        }
    }

    private var strategies: [(id: String, title: String)] { [("", "One session, no strategy")] + pairs(options.strategies) }

    @ViewBuilder private var howItBuilds: some View {
        Section {
            WorkChoice(label: "Default strategy", selection: draft.defaultStrategy, choices: strategies) { draft = draft.setChoice("defaultStrategy", $0) }
            if options.strategies.isEmpty {
                Text("The Mac sent no strategies; the default runs one session.").font(.caption).foregroundStyle(.secondary)
            }
            WorkChoice(label: "Work items at once", selection: String(draft.maxParallel), choices: options.maxParallel.map { (String($0), String($0)) }) {
                draft = draft.withMaxParallel(Int($0) ?? draft.maxParallel)
            }
        } header: {
            Text("How it builds")
        }
        Section {
            let rules = draft.strategyRules
            if rules.isEmpty { ListEmptyState(text: "None: every item gets the default.", systemImage: "arrow.triangle.branch") }
            ForEach(Array(rules.enumerated()), id: \.offset) { i, r in ruleRow(r, index: i, rules: rules) }
            Button { draft = draft.withStrategyRules(rules + [.new()]) } label: { Label("Add an exception", systemImage: "plus") }
        } header: {
            Text("Exceptions (first match wins)")
        }
    }

    private func ruleRow(_ r: FactoryDraft.StrategyRule, index i: Int, rules: [FactoryDraft.StrategyRule]) -> some View {
        func set(_ nr: FactoryDraft.StrategyRule) { var l = rules; l[i] = nr; draft = draft.withStrategyRules(l) }
        func move(_ by: Int) { var l = rules; let x = l.remove(at: i); l.insert(x, at: i + by); draft = draft.withStrategyRules(l) }
        let needsValue = options.strategyMatch.first { $0.id == r.match }?.needsValue ?? r.needsValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text("Exception \(i + 1)").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Button { move(-1) } label: { Image(systemName: "arrow.up") }.disabled(i == 0).accessibilityLabel("Move up")
                Button { move(1) } label: { Image(systemName: "arrow.down") }.disabled(i == rules.count - 1).accessibilityLabel("Move down")
                Button(role: .destructive) { draft = draft.withStrategyRules(rules.enumerated().filter { $0.offset != i }.map(\.element)) } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Remove exception")
            }
            .buttonStyle(.borderless)
            WorkChoice(label: "When", selection: r.match, choices: pairs(options.strategyMatch)) { set(r.with(match: $0)) }
            if needsValue {
                TextField(r.match == "tag" ? "Tag" : "Words in the title", text: Binding(get: { r.value }, set: { set(r.with(value: $0)) }))
                    .textFieldStyle(.roundedBorder)
                if showLocal && r.value.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Needs a value.").font(.caption).foregroundStyle(Brand.needsYou)
                }
            }
            WorkChoice(label: "Use", selection: r.strategy, choices: strategies) { set(r.with(strategy: $0)) }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var whenItAsks: some View {
        Section("When it asks you") {
            WorkChoice(label: "Questions", selection: draft.questions, choices: pairs(options.questions)) { draft = draft.setChoice("questions", $0) }
            if draft.questions == "whenUnsure" { wording("unsure", "When it's unsure") }
            ForEach(draft.askableCheckpoints(options.checkpoints)) { cp in
                WorkToggle(title: cp.title, detail: cp.detail, isOn: Binding(get: { draft.checkpoints.contains(cp.id) }, set: { draft = draft.withCheckpoint(cp.id, $0) }))
                    .disabled(!asking)
                if asking && draft.checkpoints.contains(cp.id) { wording(cp.id, cp.title) }
            }
        }
        Section {
            let asks = draft.customAsks
            if asks.isEmpty { ListEmptyState(text: "None yet.", systemImage: "hand.raised") }
            ForEach(Array(asks.enumerated()), id: \.offset) { i, a in customAskRow(a, index: i, asks: asks) }
            Button { draft = draft.withCustomAsks(asks + [.new("")]) } label: { Label("Add a moment to ask", systemImage: "plus") }
                .disabled(!asking)
        } header: {
            Text("Your own moments to ask")
        }
    }

    @ViewBuilder private func wording(_ id: String, _ title: String) -> some View {
        let current = draft.askTexts[id] ?? ""
        let open = openWording.contains(id)
        Button {
            if open { openWording.remove(id) } else { openWording.insert(id) }
        } label: {
            Text(open ? "Hide wording" : current.isEmpty ? "Change what it's told" : "Wording changed: edit").font(.subheadline)
        }
        if open {
            VStack(alignment: .leading, spacing: 4) {
                Text("What the session is told (\(title))").font(.caption).foregroundStyle(.secondary)
                TextField("Leave empty for the default.", text: Binding(get: { draft.askTexts[id] ?? "" }, set: { draft = draft.withAskText(id, $0) }), axis: .vertical)
                    .lineLimit(2...8)
            }
        }
    }

    private func customAskRow(_ a: FactoryDraft.CustomAsk, index i: Int, asks: [FactoryDraft.CustomAsk]) -> some View {
        func set(_ na: FactoryDraft.CustomAsk) { var l = asks; l[i] = na; draft = draft.withCustomAsks(l) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                TextField("When to ask", text: Binding(get: { a.title }, set: { set(a.with(title: $0)) }), axis: .vertical)
                    .lineLimit(1...4)
                Button(role: .destructive) { draft = draft.withCustomAsks(asks.enumerated().filter { $0.offset != i }.map(\.element)) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove")
            }
            if showLocal && a.title.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Needs a title.").font(.caption).foregroundStyle(Brand.needsYou)
            }
            TextField("More for the session (optional)", text: Binding(get: { a.instruction }, set: { set(a.with(instruction: $0)) }), axis: .vertical)
                .lineLimit(1...6)
                .font(.subheadline)
            Toggle("On", isOn: Binding(get: { a.on }, set: { set(a.with(on: $0)) }))
        }
        .disabled(!asking)
        .padding(.vertical, 4)
    }

    @ViewBuilder private var howLong: some View {
        Section("How long it runs") {
            WorkChoice(label: "Runs", selection: draft.duration, choices: pairs(options.duration)) {
                draft = draft.setChoice("duration", $0)
                if $0 == "until", draft.until == nil { draft = draft.withUntil(Self.next(hour: 6, minute: 0)) }
            }
            switch draft.duration {
            case "hours":
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Hours", text: $hoursText)
                        .keyboardType(.decimalPad)
                        .onChange(of: hoursText) { _, v in
                            if let h = Double(v.replacingOccurrences(of: ",", with: ".")) { draft = draft.withHours(h) }
                        }
                    if (Double(hoursText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0 {
                        Text("The number of hours must be more than 0.").font(.caption).foregroundStyle(Brand.needsYou)
                    }
                }
            case "until":
                DatePicker("Until", selection: Binding(get: { draft.until ?? Self.next(hour: 6, minute: 0) }, set: { t in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: t)
                    draft = draft.withUntil(Self.next(hour: c.hour ?? 6, minute: c.minute ?? 0))
                }), displayedComponents: .hourAndMinute)
                if let u = draft.until {
                    Text("Stops \(u.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            default:
                EmptyView()
            }
        }
    }

    // MARK: Helpers

    private func flag(_ key: String, _ value: Bool) -> Binding<Bool> {
        Binding(get: { value }, set: { draft = draft.setBool(key, $0) })
    }

    private func pairs(_ l: [FactoryOption]) -> [(id: String, title: String)] { l.map { ($0.id, $0.title) } }

    private static func format(_ h: Double) -> String { h.rounded() == h ? String(Int(h)) : String(h) }

    /// The next moment the clock shows hour:minute, today or tomorrow.
    private static func next(hour: Int, minute: Int) -> Date {
        let cal = Calendar.current
        let now = Date()
        var at = cal.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        if at <= now { at = cal.date(byAdding: .day, value: 1, to: at) ?? at }
        return at
    }

    private func save() async {
        showLocal = true
        saveError = nil
        guard draft.localProblems(options.checkpoints).isEmpty else { return }
        saving = true
        defer { saving = false }
        do {
            let r = try await app.call("factory.config.save", draft.forSave())
            let name = draft.name.trimmingCharacters(in: .whitespaces)
            app.done(draft.id == nil ? "Created \(name)." : "Saved \(name).")
            if draft.id == nil, let newId = r.text("id") { draft.id = newId }
            app.bumpRefresh()
            dismiss()
        } catch let e as RemoteError where e.code == ErrorCode.badParams {
            macProblems = e.message.split(whereSeparator: \.isNewline).flatMap { line in
                line.replacingOccurrences(of: "([.!?])\\s+", with: "$1\n", options: .regularExpression).split(separator: "\n")
            }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            saveError = "The Mac can't save it like this. Fix what's listed at the top."
        } catch {
            saveError = error.userMessage
        }
    }
}
