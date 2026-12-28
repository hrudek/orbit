import SwiftUI

/// Tells Orbit how to log in to a machine and lets this iPhone's key in.
struct TerminalSetupScreen: View {
    let machine: FleetMachine
    let access: TerminalAccess
    let saved: TerminalMachine?
    let done: (TerminalMachine) -> Void
    @State private var address = ""
    @State private var port = ""
    @State private var user = ""
    @State private var publicKey: String?
    @State private var keyFailed = false
    @State private var copied = false
    @State private var asksPassword = false
    @State private var password = ""
    @State private var installing: Task<Void, Never>?
    @State private var failure: TerminalProblem?
    @State private var question: Question?
    @State private var forgetsKey = false
    @FocusState private var focus: Field?
    @Environment(\.orbitTheme) private var theme

    private enum Field { case address, port, user, password }

    private struct Question {
        let key: SSHHostKey
        let answer: CheckedContinuation<Bool, Never>
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OrbitSpacing.l) {
                if let question {
                    FingerprintCard(address: address, key: question.key) { answer($0) }
                } else {
                    login
                    keyPanel
                    if !asksPassword {
                        Button { if let connection { save(connection) } } label: { Text("Connect").frame(maxWidth: .infinity) }
                            .orbitProminent()
                            .controlSize(.large)
                            .disabled(connection == nil)
                    }
                }
            }
            .frame(maxWidth: 560)
            .padding(OrbitSpacing.m)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: fill)
        .onDisappear {
            installing?.cancel()
            answer(false)
        }
        .confirmationDialog("Forget the old key?", isPresented: $forgetsKey, titleVisibility: .visible) {
            Button("Forget old key", role: .destructive) {
                access.hostKeys.forget(address: address, port: Int(port) ?? 22)
                failure = nil
            }
        } message: {
            Text("Only do this if you know why the machine has a new key. Orbit then asks you about the new fingerprint.")
        }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            VStack(spacing: 0) {
                field("Address", text: $address, prompt: "Name or IP address", field: .address)
                Divider().padding(.leading, OrbitSpacing.m)
                field("Port", text: $port, prompt: "22", field: .port).keyboardType(.numberPad)
                Divider().padding(.leading, OrbitSpacing.m)
                field("User", text: $user, prompt: "Your login on the machine", field: .user)
            }
            .orbitPanel(radius: theme.panelRadius)
            Text("With Tailscale, the machine’s name is enough.")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
                .padding(.horizontal, OrbitSpacing.m)
        }
    }

    private func field(_ title: String, text: Binding<String>, prompt: String, field: Field) -> some View {
        LabeledContent {
            TextField(title, text: text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: field)
        } label: {
            Text(title).foregroundStyle(theme.primary)
        }
        .padding(.horizontal, OrbitSpacing.m)
        .frame(minHeight: 50)
        .contentShape(.rect)
        .onTapGesture { focus = field }
    }

    private var keyPanel: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.s) {
            Label("Let this iPhone in", systemImage: "key.horizontal")
                .font(.headline)
                .foregroundStyle(theme.primary)
            Text("Orbit logs in with a key that stays on this iPhone. Add its public line to ~/.ssh/authorized_keys on the machine, once.")
                .font(.subheadline)
                .foregroundStyle(theme.secondary)
            if let publicKey {
                Text(publicKey)
                    .font(.caption.monospaced())
                    .foregroundStyle(theme.primary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityLabel("Public key")
                Button {
                    UIPasteboard.general.string = publicKey
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy public key", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .sensoryFeedback(.success, trigger: copied) { _, new in new }
            } else if keyFailed {
                OrbitNote(text: "The key in this iPhone’s Keychain cannot be read. Unlock the iPhone and open this page again.")
            }
            Divider()
            if let failure {
                OrbitNote(text: "\(failure.title). \(failure.advice)")
                if failure.step == .forgetKey {
                    Button("Forget old key…", role: .destructive) { forgetsKey = true }
                        .orbitHitTarget()
                }
            }
            if asksPassword {
                passwordEntry
            } else {
                Button("Install the key with my password once") {
                    asksPassword = true
                }
                .orbitHitTarget()
                .disabled(connection == nil)
            }
        }
        .padding(OrbitSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .orbitPanel(radius: theme.panelRadius)
    }

    private var passwordEntry: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.s) {
            Text("Orbit logs in with your password this one time, adds the key and forgets the password.")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
            SecureField("Password", text: $password, prompt: Text("Password for \(user.isEmpty ? "the machine" : user)"))
                .textContentType(.password)
                .focused($focus, equals: .password)
                .onSubmit(install)
                .onAppear { focus = .password }
                .padding(.horizontal, OrbitSpacing.s)
                .frame(minHeight: OrbitSpacing.minTarget)
                .background(theme.primary.opacity(0.07), in: .rect(cornerRadius: 12, style: .continuous))
            Button(action: install) {
                if installing != nil { ProgressView().frame(maxWidth: .infinity) } else { Text("Install key and connect").frame(maxWidth: .infinity) }
            }
            .orbitProminent()
            .controlSize(.large)
            .disabled(password.isEmpty || connection == nil || installing != nil)
            Button("Cancel") {
                password = ""
                asksPassword = false
            }
            .orbitHitTarget()
            .disabled(installing != nil)
        }
    }

    /// Nil while the form is not complete.
    private var connection: TerminalMachine? {
        let address = address.trimmingCharacters(in: .whitespaces), user = user.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty, !user.isEmpty, !address.contains(where: \.isWhitespace), !user.contains(where: \.isWhitespace),
              let port = port.isEmpty ? 22 : Int(port), (1...65535).contains(port) else { return nil }
        return TerminalMachine(id: saved?.id ?? UUID(), address: address, port: port, user: user, machineID: machine.id)
    }

    private func fill() {
        guard address.isEmpty else { return }
        address = saved?.address ?? machine.login?.host ?? machine.name.split(whereSeparator: \.isWhitespace).joined(separator: "-")
        port = String(saved?.port ?? machine.login?.port ?? 22)
        user = saved?.user ?? machine.login?.user ?? ""
        if user.isEmpty { focus = .user }
        do { publicKey = try access.identity().authorizedKeysLine() } catch { keyFailed = true }
    }

    private func save(_ connection: TerminalMachine) {
        do {
            try access.machines.save(connection)
            done(connection)
        } catch {
            failure = TerminalProblem(error, machine: connection)
        }
    }

    private func install() {
        guard let connection, !password.isEmpty, installing == nil else { return }
        let password = password
        self.password = ""
        focus = nil
        failure = nil
        installing = Task {
            defer { installing = nil }
            do {
                try await access.install(connection, password) { key in await ask(key) }
                save(connection)
            } catch {
                if Task.isCancelled { return }
                failure = Self.problem(error, connection)
            }
        }
    }

    private static func problem(_ error: any Error, _ machine: TerminalMachine) -> TerminalProblem {
        var problem = TerminalProblem(error, machine: machine)
        switch error {
        case SSHError.loginRejected(allowsPassword: true): problem.advice = "User name or password is wrong."
        case SSHError.loginRejected: problem.advice = "\(machine.address) does not allow passwords. Copy the public key and add it another way."
        case SSHIdentity.InstallError.failed(let reason):
            problem.title = "The key could not be written"
            problem.advice = reason
        default: break
        }
        return problem
    }

    private func ask(_ key: SSHHostKey) async -> Bool {
        await withCheckedContinuation { question = Question(key: key, answer: $0) }
    }

    private func answer(_ trusted: Bool) {
        question?.answer.resume(returning: trusted)
        question = nil
    }
}

