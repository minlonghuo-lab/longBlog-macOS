import SwiftUI

struct DraftCloudSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var status = LBDraftCloud.shared.statusTitle
    @State private var detail = LBDraftCloud.shared.statusDetail
    @State private var lastSync = LBDraftCloud.shared.lastSync
    @State private var syncing = LBDraftCloud.shared.syncing
    @State private var inspected = LBDraftCloud.shared.inspectedDrafts
    @State private var total = LBDraftCloud.shared.totalDrafts
    @State private var enabled = LBDraftCloud.shared.enabled
    @State private var folderName = LBDraftCloud.shared.folderName
    @State private var folderError: String?

    var body: some View {
        VStack(spacing: 22) {
            HStack {
                Text("iCloud 同步").font(.title3.bold())
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(BlogSecondaryButtonStyle(compact: true))
                    .keyboardShortcut(.cancelAction)
            }

            VStack(spacing: 10) {
                HStack(spacing: 22) {
                    Image(systemName: "iphone")
                        .font(.system(size: 23)).foregroundStyle(Color.blogMuted)
                    Image(systemName: "icloud.fill")
                        .font(.system(size: 39)).foregroundStyle(Color.blogPeach)
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 23)).foregroundStyle(Color.blogMuted)
                }
                .accessibilityHidden(true)
                Text(status).font(.title2.weight(.semibold))
                if syncing {
                    WorkspaceTransferProgress(title: total > 0 ? "核对草稿" : "正在同步草稿", completed: Int(inspected), total: Int(total))
                }
                Text(detail).font(.callout).foregroundStyle(Color.blogMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let lastSync {
                    Text("上次同步 · \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(Color.blogMuted)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)

            HairlineDivider()

            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("同步文件夹").fontWeight(.medium)
                    Text(folderName ?? "在 iCloud Drive 选择一个文件夹，然后在另一台设备选择同一个。")
                        .font(.caption).foregroundStyle(Color.blogMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(folderName == nil ? "选择文件夹…" : "更换文件夹…") { chooseFolder() }
                    .buttonStyle(BlogSecondaryButtonStyle(compact: true))
            }
            if let folderError {
                Text(folderError).font(.caption).foregroundStyle(Color.blogMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Toggle(isOn: Binding(get: { enabled }, set: { LBDraftCloud.shared.enabled = $0 })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("同步文章草稿").fontWeight(.medium)
                    Text("自动同步已保存的正文与草稿附件。")
                        .font(.caption).foregroundStyle(Color.blogMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .disabled(folderName == nil)

            Button {
                LBDraftCloud.shared.requestSync()
            } label: {
                HStack(spacing: 8) {
                    if syncing { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.clockwise") }
                    Text("立即同步")
                }
            }
            .buttonStyle(BlogSecondaryButtonStyle(compact: false))
            .disabled(syncing || !enabled)
        }
        .padding(24)
        .frame(width: 454)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(LBDraftCloudDidChange))) { _ in
            let cloud = LBDraftCloud.shared
            status = cloud.statusTitle
            detail = cloud.statusDetail
            lastSync = cloud.lastSync
            syncing = cloud.syncing
            inspected = cloud.inspectedDrafts
            total = cloud.totalDrafts
            enabled = cloud.enabled
            folderName = cloud.folderName
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择 iCloud Drive 同步文件夹"
        panel.message = "请在 iCloud Drive 选择与你的 iPhone 相同的文件夹。"
        panel.prompt = "选择"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try LBDraftCloud.shared.selectFolder(url)
                folderError = nil
            } catch {
                folderError = error.localizedDescription
            }
        }
    }
}
