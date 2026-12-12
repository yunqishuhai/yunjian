import SwiftUI

extension Color {
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.66, green: 0.81, blue: 0.94, alpha: 1)
            : UIColor(red: 0.22, green: 0.39, blue: 0.54, alpha: 1)
    })
}

struct Verse: View {
    private static let selection: [String] = {
        let lines = Bundle.main.url(forResource: "verses", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.split(whereSeparator: \.isNewline) ?? []
        let choices = lines.map { $0.split(separator: "|").map(String.init) }.filter { $0.count == 2 }
        return choices.randomElement() ?? ["海上生明月，天涯共此时。","张九龄《望月怀远》"]
    }()
    var centered = false
    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 6) {
            Text(Self.selection[0]).font(.system(.body, design: .serif)).foregroundStyle(Color.ink)
            Text(Self.selection[1]).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(.trailing, centered ? 0 : 55)
        .background(alignment: .trailing) {
            if !centered {
                Image(systemName: "moon.haze.fill").symbolRenderingMode(.hierarchical)
                    .font(.system(size: 35)).foregroundStyle(Color.ink.opacity(0.55)).accessibilityHidden(true)
            }
        }
    }
}

struct RemarkEditor: View {
    let chat: Chat
    @Binding var remark: String
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(chat.name, text: $draft)
                        .onChange(of: draft) { if $0.count > 32 { draft = String($0.prefix(32)) } }
                } header: { Text("原昵称  \(chat.name)") }
                footer: { Text("仅对本机当前账号生效，留空可恢复原昵称。") }
                if !draft.isEmpty { Button("清空备注") { draft = "" } }
            }
            .navigationTitle("联系人备注").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { remark = Reading.clean(draft); dismiss() } }
            }
            .onAppear { draft = remark }
        }.presentationDetents([.medium, .large])
    }
}

struct ContactRow: View {
    let chat: Chat
    @AppStorage private var remark: String
    @State private var edit = false

    init(chat: Chat, account: String) {
        self.chat = chat
        _remark = AppStorage(wrappedValue: "", Reading.remarkKey(account: account, chat: chat.id))
    }
    var body: some View {
        let name = remark.isEmpty ? chat.name : remark
        NavigationLink(value: chat) {
            HStack(spacing: 14) {
                AsyncImage(url: chat.avatar) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ZStack { Color.ink.opacity(0.12); Text(String(name.prefix(1))).foregroundColor(.ink) }
                }.frame(width: 50, height: 50).clipShape(Circle())
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(name).font(.headline).lineLimit(1)
                        Spacer()
                        if let date = chat.date {
                            Text(date, style: Calendar.current.isDateInToday(date) ? .time : .date)
                                .font(.caption).foregroundStyle(chat.unread > 0 ? Color.ink : Color.secondary)
                        }
                    }
                    HStack {
                        Text(chat.preview).lineLimit(1).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        if chat.unread > 0 {
                            Text(chat.unread > 99 ? "99+" : String(chat.unread)).font(.caption.bold()).foregroundColor(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Color(red: 0.22, green: 0.39, blue: 0.54), in: Capsule())
                        }
                    }
                }
            }.padding(.vertical, 6)
        }
        .contextMenu { Button { edit = true } label: { Label("联系人备注", systemImage: "pencil") } }
        .sheet(isPresented: $edit) { RemarkEditor(chat: chat, remark: $remark) }
    }
}
