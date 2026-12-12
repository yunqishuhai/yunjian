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
                Verse().padding(.vertical, 12).listRowSeparator(.hidden)
                    .listRowBackground(Color.ink.opacity(0.055))
                ForEach(chats) { chat in
                    ContactRow(chat: chat, account: client.account?.uid ?? "")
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
            .toolbar {
                Menu { Button("退出登录", role: .destructive) { confirm = true } }
                label: { Label("账号", systemImage: "person.crop.circle") }
            }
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
    @AppStorage private var remark: String
    @State private var editing = false
    @State private var choosing = false
    @State private var chosen = Date()
    @State private var searching = false
    @State private var pages = 0
    @State private var result = ""
    @State private var focus: String?
    @State private var jumpTask: Task<Void, Never>?

    init(chat: Chat, client: Client) {
        self.chat = chat
        self.client = client
        _remark = AppStorage(wrappedValue: "", Reading.remarkKey(account: client.account?.uid ?? "", chat: chat.id))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 9) {
                    if loading && (!loaded || !bottom) { ProgressView() }
                    if cursor != nil { Button("加载更早消息") { Task { await refresh(older: true) } }.disabled(loading || searching) }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 && index <= messages.count ? messages[index - 1] : nil
                        VStack(spacing: 8) {
                            if let date = message.date, showTime(date, after: previous?.date) {
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary).padding(.top, 10)
                            }
                            bubble(message)
                        }.id(message.id)
                    }
                    Color.clear.frame(height: 1).id("end").onAppear { bottom = true }.onDisappear { bottom = false }
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await refresh() }
            .onChange(of: scroll) { _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: focus) { key in
                if let key { proxy.scrollTo(key, anchor: .center) }
            }
            .task(id: focus) {
                guard focus != nil else { return }
                do { try await Task.sleep(for: .seconds(2)); focus = nil } catch {}
            }
            .overlay(alignment: .bottomTrailing) {
                if !bottom { Button("回到最新") { scroll += 1 }.buttonStyle(.borderedProminent).padding() }
            }
        }
        .navigationTitle(remark.isEmpty ? chat.name : remark).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { choosing = true } label: { Label("按日期跳转", systemImage: "calendar") }
                    .disabled(searching || sending)
                Button { editing = true } label: { Label("联系人备注", systemImage: "pencil") }
            }
        }
        .sheet(isPresented: $editing) { RemarkEditor(chat: chat, remark: $remark) }
        .sheet(isPresented: $choosing) { calendarSheet }
        .onDisappear { jumpTask?.cancel() }
        .onChange(of: phase) { if $0 != .active { jumpTask?.cancel() } }
        .safeAreaInset(edge: .top, spacing: 0) {
            if searching || !result.isEmpty {
                HStack {
                    if searching { ProgressView() }
                    Text(searching ? "正在查找 · 已读取 \(pages) 页" : result).font(.callout)
                    Spacer()
                    Button(searching ? "取消" : "关闭") { jumpTask?.cancel(); result = "" }
                }.padding(.horizontal).frame(minHeight: 48).background(.bar)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack {
                if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
                if !sendNotice.isEmpty { Text(sendNotice).font(.caption).foregroundColor(.orange) }
                HStack(alignment: .bottom) {
                    TextField("输入消息", text: $draft, axis: .vertical).lineLimit(1...5)
                        .padding(.vertical, 11).padding(.horizontal, 15)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                        .disabled(sending)
                    Button { send() } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.largeTitle).frame(width: 44, height: 44)
                    }.accessibilityLabel("发送").disabled(sending || searching || trimmed.isEmpty)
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
                .background(mine ? Color(red: 0.22, green: 0.39, blue: 0.54) : Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 17))
                .overlay { if focus == message.id { RoundedRectangle(cornerRadius: 17).stroke(Color.ink, lineWidth: 3).padding(-3) } }
        }.padding(mine ? .leading : .trailing, 48).frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    private func showTime(_ date: Date, after previous: Date?) -> Bool {
        guard let previous else { return true }
        return !Calendar.current.isDate(previous, inSameDayAs: date) || date.timeIntervalSince(previous) >= 300
    }

    private var calendarSheet: some View {
        NavigationStack {
            ScrollView {
                DatePicker("聊天日期", selection: $chosen, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                Text("从当天第一条消息开始阅读").font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("按日期跳转").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { choosing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("跳转") {
                        choosing = false
                        searching = true
                        pages = 0
                        focus = nil
                        result = ""
                        jumpTask = Task { await locate() }
                    }
                }
            }
        }.presentationDetents([.large])
    }

    private func locate() async {
        defer { searching = false }
        guard let day = Calendar.current.dateInterval(of: .day, for: chosen) else { return }
        do {
            while loading { try await Task.sleep(for: .milliseconds(80)) }
            var batch = [Message]()
            defer { if !batch.isEmpty { messages = Message.merged(messages, batch) } }
            var visited = Set<String>()
            var candidates = messages
            while true {
                try Task.checkCancellation()
                switch Reading.lookup(candidates, day: day, hasMore: !loaded || cursor != nil) {
                case .found(let id):
                    focus = id
                    return
                case .empty:
                    result = "这一天没有聊天记录"
                    return
                case .earlier:
                    guard pages < 100 else { result = "已加载 100 页，再次选择该日期可继续"; return }
                    let key = cursor ?? ""
                    guard visited.insert(key).inserted else { throw Failure.malformed }
                    let page = try await client.history(chat.id, cursor: key)
                    try Task.checkCancellation()
                    let incoming = Message.merged([], page.rows.map(Message.init))
                    batch += incoming
                    // Only the oldest page and the previous boundary candidate are needed to decide when to stop.
                    candidates = Message.merged(incoming, candidates.filter { $0.date.map { day.contains($0) } ?? false })
                    cursor = page.next
                    loaded = true
                    pages += 1
                    if cursor != nil { try await Task.sleep(for: .milliseconds(120)) }
                }
            }
        } catch { if !Task.isCancelled { result = "查找中断，请重试" } }
    }

    private func refresh(older: Bool = false) async {
        guard !searching, !loading, !older || cursor != nil else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await client.history(chat.id, cursor: older ? cursor ?? "" : "")
            let incoming = page.rows.map(Message.init)
            let previous = messages.last?.id
            let follow = !older && !searching && focus == nil && (bottom || !loaded)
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
