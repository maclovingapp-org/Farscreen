import FarscreenCore
import SwiftUI

/// Before the first picture: who we're reaching and a quiet line of progress.
struct ConnectingCard: View {
    let name: String
    let address: String
    let step: String
    let onCancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("\(step) to \(name)").font(.fs(.title3, .semibold)).foregroundStyle(Palette.ink)
            Text(address).font(.fs(.body)).foregroundStyle(Palette.inkSecondary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Palette.hairline)
                    Rectangle().fill(Palette.horizon)
                        .frame(width: reduceMotion ? geo.size.width : geo.size.width * 0.3)
                        .offset(x: reduceMotion ? 0 : (geo.size.width * 1.3) * phase - geo.size.width * 0.3)
                }
                .clipped()
            }
            .frame(height: 2)
            .accessibilityLabel("\(step)")
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 380)
        .card()
        .environment(\.colorScheme, .dark)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}

/// Reconnecting after sleep or a network drop: a calm pill over the dimmed last picture, never an error box.
struct ReconnectingPill: View {
    let reason: ReconnectReason
    let attempt: Int
    let online: Bool
    let onTryNow: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: Space.m) {
            Circle().fill(Palette.lamp).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(reason.message + "…").font(.fs(.body, .medium)).foregroundStyle(Palette.ink)
                Text(online ? (attempt > 1 ? "Trying again (attempt \(attempt))" : "This usually takes a few seconds") : "Waiting for the network")
                    .font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary)
            }
            Button("Try Now", action: onTryNow).buttonStyle(QuietButtonStyle()).disabled(!online)
            Button("Stop", action: onStop).buttonStyle(QuietButtonStyle(tint: Palette.inkSecondary))
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(RoundedRectangle(cornerRadius: 999, style: .circular).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 999, style: .circular).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(reason.message)
    }
}

/// The session ended (or never started).
struct EndedCard: View {
    let name: String
    let error: SessionError?
    let onReconnect: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                if error != nil { GlyphView(.warning, size: 18).foregroundStyle(Palette.lampText) }
                Text(error == nil ? "Disconnected from \(name)" : "Couldn’t stay connected to \(name)")
                    .font(.fs(.title3, .semibold)).foregroundStyle(Palette.ink)
            }
            Text(error?.message ?? "The session ended.").font(.fs(.callout)).foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Close Window", action: onClose).buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Connect Again", action: onReconnect).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            .padding(.top, Space.s)
        }
        .padding(Space.xl)
        .frame(width: 420)
        .card()
        .environment(\.colorScheme, .dark)
    }
}

/// Questions from the session: a new or changed server identity, or credentials.
struct ChallengeCard: View {
    let pending: PendingChallenge
    let computer: Computer
    let answer: (ChallengeAnswer) -> Void
    @State private var username = ""
    @State private var password = ""
    @State private var domain = ""
    @State private var remember = true
    @FocusState private var focus: Int?

    var body: some View {
        Group {
            switch pending.challenge {
            case let .newIdentity(identity): newIdentity(identity)
            case let .changedIdentity(identity, previous): changedIdentity(identity, previous)
            case let .credentials(needsUsername, needsDomain, failedBefore): credentials(needsUsername, needsDomain, failedBefore)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .card()
        .environment(\.colorScheme, .dark)
        .onAppear {
            username = computer.username
            domain = computer.domain
            focus = computer.username.isEmpty ? 1 : 2
        }
    }

    private func fingerprint(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.fs(.footnote, .medium)).foregroundStyle(Palette.inkSecondary)
            Text(value).font(.fsFingerprint).foregroundStyle(Palette.ink).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func newIdentity(_ identity: PresentedIdentity) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                GlyphView(.shield, size: 18).foregroundStyle(Palette.horizon)
                Text("First connection to \(computer.name)").font(.fs(.title3, .semibold)).foregroundStyle(Palette.ink)
            }
            Text("Farscreen hasn’t seen this computer’s certificate before. If you can, check that the fingerprint matches the one shown on the computer itself.")
                .font(.fs(.body)).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
            if let subject = identity.subject { fingerprint("Certificate for", subject) }
            fingerprint("SHA-256 fingerprint", identity.fingerprint)
            Toggle("Remember this certificate", isOn: $remember).toggleStyle(FarscreenSwitchStyle())
            HStack {
                Spacer()
                Button("Cancel") { answer(.cancel) }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Trust and Connect") { answer(.trust(remember: remember)) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func changedIdentity(_ identity: PresentedIdentity, _ previous: KnownIdentity) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                GlyphView(.warning, size: 18).foregroundStyle(Palette.danger)
                Text("\(computer.name)’s identity changed").font(.fs(.title3, .semibold)).foregroundStyle(Palette.ink)
            }
            Text("The certificate is different from the one you accepted on \(previous.firstAccepted.formatted(date: .abbreviated, time: .omitted)). This happens when a computer is reinstalled or its certificate is renewed, but it can also mean someone is intercepting the connection. Connect only if you know why it changed.")
                .font(.fs(.body)).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
            fingerprint("Before", previous.fingerprint)
            fingerprint("Now", identity.fingerprint)
            HStack {
                Button("Trust the New Certificate") { answer(.trust(remember: true)) }
                    .buttonStyle(SecondaryButtonStyle(destructive: true))
                Spacer()
                Button("Don’t Connect") { answer(.cancel) }.buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func credentials(_ needsUsername: Bool, _ needsDomain: Bool, _ failedBefore: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Sign in to \(computer.name)").font(.fs(.title3, .semibold)).foregroundStyle(Palette.ink)
            if failedBefore {
                Text("That user name or password wasn’t accepted. Try again.").font(.fs(.body)).foregroundStyle(Palette.lampText)
            } else if computer.system == .mac && computer.remoteProtocol == .vnc {
                Text("Use the name and password of an account on that Mac.").font(.fs(.body)).foregroundStyle(Palette.inkSecondary)
            }
            if needsUsername {
                FieldRow(label: "User name") {
                    TextField("", text: $username).textFieldStyle(FarscreenFieldStyle(focused: focus == 1)).focused($focus, equals: 1)
                        .accessibilityLabel("User name")
                }
            }
            FieldRow(label: "Password") {
                SecureField("", text: $password).textFieldStyle(FarscreenFieldStyle(focused: focus == 2)).focused($focus, equals: 2)
                    .onSubmit(submit)
                    .accessibilityLabel("Password")
            }
            if needsDomain {
                FieldRow(label: "Domain (optional)") {
                    TextField("", text: $domain).textFieldStyle(FarscreenFieldStyle(focused: focus == 3)).focused($focus, equals: 3)
                        .accessibilityLabel("Domain")
                }
            }
            Toggle("Save the password in my Keychain", isOn: $remember).toggleStyle(FarscreenSwitchStyle())
            HStack {
                Spacer()
                Button("Cancel") { answer(.cancel) }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Sign In", action: submit).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty || (needsUsername && username.isEmpty))
            }
        }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        answer(.credentials(Credentials(username: username, password: password, domain: domain), remember: remember))
    }
}
