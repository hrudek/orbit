import SwiftUI

/// The chat behind home's prompt field: answers with the data they used, follow-ups, "Make this a mini-app",
/// and confirmation cards for deleting. The mini-app builder opens on top, so cancelling it returns here.
struct ChatSheet<Builder: View>: View {
    @Bindable var session: ChatSession
    let provider: AIProviderKind
    /// The builder sheet, opened by an explicit build request or "Make this a mini-app".
    @Binding var composer: MiniAppComposer?
    let openDataAccess: () -> Void
    /// Home in the Duo's system bar, as in the windows.
    var home: (() -> Void)?
    @ViewBuilder let builder: (MiniAppComposer) -> Builder
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    /// The end of the conversation is in view: new replies scroll in. Scrolled up to read, a "New reply" button
    /// appears instead.
    @State private var followsEnd = true
    @State private var hasUnseenReply = false
    private let keyboard = KeyboardState.shared

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if session.messages.isEmpty {
                            ChatIntro(provider: provider)
                        }
                        ForEach(session.messages) { message in
                            ChatMessageRow(message: message, session: session, openDataAccess: openDataAccess)
                                .id(message.id)
                        }
                        if case .working(let progress) = session.phase {
                            ChatWorking(progress: progress)
                                .id("working")
                        }
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height - geometry.visibleRect.maxY < 80
                } action: { _, atEnd in
                    followsEnd = atEnd
                    if atEnd { hasUnseenReply = false }
                }
                .onChange(of: session.messages.count) {
                    guard let last = session.messages.last else { return }
                    if followsEnd || last.role == .user {
                        scroll(proxy, to: last.id)
                    } else {
                        hasUnseenReply = true
                    }
                }
                .onChange(of: session.phase) {
                    if session.isWorking, followsEnd {
                        scroll(proxy, to: "working")
                    }
                }
                .overlay(alignment: .bottom) {
                    if hasUnseenReply, let last = session.messages.last?.id {
                        Button {
                            hasUnseenReply = false
                            scroll(proxy, to: last)
                        } label: {
                            Label("New reply", systemImage: "arrow.down")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(theme.primary)
                                .padding(.horizontal, OrbitSpacing.s)
                                .frame(height: OrbitSpacing.smallControl)
                                .orbitSurface(.panel, in: Capsule())
                                .orbitHitTarget()
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, OrbitSpacing.xs)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Orbit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if hasSystemColumn {
                    SheetHomeItems(home: home, keyboardVisible: keyboard.isVisible)
                }
            }
        }
        .presentationBackground {
            Rectangle().fill(.regularMaterial).overlay(theme.windowFill)
        }
        .onDisappear { session.cancel() }
        .sheet(item: $composer) { builder($0) }
    }

    /// Scrolls smoothly, or jumps with Reduce Motion.
    private func scroll(_ proxy: ScrollViewProxy, to id: some Hashable) {
        if reduceMotion {
            proxy.scrollTo(id, anchor: .bottom)
        } else {
            withAnimation(.smooth(duration: OrbitMotion.standard)) { proxy.scrollTo(id, anchor: .bottom) }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask a follow-up", text: $session.input, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { session.sendInput() }
                .foregroundStyle(theme.primary)
                .padding(.vertical, 8)
            if session.isWorking {
                Button {
                    session.cancel()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                        .background(theme.accent, in: Circle())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop")
            } else {
                Button {
                    session.sendInput()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                        .background(session.canSend ? theme.accent : theme.tertiary, in: Circle())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!session.canSend)
                .accessibilityLabel("Send")
            }
        }
        .padding(.leading, OrbitSpacing.m)
        .padding(.trailing, OrbitSpacing.xxs)
        .orbitSurface(.field, radius: 24)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

/// Shown before the first question.
private struct ChatIntro: View {
    let provider: AIProviderKind
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Ask about your day", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(theme.primary)
            Text(provider == .appleIntelligence
                 ? "Apple Intelligence answers on this iPhone from your data. Nothing leaves the device."
                 : "\(provider.title) answers from the data Orbit reads on this iPhone. Only the values a question needs are sent.")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
            Text("Say “build an app …” to make one, or “delete …” to remove one.")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
        .padding(.vertical, 8)
    }
}

private struct ChatMessageRow: View {
    let message: ChatSession.Message
    let session: ChatSession
    let openDataAccess: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: theme.messageRadius, style: .continuous))
                    .textSelection(.enabled)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                answer
                if !message.sources.isEmpty {
                    Label("Used: \(message.sources.joined(separator: ", "))", systemImage: "iphone")
                        .font(.caption2)
                        .foregroundStyle(theme.secondary)
                        .labelStyle(SourceLabelStyle())
                }
                if !message.missingAccess.isEmpty {
                    Button("Open Data Access", systemImage: "hand.raised.fill", action: openDataAccess)
                        .font(.footnote)
                        .buttonStyle(.bordered)
                }
                card
                if message.failed, let question {
                    Button("Edit question", systemImage: "pencil") { session.input = question }
                        .font(.caption)
                        .buttonStyle(.borderless)
                        .foregroundStyle(theme.accent)
                        .accessibilityHint("Puts the question back in the field without sending it")
                }
                if message.canBecomeMiniApp {
                    Button("Make this an app", systemImage: "sparkles") { session.makeMiniApp(from: message) }
                        .font(.caption)
                        .buttonStyle(.borderless)
                        .foregroundStyle(theme.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The question this answer replies to: the last message the person sent before it.
    private var question: String? {
        guard let index = session.messages.firstIndex(where: { $0.id == message.id }) else { return nil }
        return session.messages[..<index].last { $0.role == .user }?.text
    }

    private var answer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if message.failed {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Text(message.text)
                .font(.body)
                .foregroundStyle(theme.primary)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .orbitSurface(.row, radius: theme.messageRadius)
        .padding(.trailing, 32)
    }

    @ViewBuilder private var card: some View {
        switch message.card {
        case .confirmDelete(let app):
            CardButtons {
                Button("Delete", role: .destructive) { session.confirmDelete(in: message) }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .accessibilityLabel("Delete \(app.name)")
            } cancel: { cancel }
        case .confirmDeleteShortcut(let shortcut):
            CardButtons {
                Button("Delete", role: .destructive) { session.confirmDelete(in: message) }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .accessibilityLabel("Delete the shortcut \(shortcut.name)")
            } cancel: { cancel }
        case .choose(_, let apps):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(apps) { app in
                    Button(app.name) { session.choose(app, in: message) }
                        .buttonStyle(.bordered)
                }
                Button("Cancel", role: .cancel) { session.cancelCard(in: message) }
                    .buttonStyle(.borderless)
            }
        case .confirmExecutor(let confirmation):
            CardButtons {
                Button("Run \(confirmation.tool)") { session.confirmExecutor(in: message) }
                    .buttonStyle(.borderedProminent)
            } cancel: { cancel }
        case .chooseAppIcon(_, let apps):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(apps.enumerated()), id: \.element.trackId) { index, app in
                    Button { session.chooseAppIcon(app, in: message) } label: {
                        AppStoreResultRow(letter: AppStoreIcon.letter(index), app: app)
                    }
                    .buttonStyle(.bordered)
                }
                Button("Cancel", role: .cancel) { session.cancelCard(in: message) }
                    .buttonStyle(.borderless)
            }
        case .offerRestore:
            CardButtons {
                Button("Restore") { session.restoreOffered(in: message) }
                    .buttonStyle(.borderedProminent)
                Button("Build new") { session.buildOffered(in: message) }
                    .buttonStyle(.bordered)
            }
        case .confirmFallback(let shortcut, _):
            CardButtons {
                Button("Add shortcut “\(shortcut.name)”") { session.confirmFallback(in: message) }
                    .buttonStyle(.borderedProminent)
            } cancel: { cancel }
        case nil:
            EmptyView()
        }
    }

    private var cancel: some View {
        Button("Cancel", role: .cancel) { session.cancelCard(in: message) }
            .buttonStyle(.bordered)
    }
}

