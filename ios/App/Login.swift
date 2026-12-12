import SwiftUI
import CoreImage.CIFilterBuiltins

struct Login: View {
    let signedIn: (Account) -> Void
    @State private var client = Client()
    @State private var phone = ""
    @State private var code = ""
    @State private var action = ""
    @State private var expires = Date.distantPast
    @State private var status = ""
    @State private var busy = false
    @State private var challenge: Challenge?
    @State private var submitting = false
    @State private var attempts = 0
    @State private var scan = false
    @State private var round = 0
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image("LoginIcon")
                        .resizable().scaledToFill()
                        .frame(width: 80, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityHidden(true)
                    Text("云笺").font(.largeTitle.bold())
                    Verse(centered: true).padding(.bottom, 6)
                    Picker("登录方式", selection: $scan) {
                        Text("手机号登录").tag(false)
                        Text("扫码登录").tag(true)
                    }.pickerStyle(.segmented).disabled(busy)
                    if scan {
                        if let image {
                            Image(uiImage: image).interpolation(.none).resizable()
                                .scaledToFit().frame(maxWidth: 260).padding().background(.white, in: RoundedRectangle(cornerRadius: 20))
                        }
                        Button(image == nil ? "生成登录二维码" : "刷新二维码") { round += 1 }
                            .task(id: round) { if round > 0 { await poll() } }
                    } else {
                        smsForm
                    }
                    if busy { ProgressView() }
                    Text(status).font(.callout).foregroundStyle(.secondary)
                    Text("非官方客户端 · 登录仅用于访问米游社私聊").font(.footnote).foregroundStyle(.secondary)
                }.padding(24).frame(maxWidth: 480).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.ink.opacity(0.055).ignoresSafeArea())
            .onChange(of: scan) { _ in image = nil; status = ""; round = 0 }
            .fullScreenCover(item: $challenge) { item in
                NavigationStack {
                    VerificationPage(item: item) { result in
                        guard challenge?.id == item.id else { return }
                        challenge = nil
                        guard let proof = try? item.header(result) else { status = "验证未完成，请重试"; return }
                        start(submitting, proof)
                    }.navigationTitle("安全验证").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("取消") { challenge = nil; status = "已取消验证" } }
                }
            }
        }
    }

    private var smsForm: some View {
        VStack(spacing: 16) {
            HStack {
                Text("+86")
                TextField("手机号码", text: $phone).textContentType(.telephoneNumber)
                    .onChange(of: phone) { _ in action = ""; code = ""; status = "" }
            }
            Divider()
            HStack {
                TextField("短信验证码", text: $code).textContentType(.oneTimeCode)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(ceil(expires.timeIntervalSince(context.date))))
                    Button(left > 0 ? "\(left) 秒" : "获取验证码") { start(false) }.disabled(left > 0)
                }
            }
            Button { start(true) } label: {
                Text("登录").frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(Color(red: 0.22, green: 0.39, blue: 0.54)).controlSize(.large).disabled(action.isEmpty || code.isEmpty)
        }.keyboardType(.numberPad).disabled(busy).padding(20)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private func start(_ login: Bool, _ proof: String = "") {
        guard !busy else { return }
        guard phone.range(of: "^1[3-9][0-9]{9}\\z", options: .regularExpression) != nil else {
            status = "请输入正确的中国大陆手机号"; return
        }
        if login && code.range(of: "^[0-9]{4,8}\\z", options: .regularExpression) == nil {
            status = "请输入短信验证码"; return
        }
        if proof.isEmpty { attempts = 0 }
        submitting = login
        busy = true
        status = login ? "正在登录…" : "正在获取验证码…"
        Task {
            defer { busy = false }
            do {
                if login {
                    let account = try await client.login(phone: phone, code: code, action: action, proof: proof)
                    status = ""
                    signedIn(account)
                } else {
                    action = ""
                    let receipt = try await client.sms(phone: phone, proof: proof)
                    action = receipt.0
                    expires = Date().addingTimeInterval(Double(receipt.1))
                    status = "验证码已发送，请查看短信"
                }
            } catch let item as Challenge {
                attempts += 1
                challenge = attempts <= 3 ? item : nil
                status = attempts <= 3 ? "请完成安全验证" : "验证未通过，请稍后重试"
            } catch { status = error.localizedDescription }
        }
    }

    private func poll() async {
        image = nil
        status = "正在生成二维码…"
        do {
            let (ticket,url) = try await client.qr()
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(url.utf8)
            guard let output = filter.outputImage,
                  let cg = CIContext().createCGImage(output, from: output.extent) else { throw Failure.malformed }
            image = UIImage(cgImage: cg)
            status = "请用另一台设备上的米游社扫码"
            for _ in 0..<60 {
                try await Task.sleep(for: .seconds(2))
                let (state,account) = try await client.status(ticket)
                try Task.checkCancellation()
                if let account { signedIn(account); return }
                if state == "Scanned" { status = "请在米游社确认登录" }
                if state == "Expired" { break }
            }
            throw Failure.rejected(-3501)
        } catch {
            if !Task.isCancelled { image = nil; status = error.localizedDescription }
        }
    }
}
