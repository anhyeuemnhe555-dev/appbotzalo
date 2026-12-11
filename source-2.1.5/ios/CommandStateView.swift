import SwiftUI

struct CommandStateView: View {
    @EnvironmentObject private var bot: BotStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: CommandStateSnapshot?
    @State private var groupID = ""
    @State private var enabledOnly = false
    @State private var failure: String?
    @State private var request = UUID()
    @State private var refreshing = false

    private var activeSession: UUID? {
        scenePhase == .active && bot.connected ? bot.commandSessionID : nil
    }
    private var groups: [CommandStateGroup] { snapshot?.groups ?? [] }
    private var group: CommandStateGroup? { groups.first { $0.id == groupID } }

    var body: some View {
        List {
            if !bot.connected {
                Label("Chưa kết nối máy chủ.", systemImage: "wifi.slash")
                    .foregroundStyle(.secondary)
            } else if let failure {
                Section {
                    Label(failure, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                    Button("Thử lại") { Task { await refresh() } }
                        .disabled(refreshing)
                }
            } else if snapshot == nil {
                ProgressView("Đang đọc trạng thái từ máy chủ…")
            } else if groups.isEmpty {
                Text("Chưa có nhóm nào được trả về từ máy chủ.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    Picker("Nhóm Zalo", selection: $groupID) {
                        ForEach(groups) { item in
                            VStack(alignment: .leading) {
                                Text(item.title)
                                if item.title != "Nhóm \(item.id)" {
                                    Text("ID: \(item.id)").font(.caption)
                                }
                            }.tag(item.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("Chỉ hiện mục đã bật", isOn: $enabledOnly)
                }
                if let group {
                    Section {
                        if group.states.isEmpty {
                            Text("Máy chủ chưa trả trạng thái lệnh cho nhóm này.")
                                .foregroundStyle(.secondary)
                        } else if enabledOnly && group.enabledCount == 0 {
                            Text("Chưa có mục nào được bật trong nhóm này.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(group.visibleStates(enabledOnly: enabledOnly)) { state in
                                stateRow(state)
                            }
                        }
                    } header: {
                        if group.states.isEmpty {
                            Text("Trạng thái lệnh")
                        } else {
                            Text("\(group.enabledCount)/\(group.states.count) mục đang bật")
                        }
                    } footer: {
                        Text("Đây là trạng thái thực tế theo nhóm, không phải tùy chọn bật lệnh toàn bot.")
                    }
                }
            }
        }
        .navigationTitle("Lệnh bật/tắt theo nhóm")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                Task { await refresh() }
            } label: {
                Label("Tải trạng thái mới", systemImage: "arrow.clockwise")
            }.disabled(!bot.connected || refreshing)
        }
        .refreshable { await refresh() }
        .task(id: activeSession) {
            // Foreground entry / reconnect starts a fresh read; never show another bot's cached rows.
            request = UUID()
            snapshot = nil
            failure = nil
            refreshing = false
            guard activeSession != nil else {
                groupID = ""
                return
            }
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(for: .seconds(15)) }
                catch { return }
            }
        }
    }

    private func stateRow(_ state: CommandToggleState) -> some View {
        HStack(spacing: 12) {
            Image(systemName: state.enabled ? "checkmark.circle.fill" : "minus.circle")
                .font(.title3)
                .foregroundStyle(state.enabled ? Color.blue : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.title)
                if state.command != state.title {
                    Text(state.command).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(state.enabled ? "ON" : "OFF")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state.enabled ? Color.blue : Color.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(state.enabled ? "Đã bật" : "Đã tắt")
    }

    @MainActor
    private func refresh() async {
        guard let session = activeSession, !Task.isCancelled, !refreshing else { return }
        let currentRequest = UUID()
        request = currentRequest
        refreshing = true
        defer {
            if request == currentRequest { refreshing = false }
        }
        do {
            let result = try await bot.loadCommandStates()
            guard !Task.isCancelled, activeSession == session, request == currentRequest else { return }
            snapshot = result
            failure = nil
            if !result.groups.contains(where: { $0.id == groupID }) {
                groupID = result.groups.first?.id ?? ""
            }
        } catch {
            guard !Task.isCancelled, activeSession == session, request == currentRequest else { return }
            // Stale or unsupported values are unknown, never misrepresented as OFF.
            snapshot = nil
            failure = (error as? CommandStateLoadingError)?.errorDescription
                ?? "Chưa đọc được trạng thái lệnh. Thử tải lại nhé."
        }
    }
}
