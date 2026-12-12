import SwiftUI

struct Conversations: View {
    let client: Client
    let logout: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var chats = [Chat]()
    @State private var path = [Chat]()
    @State private var loading = false
    @State private var loaded = false
    @State private var notice = ""
    @State private var confirm = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
                ForEach(chats) { chat in
                    NavigationLink(value: chat) {
                        HStack(spacing: 14) {
                            AsyncImage(url: chat.avatar) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                ZStack { Color.blue.opacity(0.12); Text(String(chat.name.prefix(1))).foregroundColor(.blue) }
                            }.frame(width: 48, height: 48).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(chat.name).font(.headline).lineLimit(1)
                                    Spacer()
                                    if let date = chat.date {
                                        Text(date, style: Calendar.current.isDateInToday(date) ? .time : .date)
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                HStack {
                                    Text(chat.preview).lineLimit(1).font(.subheadline).foregroundStyle(.secondary)
                                    Spacer()
                                    if chat.unread > 0 {
                                        Text("\(chat.unread)").font(.caption.bold()).foregroundColor(.white)
                                            .padding(.horizontal, 6).padding(.vertical, 2).background(.blue, in: Capsule())
                                    }
                                }
                            }
                        }.padding(.vertical, 6)
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if chats.isEmpty && notice.isEmpty {
                    if loaded { Text("暂无私聊").foregroundStyle(.secondary) } else { ProgressView() }
                }
            }
            .navigationTitle("云笺")
            .navigationDestination(for: Chat.self) { chat in ThreadView(chat: chat, client: client) }
            .toolbar { Button("退出登录") { confirm = true } }
            .confirmationDialog("退出云笺？", isPresented: $confirm) { Button("退出登录", role: .destructive, action: logout) }
            .refreshable { await refresh() }
            .task(id: phase == .active && path.isEmpty) {
                while !Task.isCancelled && phase == .active && path.isEmpty {
                    await refresh()
                    try? await Task.sleep(for: .seconds(6))
                }
            }
        }
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            chats = try await client.chats()
            loaded = true
            notice = ""
        } catch { if !Task.isCancelled { notice = error.localizedDescription } }
    }
}

struct ThreadView: View {
    let chat: Chat
    let client: Client
    @Environment(\.scenePhase) private var phase
    @State private var messages = [Message]()
    @State private var cursor: String?
    @State private var loaded = false
    @State private var loading = false
    @State private var draft = ""
    @State private var sending = false
    @State private var notice = ""
    @State private var sendNotice = ""
    @State private var pending: String?
    @State private var bottom = true
    @State private var scroll = 0
    @State private var readID: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if loading && (!loaded || !bottom) { ProgressView() }
                    if cursor != nil { Button("加载更早消息") { Task { await refresh(older: true) } }.disabled(loading) }
                    ForEach(messages) { message in
                        bubble(message).id(message.id)
                    }
                    Color.clear.frame(height: 1).id("end").onAppear { bottom = true }.onDisappear { bottom = false }
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await refresh() }
            .onChange(of: scroll) { _ in proxy.scrollTo("end", anchor: .bottom) }
            .overlay(alignment: .bottomTrailing) {
                if !bottom { Button("回到最新") { scroll += 1 }.buttonStyle(.borderedProminent).padding() }
            }
        }
        .navigationTitle(chat.name).navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack {
                if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
                if !sendNotice.isEmpty { Text(sendNotice).font(.caption).foregroundColor(.orange) }
                HStack(alignment: .bottom) {
                    TextField("输入消息", text: $draft, axis: .vertical).lineLimit(1...5)
                        .textFieldStyle(.roundedBorder).disabled(sending)
                    Button { send() } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.largeTitle)
                    }.accessibilityLabel("发送").disabled(sending || trimmed.isEmpty)
                }
            }.padding(12).background(.bar)
        }
        .task(id: phase) {
            while !Task.isCancelled && phase == .active {
                await refresh()
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func bubble(_ message: Message) -> some View {
        let mine = message.sender == client.account?.uid
        return VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            Text(message.text).textSelection(.enabled).padding(.vertical, 10).padding(.horizontal, 14)
                .foregroundColor(mine ? .white : .primary)
                .background(mine ? Color(red: 0.12, green: 0.39, blue: 0.74) : Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 17))
            if let date = message.date {
                Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(mine ? .leading : .trailing, 48).frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    private func refresh(older: Bool = false) async {
        guard !loading, !older || cursor != nil else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await client.history(chat.id, cursor: older ? cursor ?? "" : "")
            let incoming = page.rows.map(Message.init)
            let previous = messages.last?.id
            let follow = !older && (bottom || !loaded)
            if older || !loaded { cursor = page.next }
            messages = Message.merged(messages, incoming)
            loaded = true
            notice = ""
            if let pending, incoming.contains(where: { $0.local == pending }) {
                self.pending = nil
                sendNotice = ""
            }
            if follow && previous != messages.last?.id { scroll += 1 }
            if !older, phase == .active, let latest = messages.last?.id, latest != readID {
                try await client.read(chat.id)
                readID = latest
            }
        } catch { if !Task.isCancelled { notice = error.localizedDescription } }
    }

    private func send() {
        guard !sending, !trimmed.isEmpty else { return }
        let text = trimmed
        let local = UUID().uuidString.lowercased()
        pending = nil
        sending = true
        sendNotice = "正在发送…"
        Task {
            defer { sending = false }
            do {
                let message = try await client.send(text, chat: chat.id, local: local)
                messages = Message.merged(messages, [message])
                sendNotice = ""
                draft = ""
                scroll += 1
            } catch Failure.rejected(let code) {
                sendNotice = Failure.rejected(code).localizedDescription
            } catch {
                pending = local
                draft = ""
                sendNotice = Failure.unconfirmed.localizedDescription
                await refresh()
            }
        }
    }
}