private extension SSHHostKey {
    /// The middle of the name of the file sshd keeps it in.
    var keyFile: String { algorithm.hasPrefix("ecdsa") ? "ecdsa" : "ed25519" }
}

/// Asks whether the machine is the right one.
struct FingerprintCard: View {
    let address: String
    let key: SSHHostKey
    let answer: (Bool) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: OrbitSpacing.m) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(theme.accent)
                .accessibilityHidden(true)
            Text("Is this \(address)?")
                .font(.title3.bold())
                .foregroundStyle(theme.primary)
                .accessibilityAddTraits(.isHeader)
            Text("This is the first connection. Compare the fingerprint with the one this command shows on the machine:")
                .font(.subheadline)
                .foregroundStyle(theme.secondary)
            Text(verbatim: "ssh-keygen -lf /etc/ssh/ssh_host_\(key.keyFile)_key.pub")
                .font(.caption.monospaced())
                .foregroundStyle(theme.secondary)
            Fingerprint(key: key)
            VStack(spacing: OrbitSpacing.xs) {
                Button { answer(true) } label: { Text("Yes, connect").frame(maxWidth: .infinity) }
                    .orbitProminent()
                    .controlSize(.large)
                Button("No, cancel") { answer(false) }
                    .orbitHitTarget()
            }
        }
        .multilineTextAlignment(.center)
        .padding(OrbitSpacing.l)
        .frame(maxWidth: 480)
        .orbitPanel(radius: theme.panelRadius)
    }
}

struct Fingerprint: View {
    let key: SSHHostKey
    var title: String?
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xxs) {
            Text([title, key.algorithm].compactMap(\.self).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(theme.secondary)
            // In lines of its own: the system would break it with a hyphen that is not part of it.
            Text(verbatim: key.fingerprint.replacing("SHA256:", with: "SHA256:\n").split(separator: "\n")
                .flatMap { line in stride(from: 0, to: line.count, by: 22).map { line.dropFirst($0).prefix(22) } }.joined(separator: "\n"))
                .font(.callout.monospaced())
                .foregroundStyle(theme.primary)
                .accessibilityLabel(key.fingerprint)
        }
        .multilineTextAlignment(.leading)
        .padding(OrbitSpacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.primary.opacity(0.06), in: .rect(cornerRadius: 12, style: .continuous))
    }
}