/// A confirmation card's buttons: side by side, stacked when a long action name doesn't fit.
private struct CardButtons<Primary: View, Cancel: View>: View {
    let primary: Primary
    let cancel: Cancel

    init(@ViewBuilder primary: () -> Primary, @ViewBuilder cancel: () -> Cancel) {
        self.primary = primary()
        self.cancel = cancel()
    }

    var body: some View {
        // Large bordered buttons are at least 44 pt tall, so each one is a full tap target.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { primary; cancel }
            VStack(alignment: .leading, spacing: OrbitSpacing.xs) { primary; cancel }
        }
        .controlSize(.large)
    }
}

extension CardButtons where Cancel == EmptyView {
    init(@ViewBuilder primary: () -> Primary) {
        self.init(primary: primary) { EmptyView() }
    }
}

private struct SourceLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

/// "Thinking …" or "Reading Steps today …" while the model works.
private struct ChatWorking: View {
    let progress: ChatProgress
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(text)
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
        .padding(.vertical, 4)
    }

    private var text: String {
        switch progress {
        case .thinking: "Thinking …"
        case .reading(let labels) where labels.isEmpty: "Reading your data …"
        case .reading(let labels):
            "Reading \(labels.prefix(2).joined(separator: ", "))\(labels.count > 2 ? " and more" : "") …"
        case .searchingExecutor: "Searching Executor …"
        case .callingExecutor(let tool): "Calling \(tool) …"
        case .confirming: "Waiting for your confirmation …"
        }
    }
}
