import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ConnectionSettingsView: View {
    @ObservedObject private var app = AppModel.shared
    @ObservedObject private var posts = AppModel.shared.posts
    @StateObject private var status = ServiceModel()
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: String] = [:]
    @State private var baseline: [String: String] = [:]
    @State private var loadedSettings = false
    @State private var showingAbout = false
    @State private var showingDraftCloud = false
    @State private var draftCloudStatus = LBDraftCloud.shared.statusTitle
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.dark.rawValue
    @AppStorage(MenuBarController.storageKey) private var menuBarEnabled = true

    private var dirty: Bool { loadedSettings && values != baseline }
    private var locked: Bool { !loadedSettings || status.busy || app.connectionLocked || app.confirmation != nil }
    private func field(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("个人设置").font(.system(size: 19, weight: .bold))
                    Text("使用 GitHub 账号连接 longBlog 与站点服务")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.blogMuted)
                }
                Spacer()
                if dirty { StatusBadge(text: "尚未保存", color: .blogAmber, dot: true, pill: true) }
                Button {
                    showingAbout = true
                } label: {
                    Label("关于 longBlog", systemImage: "info.circle")
                }
                .buttonStyle(BlogSecondaryButtonStyle(compact: true))
                Button("完成") { close() }
                    .buttonStyle(BlogSecondaryButtonStyle(compact: true))
                    .keyboardShortcut(.cancelAction)
                    .disabled(status.busy)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)

            HairlineDivider()

            Form {
                Section("GitHub 账号") {
                    HStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.fill").foregroundStyle(Color.blogPeach)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.ownerSignedIn ? "站长账号 · GitHub #\(app.ownerSubject)" : "使用 GitHub 登录")
                            if app.ownerSignedIn { Text(app.ownerRepository).font(.caption).foregroundStyle(Color.blogMuted) }
                        }
                        Spacer()
                        if app.ownerSignedIn {
                            Button("退出本机") { app.signOutOwner() }
                        } else {
                            Button(app.ownerSignInBusy ? "正在登录…" : "登录") { app.signInWithGitHub() }
                                .disabled(app.ownerSignInBusy)
                        }
                    }
                    if let error = app.ownerAuthError {
                        Text(error).font(.caption).foregroundStyle(Color.blogMuted)
                    }
                    if app.legacyCleanupPending {
                        HStack {
                            Text("旧凭证等待 macOS 钥匙串授权删除。")
                                .font(.caption).foregroundStyle(Color.blogMuted)
                            Spacer()
                            Button("清理旧凭证") { app.cleanupLegacyCredentials(interactive: true) }
                                .disabled(app.legacyCleanupBusy)
                        }
                    }
                }
                Section {
                    Button { showingDraftCloud = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "icloud").foregroundStyle(Color.blogPeach)
                            Text("iCloud 同步")
                            Spacer()
                            Text(draftCloudStatus).foregroundStyle(Color.blogMuted)
                            Image(systemName: "chevron.right").foregroundStyle(Color.blogMuted).font(.caption)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!app.ownerSignedIn)
                }
                Section("站点与证书监控") {
                    TextField("站点 HTTPS URL", text: field("site"))
                    TextField("证书监控域名（英文逗号分隔）", text: field("hosts"))
                    Text("仪表盘将直接探测公开站点构建标记与各域名 TLS 证书剩余有效期。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("本地文章工作区") {
                    HStack(spacing: 10) {
                        Image(systemName: values["customFolder"] == "1" ? "folder.fill" : "internaldrive")
                            .foregroundStyle(Color.blogPeach)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(values["folder"] ?? "Posts").lineLimit(1)
                            if let path = values["folderPath"], !path.isEmpty {
                                Text(path)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                            }
                        }
                        Spacer()
                        if values["customFolder"] == "1" {
                            Button("在 Finder 中显示") {
                                if let path = values["folderPath"] {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                }
                            }
                            Button("恢复默认…") { resetFolder() }.disabled(locked || !app.ownerSignedIn)
                        }
                        Button("选择文件夹…") { chooseFolder() }.disabled(locked || !app.ownerSignedIn)
                    }
                    Text("默认使用 Application Support/longBlog/Posts。外部文件夹采用安全作用域书签绑定，不会自动迁移或删除原有文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("外观与桌面体验") {
                    HStack {
                        Text("界面外观")
                        Spacer()
                        BlogSegmentedControl(
                            title: "界面外观",
                            options: AppAppearance.allCases.map { SegmentedOption(value: $0.rawValue, label: $0.title, symbol: $0.symbol) },
                            selection: Binding(
                                get: { appearance },
                                set: { appearance = $0; AppAppearance.apply(AppAppearance(rawValue: $0)) }
                            ),
                            compact: true
                        )
                    }

                    Toggle("在系统菜单栏显示常驻快捷面板", isOn: Binding(
                        get: { menuBarEnabled },
                        set: { enabled in
                            menuBarEnabled = enabled
                            (NSApp.delegate as? LongBlogAppDelegate)?.menuBar.setEnabled(enabled)
                        }
                    ))
                }
                Section("AI 写作辅助") {
                    Text("在文章工作台点击“AI”可独立配置兼容 OpenAI 的 HTTPS 接口、模型名称与 Keychain 密钥。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showingDraftCloud) { DraftCloudSettingsView() }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name(LBDraftCloudDidChange))) { _ in
                draftCloudStatus = LBDraftCloud.shared.statusTitle
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .disabled(locked)

            OperationStatus(model: status)

            HairlineDivider()

            HStack {
                if !loadedSettings {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("正在读取个人设置…").font(.system(size: 12)).foregroundStyle(Color.blogMuted)
                    }
                } else if locked {
                    Text("当前有任务执行中，暂时无法修改设置。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.blogMuted)
                } else {
                    Text("文章、站点配置、留言与说说由登录的账号自动关联。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.blogMuted)
                }
                Spacer()
                Button("保存设置…") { save() }
                    .buttonStyle(BlogPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(locked || !dirty)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 720, height: 760)
        .foregroundStyle(Color.blogText)
        .background(Color.blogBackground)
        .tint(Color.blogPeach)
        .sheet(isPresented: $showingAbout) { LongBlogAboutView() }
        .interactiveDismissDisabled(dirty || status.busy)
        .task {
            guard !loadedSettings else { return }
            status.run("settings", "settings.load") { result in
                let loaded = result.compactMapValues { $0 as? String }
                self.values = loaded
                self.baseline = loaded
                self.loadedSettings = true
            }
        }
    }

    private func close() {
        if dirty {
            app.confirm("放弃尚未保存的设置？", "当前表单中的修改会被丢弃。", button: "放弃并关闭", destructive: true) { dismiss() }
        } else {
            dismiss()
        }
    }

    private func chooseFolder() {
        guard app.dirtyNames.isEmpty else {
            status.errors["folder"] = "请先保存或放弃编辑中的\(app.dirtyNames.joined(separator: "、"))，再更换工作区。"
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true; panel.prompt = "选择"; panel.message = "选择用于保存 longBlog 文章的本地文件夹"
        if let path = values["folderPath"], !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path) }
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            DispatchQueue.main.async { confirmFolder(url) }
        }
        if let host = AlertHost.window { panel.beginSheetModal(for: host, completionHandler: handle) } else { handle(panel.runModal()) }
    }

    private func confirmFolder(_ url: URL) {
        app.confirm("绑定文章工作区？", "\(url.path)\n\n所选文件夹将用作本地文章目录。不会自动迁移或上传文件；首次同步前请备份。", button: "绑定") {
            status.run("folder", "settings.folder", ["url": url], success: "文章工作区已绑定；可在文章板块手动同步。") { _ in folderChanged() }
        }
    }

    private func resetFolder() {
        guard app.dirtyNames.isEmpty else {
            status.errors["folder"] = "请先保存或放弃编辑中的\(app.dirtyNames.joined(separator: "、"))，再更换工作区。"
            return
        }
        app.confirm("恢复默认文章目录？", "改回 Application Support/longBlog/Posts。外部文件夹中的文件保持不动。", button: "恢复默认") {
            status.run("folder", "settings.resetFolder", [:], success: "已恢复默认文章目录。") { _ in folderChanged() }
        }
    }

    private func folderChanged() {
        status.run("settings", "settings.load") { result in
            let current = result.compactMapValues { $0 as? String }
            for key in ["folder", "folderPath", "customFolder"] {
                values[key] = current[key]
                baseline[key] = current[key]
            }
            posts.checkID = UUID(); posts.nextCheck = .distantPast
            posts.resetBuffer(); posts.articles = []; posts.staged = []; posts.loaded = false; posts.clearMessages()
            posts.refresh(autoSelectFirst: true)
        }
    }

    private func save() {
        guard !locked else { return }
        let frozen = values
        status.run("save", "settings.save", frozen, success: "个人设置已保存。") { _ in
            baseline = frozen
            app.dashboard.invalidate()
            app.refreshIfNeeded()
        }
    }

}

private struct LongBlogAboutView: View {
    @Environment(\.dismiss) private var dismiss
    private let repository = "https://github.com/minlonghuo-lab/longBlog-macOS"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(BlogSecondaryButtonStyle(compact: true))
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("返回个人设置")
                Text("关于").font(.headline)
                Spacer()
            }
            VStack(spacing: 9) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().scaledToFit().frame(width: 80, height: 80)
                    .accessibilityHidden(true)
                Text("longBlog").font(.system(size: 25, weight: .bold))
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
                Text("版本 \(version) (\(build))").foregroundStyle(Color.blogMuted)
                Text("管理文章、说说与终端留言。").foregroundStyle(Color.blogSecondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            Panel("链接") {
                VStack(alignment: .leading, spacing: 12) {
                    if let url = URL(string: repository) { Link(destination: url) { Label("GitHub 仓库", systemImage: "link") } }
                    HairlineDivider()
                    if let url = URL(string: repository + "/issues") {
                        Link(destination: url) { Label("报告问题", systemImage: "exclamationmark.bubble") }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(22).frame(width: 390)
        .foregroundStyle(Color.blogText).background(Color.blogBackground).tint(Color.blogPeach)
    }
}
