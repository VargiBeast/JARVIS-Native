import SwiftUI
import AppKit
import JARVISCore

struct GmailPanel: View {
    @ObservedObject var model: WorkspaceModel
    @ObservedObject var gmail: GmailConnection
    let refresh: () -> Void
    let close: () -> Void
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var confirmDisconnect = false
    private let background = Color(red: 0.027, green: 0.046, blue: 0.080)
    private let surface = Color.white.opacity(0.055)
    private let accent = Color(red: 0.36, green: 0.65, blue: 1)

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if !gmail.connected && !model.useAppleMail {
                connectionView
            } else {
                Divider().opacity(0.35)
                HSplitView {
                    inbox.frame(minWidth: 300, idealWidth: 370)
                    detail.frame(minWidth: 260)
                }
            }
        }
        .jarvisGlass(cornerRadius: 22, tint: .cyan.opacity(0.22), glowIntensity: 0.6)
        .preferredColorScheme(.dark)
        .confirmationDialog("Disconnect Gmail from JARVIS?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) {
                gmail.disconnect()
                model.rows = []
                model.selectedID = nil
                refresh()
            }
        } message: { Text("This removes saved Google credentials from this Mac. You can also revoke access in your Google Account.") }
    }

    private var topBar: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(accent.opacity(0.14)).frame(width: 42, height: 42)
                Image(systemName: "envelope.fill").font(.system(size: 19, weight: .medium)).foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Mail").font(.system(size: 20, weight: .semibold))
                Text(model.useAppleMail ? "Apple Mail" : gmail.email ?? "Google Gmail").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if gmail.connected || model.useAppleMail {
                Button(action: refresh) { Image(systemName: "arrow.clockwise") }.disabled(model.loading).help("Refresh inbox")
            }
            Menu {
                Button("Google Gmail") { switchProvider(apple: false) }
                Button("Apple Mail") { switchProvider(apple: true) }
                if gmail.connected { Button("Disconnect Gmail", role: .destructive) { confirmDisconnect = true } }
                Link("Manage Google account access", destination: URL(string: "https://myaccount.google.com/connections")!)
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 20)) }.menuStyle(.borderlessButton).fixedSize()
            Button(action: close) { Image(systemName: "xmark") }.help("Close mail panel")
        }
        .buttonStyle(.plain)
        .padding(17)
    }

    private func switchProvider(apple: Bool) {
        gmail.cancelConnect()
        model.useAppleMail = apple
        model.category = "All"; model.search = ""; model.rows = []; model.selectedID = nil
        refresh()
    }

    private var connectionView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "envelope.badge.shield.half.filled")
                .font(.system(size: 44, weight: .light)).foregroundStyle(accent)
            Text("Connect your Gmail").font(.title2.weight(.semibold))
            Text("JARVIS reads your inbox directly using Google's secure sign-in. No email password required.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 390)
            VStack(alignment: .leading, spacing: 10) {
                Text("Desktop OAuth client ID").font(.caption).foregroundStyle(.secondary)
                TextField("Client ID", text: $clientID).textFieldStyle(.roundedBorder)
                Text("Desktop OAuth client secret").font(.caption).foregroundStyle(.secondary)
                SecureField("Client secret", text: $clientSecret).textFieldStyle(.roundedBorder)
                if let error = gmail.error { Text(error).foregroundStyle(.orange).font(.caption) }
                if gmail.connecting {
                    ProgressView("Complete sign-in in your browser…")
                    Button("Cancel") { gmail.cancelConnect() }
                } else {
                    Button {
                        gmail.connect(clientID: clientID, clientSecret: clientSecret) {
                            clientSecret = ""
                            refresh()
                        }
                    } label: {
                        HStack { Spacer(); Image(systemName: "person.crop.circle"); Text("Connect Google account"); Spacer() }
                    }.buttonStyle(.borderedProminent).tint(.blue).disabled(clientID.isEmpty || clientSecret.isEmpty)
                }
                Link("Create desktop OAuth credentials in Google Cloud", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
                    .font(.caption)
                Button("Use Apple Mail instead") { switchProvider(apple: true) }.buttonStyle(.plain).font(.caption)
            }.frame(maxWidth: 340)
            Spacer()
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var inbox: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search recent mail", text: $model.search).textFieldStyle(.plain)
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                }
            }.padding(11).background(surface, in: RoundedRectangle(cornerRadius: 12))
            if !model.useAppleMail {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(["All", "Primary", "Promotions", "Social", "Updates", "Forums"], id: \.self) { category in
                            Button {
                                model.category = category; model.selectedID = nil
                            } label: {
                                Text(category).font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 9).padding(.vertical, 7)
                                    .background(model.category == category ? accent.opacity(0.26) : surface, in: Capsule())
                                    .foregroundStyle(model.category == category ? accent : .secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            HStack {
                Text("\(model.visibleRows.count) messages").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Toggle("Unread", isOn: $model.unreadOnly).toggleStyle(.checkbox).font(.caption)
                    .onChange(of: model.unreadOnly) { _, value in
                        model.selectedID = nil
                        UserDefaults.standard.set(value, forKey: "jarvis.workspace.unread")
                    }
            }
            if model.loading { ProgressView().controlSize(.small) }
            if let error = model.error { Text(error).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
            if let error = gmail.error { Text(error).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(model.visibleRows) { row in
                        Button { model.selectedID = row.id } label: { messageRow(row) }.buttonStyle(.plain)
                    }
                    if model.visibleRows.isEmpty && !model.loading && model.error == nil {
                        ContentUnavailableView("No messages", systemImage: "tray")
                    }
                }
            }
        }.padding(14)
    }

    private func messageRow(_ row: WorkspaceRow) -> some View {
        let sender = row.sender ?? row.subtitle
        let initial = String(sender.prefix(1)).uppercased()
        let colorIndex = Int(row.id.utf8.reduce(0 as UInt, { ($0 + UInt($1)) % 5 }))
        let colors: [Color] = [.blue, .purple, .teal, .orange, .pink]
        return HStack(alignment: .top, spacing: 11) {
            Text(initial).font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .background(colors[colorIndex].opacity(0.65), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(sender).font(.system(size: 13, weight: row.unread ? .semibold : .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    if let date = row.date {
                        Text(date.formatted(.dateTime.month(.abbreviated).day())).font(.caption2).foregroundStyle(.secondary)
                    }
                    if row.unread { Circle().fill(accent).frame(width: 6, height: 6) }
                }
                Text(row.title).font(.system(size: 12, weight: row.unread ? .medium : .regular)).lineLimit(1)
                Text(row.preview ?? row.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .background(model.selectedID == row.id ? accent.opacity(0.14) : surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 11))
        .contentShape(Rectangle())
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let row = model.visibleRows.first(where: { $0.id == model.selectedID }) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(row.title).font(.title2.weight(.semibold)).textSelection(.enabled)
                    Text(row.subtitle).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    if let date = row.date { Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary) }
                    if !model.useAppleMail, row.id.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil,
                       let url = URL(string: "https://mail.google.com/mail/u/?authuser=" + (gmail.email?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") + "#all/" + row.id) {
                        Link("Open in Gmail", destination: url).font(.caption)
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                Divider().opacity(0.4)
                ScrollView {
                    Text(row.detail.isEmpty ? "No plain-text preview available." : row.detail)
                        .font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }
            } else {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "envelope.open").font(.system(size: 36, weight: .light)).foregroundStyle(accent)
                    Text("Select an email").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                Spacer()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(background.opacity(0.8))
    }
}
