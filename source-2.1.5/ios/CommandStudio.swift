import SwiftUI
import PhotosUI
import UIKit
import ImageIO
import AVFoundation
import CoreTransferable
import CryptoKit
import UniformTypeIdentifiers

struct CommandEntry: Codable, Equatable {
    var name = ""
    var enabled = false
    var reply = ""
    var guide = ""
    var image = ""
    var videoId: String? = nil
}
struct BuiltinOptions: Codable, Equatable {
    var enabled = true
    var caption = ""
    var help = ""
    var textOnly = false
    var spotify = true
    var soundcloud = true
    var menuTitle: String? = nil
    var menuFooter: String? = nil
    var menuTheme: String? = nil
    var commandReplies: [String: String]? = nil
    var bakhiRatings: [String: String]? = nil
    var bakhiHornStyle: String? = nil
    var texts: [String: String]? = nil
}
private struct BuiltinCommand: Identifiable, Equatable {
    var rawValue: String
    var name: String
    var detail: String
    var id: String { rawValue }

    static let menu = Self(rawValue: "menu", name: "!menu", detail: "Menu dạng ảnh hoặc văn bản")
    static let nhac = Self(rawValue: "nhac", name: ".nhac", detail: "Phát bài có sẵn dạng tin nhắn thoại")
    static let nhacremix = Self(rawValue: "nhacremix", name: ".nhacremix", detail: "Phát ngẫu nhiên một MP3 dạng tin nhắn thoại")
    static let icon = Self(rawValue: "icon", name: "!icon", detail: "Tạo icon từ ảnh được trả lời")
    static let ai = Self(rawValue: "ai", name: ".ai", detail: "Hỏi AI trong chat riêng")
    static let sensitivity = Self(rawValue: "donhayff", name: ".donhayff", detail: "Gợi ý độ nhạy Free Fire theo máy")
    static let allCases: [Self] = [.menu, .nhac, .nhacremix, .icon, .ai, .sensitivity]
}
struct GroupCommandInfo: Codable, Equatable, Identifiable {
    var name: String
    var detail: String
    var id: String { name }
}
struct LegacyCommandInfo: Codable, Equatable, Identifiable {
    var key: String
    var name: String
    var detail: String
    var id: String { key }
}
struct CommandTextInfo: Codable, Equatable, Identifiable {
    let id: String
    let label: String
    let standard: String
    let variables: [String]
    let surface: String?
    let limit: Int?
    let multiline: Bool?

    private enum CodingKeys: String, CodingKey { case id, label, standard, variables, surface, limit, multiline }

    init(from decoder: Decoder) throws {
        let value = try? decoder.container(keyedBy: CodingKeys.self)
        id = (try? value?.decode(String.self, forKey: .id)) ?? ""
        label = (try? value?.decode(String.self, forKey: .label)) ?? ""
        standard = (try? value?.decode(String.self, forKey: .standard)) ?? ""
        variables = (try? value?.decode([String].self, forKey: .variables)) ?? []
        // A future surface/editor type is ignored without discarding the command book.
        surface = value?.contains(.surface) == true
            ? ((try? value?.decode(String.self, forKey: .surface)) ?? "unsupported") : nil
        limit = value?.contains(.limit) == true
            ? ((try? value?.decode(Int.self, forKey: .limit)) ?? 0) : nil
        multiline = try? value?.decode(Bool.self, forKey: .multiline)
    }

    var maximum: Int { min(400, max(1, limit ?? 400)) }
    var isCardText: Bool { surface == "card" }
    var isSupported: Bool {
        (surface == nil || surface == "reply" || surface == "card")
            && (1...400).contains(limit ?? 400) && !label.isEmpty && label.utf16.count <= 160
            && standard.utf16.count <= maximum && variables.count <= 8
            && variables.allSatisfy { $0.range(of: #"^[a-z][a-zA-Z0-9]{0,31}$"#, options: .regularExpression) != nil }
            && id.range(of: #"^[A-Za-z][A-Za-z0-9_-]{0,47}$"#, options: .regularExpression) != nil
    }
}
struct ServerCommandInfo: Codable, Equatable {
    let key: String
    let name: String
    let detail: String

    private enum CodingKeys: String, CodingKey { case key, name, detail }

    init(from decoder: Decoder) throws {
        let value = try? decoder.container(keyedBy: CodingKeys.self)
        key = (try? value?.decode(String.self, forKey: .key)) ?? ""
        name = (try? value?.decode(String.self, forKey: .name)) ?? ""
        detail = (try? value?.decode(String.self, forKey: .detail)) ?? ""
    }
}
struct CommandBook: Codable, Equatable {
    var rev = "0"
    var commands: [CommandEntry] = []
    var builtins: [String: BuiltinOptions]? = nil
    var groupCommands: [GroupCommandInfo]? = nil
    var legacyCommands: [LegacyCommandInfo]? = nil
    var legacyDisabled: [String]? = nil
    var menuDescriptions: [String: String]? = nil
    var editableCommands: Bool? = nil
    var editableMenuImage: Bool? = nil
    var editableCommandReplies: Bool? = nil
    var editableCustomCommandVideo: Bool? = nil
    var soundcloudSearch: Bool? = nil
    var editableBakhiRatings: Bool? = nil
    var commandTextCatalog: [String: [CommandTextInfo]]? = nil
    var serverCommands: [ServerCommandInfo]? = nil

    func includingMissingReadMetadata(from read: Self?) -> Self {
        var value = self
        value.groupCommands = value.groupCommands ?? read?.groupCommands
        value.legacyCommands = value.legacyCommands ?? read?.legacyCommands
        value.editableCommands = value.editableCommands ?? read?.editableCommands
        value.editableMenuImage = value.editableMenuImage ?? read?.editableMenuImage
        value.editableCommandReplies = value.editableCommandReplies ?? read?.editableCommandReplies
        value.editableCustomCommandVideo = value.editableCustomCommandVideo ?? read?.editableCustomCommandVideo
        value.soundcloudSearch = value.soundcloudSearch ?? read?.soundcloudSearch
        value.editableBakhiRatings = value.editableBakhiRatings ?? read?.editableBakhiRatings
        value.commandTextCatalog = value.commandTextCatalog ?? read?.commandTextCatalog
        value.serverCommands = value.serverCommands ?? read?.serverCommands
        return value
    }
}

struct CommandStudio: View {
    @EnvironmentObject private var bot: BotStore
    @State private var book: CommandBook?
    @State private var saveFailure = ""
    @State private var baseline: CommandBook?
    @State private var builtinEditor: BuiltinCommand?
    @State private var descriptionEditor: MenuDescriptionTarget?
    @State private var editor: Int?
    @State private var showEditor = false
    @State private var confirmReload = false
    @State private var note = ""
    @State private var groupCommands: [GroupCommandInfo] = []
    @State private var scope: Scope = .all
    @State private var query = ""
    @State private var enabledOnly = false
    @State private var saving = false

    private var canAcceptServerBook: Bool {
        bot.connected && !changed && !saving && !showEditor && builtinEditor == nil && descriptionEditor == nil && !confirmReload
    }

    private enum Scope: String, CaseIterable, Identifiable {
        case all = "Tất cả", builtins = "Có sẵn", legacy = "Bot gốc", groups = "Nhóm", custom = "Lệnh riêng"
        var id: Self { self }
        var icon: String {
            switch self {
            case .all: return "square.grid.2x2"
            case .builtins: return "slider.horizontal.3"
            case .legacy: return "shippingbox"
            case .groups: return "person.2"
            case .custom: return "wand.and.stars"
            }
        }
    }
    private enum Shelf: String, CaseIterable, Identifiable {
        case utility = "Tiện ích", moderation = "Quản lý nhóm", play = "Trò chơi"
        var id: Self { self }
        var icon: String {
            switch self {
            case .utility: return "bolt.fill"
            case .moderation: return "shield.lefthalf.filled"
            case .play: return "gamecontroller.fill"
            }
        }
        var color: Color {
            switch self {
            case .utility: return .teal
            case .moderation: return .indigo
            case .play: return .purple
            }
        }
        static func forCommand(_ command: LegacyCommandInfo) -> Self {
            switch command.key.lowercased() {
            case "balo", "cauca", "hoso", "nongtrai", "pokemon", "work", "bakhi", "coin", "chon", "xucxac",
                 "hon", "ghepdoi", "tile", "tutien", "shop", "tt", "bank2", "vbank", "baicao", "bcua", "taixiu", "tx", "ott", "xd":
                return .play
            case "groupinfo", "boxinfo", "welcome", "goodbye", "warn", "canhcao", "chananh", "chanlink", "chanfile", "kick",
                 "addbot", "removebot", "mute", "adduser", "out", "qtv", "badword", "anti", "limit", "setting", "setprefix", "eventlog":
                return .moderation
            default: return .utility
            }
        }
    }

    private var changed: Bool { book != baseline }
    private var legacy: [LegacyCommandInfo] { book?.legacyCommands ?? [] }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func isLegacyEnabled(_ command: LegacyCommandInfo) -> Bool {
        !(book?.legacyDisabled ?? []).contains(command.key)
    }
    private func matches(_ commandName: String, _ otherParts: String...) -> Bool {
        let needle = normalized(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if needle.isEmpty { return true }

        let command = normalized(commandName)
        if command.contains(needle) || otherParts.contains(where: { normalized($0).contains(needle) }) {
            return true
        }

        // The same command can use . or ! depending on the Zalo conversation.
        // Match the alias on the command name only, not on its description.
        guard needle.count > 1, let prefix = needle.first, prefix == "." || prefix == "!" else { return false }
        let alias = needle.dropFirst()
        return command.drop(while: { $0 == "." || $0 == "!" }).hasPrefix(alias)
    }
    private func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
    }
    private func shows(_ section: Scope) -> Bool { scope == .all || scope == section }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            commandList
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if changed || saving { saveShelf }
        }
        .navigationTitle("Lệnh")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            Button {
                if changed { confirmReload = true } else { Task { await load() } }
            } label: { Label("Tải lại lệnh", systemImage: "arrow.clockwise") }.disabled(bot.busy || saving || !bot.connected)
        }
        .confirmationDialog("Bỏ thay đổi chưa lưu?", isPresented: $confirmReload) {
            Button("Tải lại", role: .destructive) { Task { await load() } }
        }
        .onChange(of: bot.commandBookSnapshot, initial: true) { _, latest in
            acceptAutomaticBook(latest)
        }
        .onChange(of: canAcceptServerBook) { _, ready in
            if ready { acceptAutomaticBook(bot.commandBookSnapshot) }
        }
        .sheet(item: $descriptionEditor) { target in
            MenuDescriptionEditor(target: target, input: book?.menuDescriptions?[target.id] ?? "") { value in
                guard var updated = book, var descriptions = updated.menuDescriptions else { return }
                descriptions[target.id] = value.isEmpty ? nil : value
                if descriptions == updated.menuDescriptions { return }
                updated.menuDescriptions = descriptions
                note = ""
                saveFailure = ""
                book = updated
            }
        }
        .sheet(item: $builtinEditor) { action in
            BuiltinCommandEditor(
                action: action, options: currentOptions(action),
                editableMenuImage: book?.editableMenuImage == true,
                editableCommandReplies: book?.editableCommandReplies == true,
                editableBakhiRatings: book?.editableBakhiRatings == true,
                soundcloudSearch: book?.soundcloudSearch == true,
                commandTexts: editableTextFields(action.rawValue),
                menuDescription: editableMenuDescription(for: action.name)
            ) { settings, description in
                guard var current = book else { return }
                if settings != currentOptions(action) {
                    var all = current.builtins ?? [:]
                    all[action.rawValue] = settings
                    current.builtins = all
                }
                let key = menuKey(action.name)
                if let description, !key.isEmpty, current.menuDescriptions != nil {
                    current.menuDescriptions?[key] = description.isEmpty ? nil : description
                }
                if settings.enabled != currentOptions(action).enabled && action.rawValue.hasPrefix("legacy-") {
                    let key = String(action.rawValue.dropFirst(7))
                    var disabled = Set(current.legacyDisabled ?? [])
                    if settings.enabled { disabled.remove(key) } else { disabled.insert(key) }
                    current.legacyDisabled = disabled.sorted()
                }
                note = ""
                book = current
            }
        }
        .sheet(isPresented: $showEditor) {
            let index = editor
            let current = index.flatMap { book?.commands[safeIndex: $0] } ?? CommandEntry()
            CommandEditor(entry: current, supportsVideo: book?.editableCustomCommandVideo == true,
                          saveOnFinish: !changed) { entry, saveNow in
                guard var draft = book else { return "Đã mất kết nối. Nội dung lệnh vẫn ở đây để bạn thử lại." }
                if draft.commands.enumerated().contains(where: { $0.offset != index && $0.element.name.lowercased() == entry.name }) {
                    return "Tên lệnh đã có. Chọn tên khác hoặc sửa lệnh hiện có."
                }
                if let index, draft.commands.indices.contains(index) { draft.commands[index] = entry }
                else { draft.commands.append(entry) }
                if saveNow {
                    guard !changed else { return "Đang có thay đổi khác. Đóng trình sửa và kiểm tra bản nháp trước khi lưu." }
                    return await submit(draft)
                }
                note = ""
                saveFailure = ""
                book = draft
                return nil
            }
        }
    }

    private func currentOptions(_ action: BuiltinCommand) -> BuiltinOptions {
        var options = book?.builtins?[action.rawValue] ?? BuiltinOptions()
        if action.rawValue.hasPrefix("legacy-"),
           (book?.legacyDisabled ?? []).contains(String(action.rawValue.dropFirst(7))) {
            options.enabled = false
        }
        return options
    }
    private func editableMenuDescription(for name: String) -> String? {
        let key = menuKey(name)
        guard !key.isEmpty, let descriptions = book?.menuDescriptions else { return nil }
        return descriptions[key] ?? ""
    }
    private func editableTextFields(_ key: String) -> [CommandTextInfo] {
        var seen = Set<String>()
        return (book?.commandTextCatalog?[key] ?? []).filter {
            $0.isSupported && seen.insert($0.id).inserted
        }
    }
    private func editButton(_ action: BuiltinCommand, icon: String, color: Color) -> some View {
        Button { builtinEditor = action } label: {
            HStack {
                entryBadge(action.name, detail: action == .nhac && book?.soundcloudSearch == true ? "Tìm bài trên SoundCloud" : action.detail, icon: icon, color: color)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.tint(.primary).disabled(bot.busy || saving || book == nil || (book?.editableCommands != true && !["menu", "nhac", "icon"].contains(action.rawValue)))
        .swipeActions(edge: .leading, allowsFullSwipe: false) { descriptionControl(action.name, fallback: action.detail).tint(.blue) }
        .contextMenu { descriptionControl(action.name, fallback: action.detail) }
    }

    private var canAddCommand: Bool {
        bot.connected && !bot.busy && !saving && (book?.commands.count ?? 24) < 24
    }

    private var connectionLabel: String {
        if !bot.connected { return "Chưa kết nối" }
        return book == nil ? "Đang chờ danh sách lệnh" : "Đã kết nối máy chủ"
    }

    private var commandOverview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(connectionLabel, systemImage: bot.connected && book != nil ? "checkmark.circle.fill" : "circle.dashed")
                .font(.caption.weight(.semibold))
                .foregroundStyle(bot.connected && book != nil ? Color.teal : Color.secondary)
            Text("Trung tâm lệnh")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Tìm lệnh, sửa nội dung bot gửi hoặc tạo lệnh riêng.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                editor = nil
                showEditor = true
            } label: {
                Label("Tạo lệnh mới", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(uiColor: .systemBlue))
            .disabled(!canAddCommand)
            if (book?.commands.count ?? 0) >= 24 {
                Text("Đã đạt giới hạn 24 lệnh riêng.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color(uiColor: .systemBlue).opacity(0.18))
                .allowsHitTesting(false)
        }
    }

    private var commandList: some View {
        List {
            Section {
                if scope == .all && !isSearching && !enabledOnly {
                    commandOverview
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                filters
                    .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 1, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if book != nil && book?.editableCommands != true {
                Section {
                    Text("Máy chủ chưa hỗ trợ sửa lệnh hệ thống. Lệnh riêng vẫn sửa và lưu được.")
                        .foregroundStyle(.secondary)
                }
            }
            if !note.isEmpty {
                    Label(note, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            if shows(.groups) && !isSearching && !enabledOnly {
                Section("Trạng thái trong nhóm") {
                    NavigationLink { CommandStateView() } label: {
                        Label("Xem lệnh đang bật/tắt", systemImage: "switch.2")
                    }
                    .disabled(!bot.connected)
                }
            }
            if shows(.groups) { groupSection }
            if shows(.custom) { customSection }
            if shows(.builtins) { builtinSection }
            if shows(.legacy) { legacySections }
            if scope == .all && !isSearching && !enabledOnly {
                Section("Kho ảnh và video") {
                    NavigationLink { AllCommandMediaGallery() } label: {
                        Label("Xem toàn bộ ảnh và video đã tải lên", systemImage: "photo.on.rectangle.angled")
                    }.disabled(!bot.connected)
                }
            }
            if scope == .all && !isSearching && !enabledOnly {
                Section("Tin nhắn tự động") {
                    NavigationLink { ReplyRulesView() } label: {
                        Label("Chỉnh nội dung trả lời khách", systemImage: "bubble.left.and.text.bubble.right")
                    }.disabled(!bot.connected)
                }
            }
            if (isSearching || enabledOnly) && !hasSearchResults {
                Label("Không có lệnh khớp bộ lọc.", systemImage: "magnifyingglass")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Tìm lệnh, ví dụ .welcome", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xóa tìm kiếm")
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13))
        .padding(.horizontal, 20).padding(.vertical, 6)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Scope.allCases) { choice in
                        Button {
                            scope = choice
                        } label: {
                            Label(choice.rawValue, systemImage: choice.icon)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .foregroundStyle(scope == choice ? Color.white : Color.primary)
                                .background(scope == choice ? Color(uiColor: .systemBlue) : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(scope == choice ? [.isSelected] : [])
                    }
                }
            }
            Toggle(isOn: $enabledOnly) {
                Label("Chỉ hiện lệnh đang bật", systemImage: "line.3.horizontal.decrease")
                    .font(.footnote.weight(.medium))
            }
            .tint(.indigo)
            .padding(.horizontal, 10)
            if book?.menuDescriptions != nil {
                Label("Vuốt sang phải trên lệnh để sửa mô tả menu.", systemImage: "pencil.line")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            } else if book != nil {
                Text("Cần cập nhật máy chủ để sửa mô tả menu.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            }
        }.padding(.vertical, 8)
    }

    @ViewBuilder private var legacySections: some View {
        let visible = legacy.filter {
            matches($0.name, $0.detail, menuDetail($0.name, $0.detail), Shelf.forCommand($0).rawValue) && (!enabledOnly || isLegacyEnabled($0))
        }
        if legacy.isEmpty && !isSearching && !enabledOnly {
            Section("Lệnh từ bot gốc") {
                Label(bot.connected ? "Máy chủ chưa gửi danh mục lệnh gốc." : "Kết nối máy chủ trong Tổng quan để tải lệnh.",
                      systemImage: "shippingbox")
                    .foregroundStyle(.secondary)
            }
        }
        ForEach(Shelf.allCases) { shelf in
            let commands = visible.filter { Shelf.forCommand($0) == shelf }
            if !commands.isEmpty {
                Section {
                    ForEach(commands) { command in
                        editButton(.init(rawValue: "legacy-" + command.key, name: command.name, detail: command.detail),
                                   icon: shelf.icon, color: shelf.color)
                    }
                } header: {
                    HStack {
                        Label(shelf.rawValue, systemImage: shelf.icon)
                        Spacer()
                        Text("\(commands.count)").monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
    private func groupAction(_ item: GroupCommandInfo) -> BuiltinCommand {
        let key = String(item.name.dropFirst()).lowercased()
        // Both Zalo prefixes share the same menu editor and settings key.
        if key == "menu" { return .menu }
        return .init(rawValue: "group-" + key, name: item.name, detail: item.detail)
    }
    private var visibleGroupCommands: [GroupCommandInfo] {
        groupCommands.filter { item in
            let action = groupAction(item)
            if scope == .all && action == .menu && matchingBuiltins.contains(.menu) { return false }
            return matches(item.name, item.detail, menuDetail(item.name, item.detail))
                && (!enabledOnly || book?.builtins?[action.rawValue]?.enabled != false)
        }
    }
    @ViewBuilder private var groupSection: some View {
        if !visibleGroupCommands.isEmpty {
            Section("Lệnh quản trị nhóm") {
                ForEach(visibleGroupCommands) { item in
                    let key = groupAction(item).rawValue
                    if (key == "group-onall" || key == "group-blockspam") &&
                        editableTextFields(key).isEmpty {
                        ShareLink(item: item.name) {
                            entryBadge(item.name, detail: item.detail, icon: "shield.lefthalf.filled", color: .blue)
                        }.tint(.primary)
                        .swipeActions(edge: .leading, allowsFullSwipe: false) { descriptionControl(item.name, fallback: item.detail).tint(.blue) }
                        .contextMenu { descriptionControl(item.name, fallback: item.detail) }
                    } else {
                        editButton(groupAction(item), icon: "person.2.fill", color: .indigo)
                    }
                }
            }
        }
    }
    @ViewBuilder private var customSection: some View {
        if let book {
            let visible = book.commands.indices.filter { index in
                let rule = book.commands[index]
                return matches(rule.name, "!" + rule.name, rule.guide, menuDetail(rule.name, rule.guide)) && (!enabledOnly || rule.enabled)
            }
            if !visible.isEmpty || (!isSearching && !enabledOnly) {
                Section("Lệnh riêng") {
                    if book.commands.isEmpty { Text("Chưa có lệnh riêng.").foregroundStyle(.secondary) }
                    ForEach(visible, id: \.self) { i in
                        let rule = book.commands[i]
                        Button {
                            editor = i; showEditor = true
                        } label: {
                            HStack {
                                entryBadge(rule.name.isEmpty ? "Lệnh mới" : "!" + rule.name,
                                           detail: rule.guide.isEmpty ? "Chưa có hướng dẫn" : rule.guide,
                                           icon: rule.videoId?.isEmpty == false ? "film.fill" : (rule.image.isEmpty ? "wand.and.stars" : "photo.fill"), color: .purple)
                                Spacer(minLength: 6)
                                Image(systemName: rule.enabled ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(rule.enabled ? Color.teal : Color.secondary)
                                    .accessibilityLabel(rule.enabled ? "Đang bật" : "Đang tắt")
                            }
                        }.tint(.primary)
                        .disabled(saving || bot.busy)
                        .swipeActions(edge: .leading, allowsFullSwipe: false) { descriptionControl("!" + rule.name, fallback: rule.guide).tint(.blue) }
                        .contextMenu { descriptionControl("!" + rule.name, fallback: rule.guide) }
                    }.onDelete { offsets in
                        guard !saving, !bot.busy else { return }
                        note = ""
                        self.book?.commands.remove(atOffsets: IndexSet(offsets.map { visible[$0] }))
                    }
                    if !isSearching {
                        Button { editor = nil; showEditor = true } label: {
                            Label("Thêm lệnh riêng", systemImage: "plus.circle.fill")
                        }.disabled(!canAddCommand)
                    }
                }
            }
        }
    }
    private var matchingBuiltins: [BuiltinCommand] {
        var all = BuiltinCommand.allCases
        var keys = Set(all.map(\.rawValue))
        var names = Set(all.map { menuKey($0.name) })
        names.formUnion(groupCommands.map { menuKey($0.name) })
        names.formUnion(legacy.map { menuKey($0.name) })
        names.formUnion((book?.commands ?? []).map { menuKey($0.name) })
        for item in (book?.serverCommands ?? []).prefix(40) {
            guard item.key.range(of: #"^server-[a-z][a-z0-9_-]{0,23}$"#, options: .regularExpression) != nil,
                  item.name.range(of: #"^[.!][a-z][a-z0-9_-]{0,23}$"#, options: .regularExpression) != nil,
                  !keys.contains(item.key), !names.contains(menuKey(item.name)) else { continue }
            keys.insert(item.key)
            names.insert(menuKey(item.name))
            all.append(.init(rawValue: item.key, name: item.name, detail: item.detail))
        }
        return all.filter {
            matches($0.name, $0.detail, menuDetail($0.name, $0.detail)) && (!enabledOnly ||
                (book != nil && book?.builtins?[$0.rawValue]?.enabled != false))
        }
    }
    @ViewBuilder private var builtinSection: some View {
        if !matchingBuiltins.isEmpty {
            Section("Lệnh có sẵn") {
                ForEach(matchingBuiltins) { action in
                    editButton(action, icon: "slider.horizontal.3", color: .teal)
                }
            }
        }
    }
    private var hasSearchResults: Bool {
        (shows(.legacy) && legacy.contains {
            matches($0.name, $0.detail, menuDetail($0.name, $0.detail), Shelf.forCommand($0).rawValue) && (!enabledOnly || isLegacyEnabled($0))
        }) || (shows(.groups) && !visibleGroupCommands.isEmpty)
            || (shows(.custom) && (book?.commands.contains {
                matches($0.name, "!" + $0.name, $0.guide, menuDetail($0.name, $0.guide)) && (!enabledOnly || $0.enabled)
            } ?? false))
            || (shows(.builtins) && !matchingBuiltins.isEmpty)
    }
    private func menuKey(_ name: String) -> String {
        let token = name.split(whereSeparator: { $0.isWhitespace }).first ?? ""
        return String(token.drop(while: { $0 == "." || $0 == "!" })).lowercased()
    }
    private func menuDetail(_ name: String, _ fallback: String) -> String {
        book?.menuDescriptions?[menuKey(name)] ?? fallback
    }
    private func descriptionControl(_ name: String, fallback: String) -> some View {
        let key = menuKey(name)
        return Button {
            descriptionEditor = .init(id: key, name: name, fallback: fallback)
        } label: {
            Label("Sửa mô tả", systemImage: "pencil.line")
        }
        .disabled(key.isEmpty || !bot.connected || bot.busy || saving || book?.menuDescriptions == nil)
    }
    private func entryBadge(_ name: String, detail: String, icon: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(.body, design: .monospaced).weight(.semibold)).foregroundStyle(.primary)
                Text(menuDetail(name, detail)).font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 3)
    }
    private var saveShelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !saveFailure.isEmpty {
                Label(saveFailure, systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if changed && !saving {
                Label("Có thay đổi chưa lưu", systemImage: "circle.dotted")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await save() }
            } label: {
                Group {
                    if saving { ProgressView().tint(.white).accessibilityLabel("Đang lưu") }
                    else { Label("Lưu lên máy chủ", systemImage: "checkmark.circle.fill") }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
            .disabled(!changed || bot.busy || saving || !bot.connected)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private func acceptAutomaticBook(_ value: CommandBook?) {
        guard canAcceptServerBook, let value, value != book else { return }
        book = value
        baseline = value
        groupCommands = value.groupCommands ?? []
    }
    private func applyLoaded(_ value: CommandBook) {
        book = value
        baseline = value
        note = ""
        saveFailure = ""
        groupCommands = value.groupCommands ?? []
    }
    private func load() async {
        if let value = await bot.loadCommands(), !Task.isCancelled { applyLoaded(value) }
    }
    private func save() async {
        guard let draft = book else { return }
        saveFailure = await submit(draft) ?? ""
    }
    @MainActor private func submit(_ draft: CommandBook) async -> String? {
        guard !saving, !bot.busy, bot.connected else {
            return "Chưa kết nối được máy chủ hoặc đang có thao tác khác. Thử lại sau nhé."
        }
        saving = true
        defer { saving = false }
        note = ""
        if let saved = await bot.saveCommands(draft, relativeTo: baseline) {
            applySaved(saved)
            return nil
        }
        guard bot.error.contains("Danh sách đã thay đổi"), let old = baseline else { return saveError }
        guard let latest = await bot.loadCommands() else { return saveError }
        guard let merged = combine(old: old, draft: draft, latest: latest) else {
            return "Cùng một lệnh đã thay đổi trên máy chủ. Nội dung của bạn vẫn ở đây. Giữ lại nội dung cần sửa trước khi tải lại."
        }
        if let saved = await bot.saveCommands(merged, relativeTo: latest) {
            applySaved(saved)
            return nil
        }
        return saveError
    }
    private var saveError: String {
        bot.error.isEmpty ? "Máy chủ chưa xác nhận lưu lệnh. Nội dung vẫn còn để bạn thử lại." : bot.error
    }
    private func applySaved(_ saved: CommandBook) {
        book = saved
        baseline = saved
        saveFailure = ""
        groupCommands = saved.groupCommands ?? groupCommands
        note = "Đã lưu. Bạn có thể thử lệnh trên Zalo."
    }
    private func indexed(_ values: [CommandEntry]) -> [String: CommandEntry]? {
        var result: [String: CommandEntry] = [:]
        for entry in values {
            let key = entry.name.lowercased()
            if result[key] != nil { return nil }
            result[key] = entry
        }
        return result
    }
    private func merge<V: Equatable>(_ old: [String: V], _ local: [String: V], _ remote: [String: V]) -> [String: V]? {
        var result = remote
        for key in Set(old.keys).union(local.keys) {
            let before = old[key], after = local[key], current = remote[key]
            if before == after { continue }
            if current != before && current != after { return nil }
            result[key] = after
        }
        return result
    }
    private func combine(old: CommandBook, draft: CommandBook, latest: CommandBook) -> CommandBook? {
        guard let before = indexed(old.commands), let local = indexed(draft.commands),
              let remote = indexed(latest.commands), let entries = merge(before, local, remote),
              let builtins = merge(old.builtins ?? [:], draft.builtins ?? [:], latest.builtins ?? [:]),
              let descriptions = merge(old.menuDescriptions ?? [:], draft.menuDescriptions ?? [:], latest.menuDescriptions ?? [:]) else { return nil }
        let oldDisabled = Set(old.legacyDisabled ?? [])
        let localDisabled = Set(draft.legacyDisabled ?? [])
        var disabled = Set(latest.legacyDisabled ?? [])
        for key in oldDisabled.symmetricDifference(localDisabled) {
            if localDisabled.contains(key) { disabled.insert(key) } else { disabled.remove(key) }
        }
        let mergedDisabled = draft.legacyDisabled == nil && latest.legacyDisabled == nil ? nil : disabled.sorted()
        var pending = entries
        var ordered = (draft.commands + latest.commands).compactMap { pending.removeValue(forKey: $0.name.lowercased()) }
        ordered.append(contentsOf: pending.sorted { $0.key < $1.key }.map { $0.value })
        return CommandBook(rev: latest.rev, commands: ordered, builtins: builtins.isEmpty ? nil : builtins, groupCommands: latest.groupCommands, legacyCommands: latest.legacyCommands, legacyDisabled: mergedDisabled, menuDescriptions: latest.menuDescriptions == nil ? nil : descriptions, editableCommands: latest.editableCommands, editableMenuImage: latest.editableMenuImage, editableCommandReplies: latest.editableCommandReplies, editableCustomCommandVideo: latest.editableCustomCommandVideo, soundcloudSearch: latest.soundcloudSearch, editableBakhiRatings: latest.editableBakhiRatings, commandTextCatalog: latest.commandTextCatalog, serverCommands: latest.serverCommands)
    }
}

private struct MenuDescriptionTarget: Identifiable {
    let id: String
    let name: String
    let fallback: String
}

private struct MenuDescriptionEditor: View {
    @Environment(\.dismiss) private var dismiss
    let target: MenuDescriptionTarget
    @State var input: String
    let onDone: (String) -> Void

    private var clean: String {
        input.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mô tả trên menu") {
                    Text(target.name).font(.system(.body, design: .monospaced).bold())
                    TextField("Nhập mô tả", text: $input, axis: .vertical)
                        .lineLimit(2...4)
                    Text("\(clean.utf16.count)/140 ký tự")
                        .foregroundStyle(clean.utf16.count > 140 ? Color.red : Color.secondary)
                    Text("Để trống để dùng mô tả mặc định. Không đổi cú pháp hay tin trả lời.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Xem trước") {
                    Text(clean.isEmpty ? target.fallback : clean)
                }
            }
            .navigationTitle("Sửa mô tả")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { onDone(clean); dismiss() }.disabled(clean.utf16.count > 140)
                }
            }
        }
    }
}

private extension Array {
    subscript(safeIndex index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Tapping a rendered example edits only its template; the sample itself is never saved.
private struct ReplyPreviewEditRow: View {
    let title: String
    let preview: String
    var limit = 300
    var defaultDraft = ""
    var insertToken: String? = nil
    @Binding var template: String
    @State private var isEditing = false
    @State private var draft = ""

    var body: some View {
        Button {
            draft = template.isEmpty ? defaultDraft : template
            isEditing = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Image(systemName: "pencil").imageScale(.small).foregroundStyle(.tint)
                }
                Text(verbatim: preview).foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Chạm để sửa phần chữ bot gửi")
        .sheet(isPresented: $isEditing) {
            NavigationStack {
                Form {
                    Section("Nội dung có thể sửa") {
                        TextEditor(text: $draft)
                            .frame(minHeight: 110)
                            .accessibilityLabel(title)
                        Text("\(draft.utf16.count)/\(limit) ký tự")
                            .font(.caption)
                            .foregroundStyle(draft.utf16.count > limit ? Color.red : Color.secondary)
                        if let token = insertToken {
                            if !draft.contains(token) {
                                Button("Chèn " + token) {
                                    draft += draft.isEmpty ? token : " " + token
                                }
                            }
                            Label("Giá trị thật do bot điền, không sửa được.", systemImage: "lock")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("Xóa nội dung đã nhập", role: .destructive) { draft = "" }
                    }
                }
                .navigationTitle("Sửa tin trả lời")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Hủy") { isEditing = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Xong") {
                            if !template.isEmpty || draft != defaultDraft { template = draft }
                            isEditing = false
                        }
                        .disabled(draft.utf16.count > limit)
                    }
                }
            }
        }
    }
}

private struct CommandEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var bot: BotStore
    @State var entry: CommandEntry
    let supportsVideo: Bool
    let saveOnFinish: Bool
    @State private var picker: PhotosPickerItem?
    @State private var videoPicker: PhotosPickerItem?
    @State private var chooseVideoFile = false
    @State private var pendingVideo: Data?
    @State private var note = ""
    @State private var loading = false
    @State private var showSaveError = false
    var commit: @MainActor (CommandEntry, Bool) async -> String?

    private var hasVideo: Bool { pendingVideo != nil || entry.videoId?.isEmpty == false }

    @MainActor private func finish() async {
        guard !loading, picker == nil, videoPicker == nil else { return }
        entry.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if entry.name.first == "!" || entry.name.first == "." { entry.name.removeFirst() }
        guard entry.name.range(of: "^[a-z][a-z0-9_-]{0,23}$", options: .regularExpression) != nil else {
            note = "Dùng tên từ 1 đến 24 ký tự, không dấu và không có khoảng trắng."; return
        }
        guard entry.reply.utf16.count <= 800, entry.guide.utf16.count <= 140 else {
            note = "Câu trả lời hoặc hướng dẫn quá dài."; return
        }
        guard !entry.enabled || !entry.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !entry.image.isEmpty || hasVideo else {
            note = "Thêm câu trả lời, ảnh hoặc video trước khi bật."; return
        }
        loading = true
        defer { loading = false }
        note = ""
        if let data = pendingVideo {
            guard supportsVideo else { note = "Máy chủ chưa hỗ trợ video cho lệnh riêng."; return }
            do {
                entry.videoId = try await bot.uploadCustomCommandVideo(data)
                entry.image = ""
                pendingVideo = nil
            } catch {
                note = error.localizedDescription
                showSaveError = true
                return
            }
        }
        if let error = await commit(entry, saveOnFinish) {
            note = error
            showSaveError = true
            return
        }
        dismiss()
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Cú pháp") {
                    TextField("banggia", text: $entry.name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Bật lệnh", isOn: $entry.enabled)
                    TextField("Hướng dẫn trong menu", text: $entry.guide)
                }
                Section("Nội dung bot gửi") {
                    PhotosPicker(selection: $picker, matching: .images) {
                        Label(entry.image.isEmpty ? "Chọn ảnh" : "Đổi ảnh", systemImage: "photo")
                    }.disabled(loading)
                    if supportsVideo {
                        PhotosPicker(selection: $videoPicker, matching: .videos, preferredItemEncoding: .current) {
                            Label(hasVideo ? "Đổi video từ Ảnh" : "Chọn video từ Ảnh", systemImage: "film")
                        }.disabled(loading)
                        Button { chooseVideoFile = true } label: {
                            Label("Chọn video từ Tệp", systemImage: "folder")
                        }.disabled(loading)
                        Text("Mỗi lệnh gửi tối đa một ảnh hoặc một video cùng câu trả lời. Video dài 10–40 giây, tối đa 40 MB. App chuyển MOV sang MP4 trước khi tải.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("Cập nhật máy chủ để có thể thêm video cho lệnh riêng.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !entry.image.isEmpty || hasVideo {
                        Button("Gỡ tệp đính kèm", role: .destructive) {
                            entry.image = ""; entry.videoId = supportsVideo ? "" : nil; pendingVideo = nil
                            picker = nil; videoPicker = nil; note = ""
                        }.disabled(loading)
                    }
                    if loading { ProgressView("Đang xử lý tệp…") }
                }
                Section(saveOnFinish ? "Lưu lệnh" : "Bản nháp") {
                    Text(saveOnFinish
                         ? "Bấm Lưu lên máy chủ để áp dụng lệnh ngay."
                         : "Có thay đổi khác chưa lưu. Bấm Giữ bản nháp, rồi dùng nút Lưu lên máy chủ ở danh sách lệnh.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !note.isEmpty {
                        Label(note, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Section("Xem trước · Không gửi thật") {
                    ReplyPreviewEditRow(title: "Câu trả lời · chạm để sửa",
                                        preview: entry.reply.isEmpty ? "Chưa có câu trả lời" : entry.reply,
                                        limit: 800, template: $entry.reply)
                    if let data = Data(base64Encoded: entry.image), let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                    } else if hasVideo {
                        Label(pendingVideo == nil ? "Video đã lưu" : "Video đã chọn", systemImage: "film.fill")
                    }
                }
            }
            .fileImporter(isPresented: $chooseVideoFile, allowedContentTypes: [.mpeg4Movie, .movie]) { result in
                guard supportsVideo, !loading else { return }
                switch result {
                case .success(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    loading = true
                    Task {
                        defer {
                            if scoped { url.stopAccessingSecurityScopedResource() }
                            loading = false
                        }
                        do {
                            let file = try CustomPickerMovie.capture(url)
                            applyVideo(try await file.prepareMP4())
                        } catch {
                            if !Task.isCancelled { note = CustomPickerMovie.readMessage(error) }
                        }
                    }
                case .failure(let error):
                    note = error.localizedDescription
                }
            }
            .alert("Chưa lưu được lệnh", isPresented: $showSaveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: note)
            }
            .interactiveDismissDisabled(loading)
            .navigationTitle("Sửa lệnh")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() }.disabled(loading) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveOnFinish ? "Lưu lên máy chủ" : "Giữ bản nháp") { Task { await finish() } }
                        .disabled(loading || picker != nil || videoPicker != nil)
                }
            }
            .task(id: picker) {
                guard let picker else { return }
                loading = true
                defer { loading = false; self.picker = nil }
                do {
                    guard let raw = try await picker.loadTransferable(type: Data.self), raw.count <= 16_000_000,
                          let source = CGImageSourceCreateWithData(raw as CFData, nil),
                          let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceThumbnailMaxPixelSize: 1024
                          ] as CFDictionary) else { note = "Không đọc được ảnh hoặc ảnh quá lớn."; return }
                    let image = UIImage(cgImage: cg)
                    let reduced = [0.83, 0.65, 0.48].lazy.compactMap { image.jpegData(compressionQuality: $0) }
                        .first(where: { $0.count <= 315_000 })
                    guard let reduced else { note = "Ảnh vẫn quá lớn sau khi nén."; return }
                    if !Task.isCancelled {
                        entry.image = reduced.base64EncodedString()
                        entry.videoId = supportsVideo ? "" : nil; pendingVideo = nil; note = ""
                    }
                } catch { if !Task.isCancelled { note = "Không đọc được ảnh đã chọn." } }
            }
            .task(id: videoPicker) {
                guard let videoPicker, supportsVideo else { return }
                loading = true
                defer { loading = false; self.videoPicker = nil }
                do {
                    guard let file = try await videoPicker.loadTransferable(type: CustomPickerMovie.self)
                        else { throw MediaPickerError.unreadableCustomClip }
                    applyVideo(try await file.prepareMP4())
                } catch { if !Task.isCancelled { note = CustomPickerMovie.readMessage(error) } }
            }
        }
    }
    @MainActor private func applyVideo(_ video: SelectedClip) {
        guard !Task.isCancelled else { return }
        pendingVideo = video.data
        entry.image = ""
        entry.videoId = nil
        note = ""
    }

}



enum CustomCommandVideoLimits {
    static let maxBytes = 40_000_000
    static let maxSeconds = 40.0
}

private struct SelectedClip {
    let data: Data
    static let maxBytes = 20_000_000

    static func checkDuration(at url: URL, maxSeconds: Double) async throws {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let duration = try await asset.load(.duration)
        let seconds = duration.seconds
        guard seconds.isFinite, (10.0...maxSeconds).contains(seconds) else { throw MediaPickerError.invalidDuration(maxSeconds: Int(maxSeconds)) }
    }

    static func checkDropped(_ data: Data) async throws {
        guard data.count >= 12, data.count <= maxBytes,
              data.subdata(in: 4..<8) == Data("ftyp".utf8) else { throw MediaPickerError.invalidClip }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url, options: .atomic)
        try await checkDuration(at: url, maxSeconds: 20)
    }

    static func read(from url: URL, custom: Bool = true) async throws -> SelectedClip {
        let byteLimit = custom ? CustomCommandVideoLimits.maxBytes : maxBytes
        let clipError = custom ? MediaPickerError.invalidCustomClip : MediaPickerError.invalidClip
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize,
              (12...byteLimit).contains(size) else { throw clipError }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while data.count <= byteLimit {
            guard let part = try file.read(upToCount: min(262_144, byteLimit + 1 - data.count)),
                  !part.isEmpty else { break }
            data.append(part)
        }
        guard data.count >= 12, data.count <= byteLimit,
              data.subdata(in: 4..<8) == Data("ftyp".utf8) else { throw clipError }
        try await checkDuration(at: url, maxSeconds: custom ? CustomCommandVideoLimits.maxSeconds : 20)
        return SelectedClip(data: data)
    }

}

// Capture the provider's temporary file while its URL is valid. Validate the
// media afterward so Photos cannot wrap a format or duration error.
private struct CustomPickerMovie: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .mpeg4Movie) { try capture($0.file) }
        FileRepresentation(importedContentType: .quickTimeMovie) { try capture($0.file) }
        FileRepresentation(importedContentType: .movie) { try capture($0.file) }
    }

    static func capture(_ url: URL) throws -> Self {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            throw MediaPickerError.unreadableCustomClip
        }
        defer { try? handle.close() }
        let limit = CustomCommandVideoLimits.maxBytes
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > limit {
            // Return a sentinel instead of throwing this validation error through Photos.
            return Self(data: Data())
        }
        var bytes = Data()
        while bytes.count <= limit {
            try Task.checkCancellation()
            guard let part = try handle.read(upToCount: min(262_144, limit + 1 - bytes.count)),
                  !part.isEmpty else { break }
            bytes.append(part)
        }
        if bytes.count > limit { return Self(data: Data()) }
        guard !bytes.isEmpty else { throw MediaPickerError.unreadableCustomClip }
        return Self(data: bytes)
    }

    static func readMessage(_ error: Error) -> String {
        if let error = error as? MediaPickerError { return error.localizedDescription }
        return "Không đọc được video. Nếu video ở iCloud, hãy tải về máy hoặc lưu MP4 vào Tệp rồi chọn lại."
    }

    func prepareMP4() async throws -> SelectedClip {
        try Task.checkCancellation()
        guard data.count >= 12 else {
            throw data.isEmpty ? MediaPickerError.customClipTooLarge : MediaPickerError.unreadableCustomClip
        }
        let mp4 = data.subdata(in: 4..<8) == Data("ftyp".utf8)
            && data.subdata(in: 8..<12) != Data("qt  ".utf8)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent(mp4 ? "input.mp4" : "input.mov")
        try data.write(to: input, options: .atomic)
        let asset = AVURLAsset(url: input, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let duration = try await asset.load(.duration)
        guard duration.seconds.isFinite, (10.0...CustomCommandVideoLimits.maxSeconds).contains(duration.seconds) else {
            throw MediaPickerError.invalidDuration(maxSeconds: Int(CustomCommandVideoLimits.maxSeconds))
        }
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !tracks.isEmpty else { throw MediaPickerError.unreadableCustomClip }
        if mp4 { return SelectedClip(data: data) }
        let output = directory.appendingPathComponent("converted.mp4")
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720),
              exporter.supportedFileTypes.contains(.mp4) else { throw MediaPickerError.customClipConversion }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        await withTaskCancellationHandler {
            await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
                exporter.exportAsynchronously { finished.resume() }
            }
        } onCancel: {
            exporter.cancelExport()
        }
        try Task.checkCancellation()
        guard exporter.status == .completed else { throw MediaPickerError.customClipConversion }
        return try await SelectedClip.read(from: output)
    }
}

private struct SelectedStockClip: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { source in
            let clip = try await SelectedClip.read(from: source.file, custom: false)
            return SelectedStockClip(data: clip.data)
        }
    }
}

private enum MediaPickerError: LocalizedError {
    case invalidClip, invalidCustomClip, unreadableCustomClip, customClipTooLarge, customClipConversion, invalidDuration(maxSeconds: Int), invalidPhoto
    var errorDescription: String? {
        switch self {
        case .invalidClip: return "Chọn video MP4 tối đa 20 MB."
        case .invalidCustomClip: return "Chọn video MP4 tối đa 40 MB."
        case .unreadableCustomClip: return "Không đọc được video. Hãy tải video về máy hoặc chọn MP4 từ Tệp."
        case .customClipTooLarge: return "Video vượt 40 MB. Hãy nén video rồi chọn lại."
        case .customClipConversion: return "Không chuyển được video sang MP4. Hãy chọn bản MP4 từ Tệp."
        case .invalidDuration(let maxSeconds): return "Video phải dài từ 10 đến \(maxSeconds) giây."
        case .invalidPhoto: return "Không đọc được ảnh hoặc ảnh quá lớn."
        }
    }
}

private struct CommandMediaSection: View {
    @EnvironmentObject private var bot: BotStore
    let key: String
    @State private var items: [PhotosPickerItem] = []
    @State private var pending: [PendingMedia] = []
    @State private var status = ""
    @State private var preparing = false
    @State private var sending = false
    @State private var progress = 0
    @State private var total = 0
    @State private var failed = false
    @State private var gallery: CommandMediaGallery?
    @State private var galleryLoading = false
    @State private var galleryNote = ""
    @State private var editing: CommandMediaGalleryItem?
    @State private var dropTargeted = false
    @State private var dropReady: [Int: PendingMedia] = [:]

    private struct PendingMedia: Identifiable {
        let id = UUID()
        let data: Data
        var description = ""
        var normalizedDescription: String {
            description.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    private var video: Bool { key == "vdgirl" }
    private var busy: Bool { preparing || sending }
    private var limit: Int { video ? 3 : 8 }
    private var remaining: Int { max(0, limit - pending.count) }
    private var dropType: UTType { video ? .movie : .image }
    private var overDescriptionLimit: Bool { pending.contains { $0.normalizedDescription.utf16.count > 240 } }

    var body: some View {
        Section(video ? "Kho video" : "Kho ảnh") {
            PhotosPicker(selection: $items, maxSelectionCount: max(1, remaining),
                         selectionBehavior: .ordered, matching: video ? .videos : .images,
                         preferredItemEncoding: .current) {
                Label(video ? "Chọn nhiều video" : "Chọn nhiều ảnh", systemImage: "photo.on.rectangle")
            }.disabled(busy || !bot.connected || remaining == 0)
            Label(video ? "Thả nhiều video vào đây" : "Thả nhiều ảnh vào đây",
                  systemImage: "square.and.arrow.down")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.accentColor.opacity(dropTargeted ? 0.14 : 0.04),
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor.opacity(dropTargeted ? 0.85 : 0.30),
                                      style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
                .onDrop(of: [dropType], isTargeted: $dropTargeted) { providers in
                    acceptDrop(providers)
                }
                .accessibilityHint("Các tệp vào danh sách chờ để xem lại hoặc sửa mô tả trước khi tải.")
            if !pending.isEmpty {
                ForEach($pending) { $item in
                    HStack(alignment: .top, spacing: 12) {
                        if !video, let photo = UIImage(data: item.data) {
                            Image(uiImage: photo).resizable().scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: video ? "video.fill" : "photo.fill")
                                .frame(width: 48, height: 48)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            let number = (pending.firstIndex { $0.id == item.id } ?? 0) + 1
                            Text(video ? "Video \(number)" : "Ảnh \(number)").font(.subheadline.weight(.medium))
                            TextField("Mô tả (không bắt buộc)", text: $item.description, axis: .vertical)
                                .lineLimit(1...3)
                                .accessibilityLabel(video ? "Mô tả video \(number)" : "Mô tả ảnh \(number)")
                            if item.normalizedDescription.utf16.count > 240 {
                                Text("Mô tả tối đa 240 ký tự.").font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                    .disabled(busy)
                }
                Button(video ? "Thêm \(pending.count) video vào kho" : "Thêm \(pending.count) ảnh vào kho") {
                    guard !busy else { return }
                    Task { await send() }
                }.disabled(busy || !bot.connected || overDescriptionLimit)
                Button(role: .destructive) {
                    pending = []; items = []; status = ""; failed = false
                } label: {
                    Label("Bỏ lựa chọn", systemImage: "xmark.circle")
                }.disabled(busy)
            }
            if busy {
                ProgressView(value: Double(progress), total: Double(max(1, total))) {
                    Text(sending ? "Đang tải \(progress)/\(total)" : "Đang chuẩn bị \(progress)/\(total)")
                }
            }
            if !status.isEmpty {
                Text(status).font(.footnote).foregroundStyle(failed ? Color.red : Color.secondary)
            }
            Text(video ? "Tối đa 3 video mỗi lượt. Video MP4 dài 10–20 giây, tối đa 20 MB mỗi video." : "Chọn tối đa 8 ảnh mỗi lượt. Chỉ thêm ảnh bạn có quyền chia sẻ.")
                .font(.footnote).foregroundStyle(.secondary)
            galleryContent
        }
        .task(id: bot.connected) { await refreshGallery() }
        .task(id: items) { await prepare(items) }
        .sheet(item: $editing) { item in
            CommandMediaDescriptionEditor(key: key, item: item) { value in
                guard let current = gallery else { return }
                gallery = CommandMediaGallery(items: current.items.map { old in
                    guard old.id == item.id else { return old }
                    return CommandMediaGalleryItem(id: old.id, description: value, width: old.width, height: old.height)
                }, count: current.count)
            }
        }
    }

    @ViewBuilder private var galleryContent: some View {
        if let gallery {
            HStack {
                Text("Đã tải lên (\(gallery.count))").font(.headline)
                Spacer()
                Button {
                    Task { await refreshGallery() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Tải lại danh sách tệp")
                }.buttonStyle(.borderless).disabled(galleryLoading || busy)
            }
            if gallery.items.isEmpty {
                Text(video ? "Chưa có video trong kho." : "Chưa có ảnh trong kho.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(gallery.items) { item in
                Button {
                    editing = item
                } label: {
                    HStack(spacing: 12) {
                        CommandMediaGalleryTile(key: key, item: item, size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.description.isEmpty ? "Chưa có mô tả" : item.description)
                                .lineLimit(2).foregroundStyle(.primary)
                            Text("\(item.width) × \(item.height)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "square.and.pencil").foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy || !bot.connected)
                .accessibilityHint("Mở để chỉnh mô tả")
            }
        }
        if galleryLoading { ProgressView("Đang đọc kho…") }
        if !galleryNote.isEmpty {
            Text(galleryNote).font(.footnote).foregroundStyle(.secondary)
            if bot.connected && gallery == nil {
                Button("Tải lại kho") { Task { await refreshGallery() } }
                    .disabled(galleryLoading || busy)
            }
        }
    }

    @MainActor private func refreshGallery() async {
        guard bot.connected, !galleryLoading else { return }
        galleryLoading = true; galleryNote = ""
        defer { galleryLoading = false }
        do {
            guard try await bot.supportsCommandMediaDescriptions() else {
                gallery = nil
                galleryNote = "Cập nhật bot trên máy chủ để xem kho và sửa mô tả đã lưu."
                return
            }
            let refreshed = try await bot.loadCommandMediaGallery(key)
            if !Task.isCancelled { gallery = refreshed }
        } catch {
            if !Task.isCancelled { galleryNote = "Không tải được danh sách tệp. \(error.localizedDescription)" }
        }
    }

    @MainActor private func prepare(_ selection: [PhotosPickerItem]) async {
        guard !selection.isEmpty, !busy, bot.connected, remaining > 0 else { return }
        let selected = Array(selection.prefix(remaining))
        status = ""; failed = false
        progress = 0; total = selected.count; preparing = true
        defer {
            if items == selection { items = [] }
            preparing = false
        }
        var prepared: [PendingMedia] = []
        var skipped = 0
        var lastError = ""
        for item in selected {
            guard !Task.isCancelled, items == selection else { return }
            do {
                prepared.append(PendingMedia(data: try await loadMedia(item)))
            } catch {
                guard !Task.isCancelled, items == selection else { return }
                skipped += 1
                lastError = error.localizedDescription
            }
            guard !Task.isCancelled, items == selection else { return }
            progress += 1
        }
        pending.append(contentsOf: prepared)
        if skipped > 0 {
            failed = true
            let noun = video ? "video" : "ảnh"
            status = "Đọc được \(prepared.count)/\(selected.count) \(noun). \(skipped) tệp lỗi hoặc quá lớn. \(lastError)"
        }
    }

    @MainActor private func loadMedia(_ item: PhotosPickerItem) async throws -> Data {
        if video {
            guard let clip = try await item.loadTransferable(type: SelectedStockClip.self)
                else { throw MediaPickerError.invalidClip }
            return clip.data
        }
        guard let bytes = try await item.loadTransferable(type: Data.self) else {
            throw MediaPickerError.invalidPhoto
        }
        return try normalizePhoto(bytes)
    }

    @MainActor private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard bot.connected, !busy, items.isEmpty, remaining > 0 else { return false }
        let kind = dropType
        let matches = providers.filter { $0.hasItemConformingToTypeIdentifier(kind.identifier) }
        let selected = Array(matches.prefix(remaining))
        guard !selected.isEmpty else { return false }
        let omitted = providers.count - selected.count
        preparing = true; failed = false; status = ""; dropReady = [:]
        progress = 0; total = selected.count
        // Request each drop representation synchronously within the onDrop
        // callback. The source URL is valid only inside its completion handler.
        let isVideo = video
        for (index, provider) in selected.enumerated() {
            let type = provider.registeredTypeIdentifiers.first {
                UTType($0)?.conforms(to: kind) == true
            } ?? kind.identifier
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                let data: Data?
                if let url, let handle = try? FileHandle(forReadingFrom: url) {
                    defer { try? handle.close() }
                    let cap = isVideo ? SelectedClip.maxBytes : 16_000_000
                    data = try? handle.read(upToCount: cap + 1)
                } else {
                    data = nil
                }
                Task { @MainActor in
                    var added = false
                    if let data {
                        if isVideo {
                            if (try? await SelectedClip.checkDropped(data)) != nil {
                                dropReady[index] = PendingMedia(data: data)
                                added = true
                            }
                        } else if let normalized = try? normalizePhoto(data) {
                            dropReady[index] = PendingMedia(data: normalized)
                            added = true
                        }
                    }
                    if !added { failed = true }
                    progress += 1
                    if progress == total {
                        let addedCount = dropReady.count
                        pending.append(contentsOf: (0..<total).compactMap { dropReady[$0] })
                        dropReady = [:]
                        preparing = false
                        if failed || omitted > 0 {
                            status = "Đã chuẩn bị \(addedCount)/\(total + omitted) tệp. Tệp còn lại sai loại, vượt giới hạn mỗi lượt hoặc không đạt yêu cầu thời lượng/dung lượng."
                        }
                    }
                }
            }
        }
        return true
    }

    @MainActor private func normalizePhoto(_ bytes: Data) throws -> Data {
        guard !bytes.isEmpty, bytes.count <= 16_000_000,
              let src = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                 kCGImageSourceCreateThumbnailFromImageAlways: true,
                 kCGImageSourceCreateThumbnailWithTransform: true,
                 kCGImageSourceThumbnailMaxPixelSize: 1600
              ] as CFDictionary),
              let jpg = UIImage(cgImage: image).jpegData(compressionQuality: 0.85),
              jpg.count <= 5_000_000 else { throw MediaPickerError.invalidPhoto }
        return jpg
    }

    @MainActor private func send() async {
        guard !busy, bot.connected, !pending.isEmpty, !overDescriptionLimit else { return }
        let queue = pending
        sending = true; failed = false; status = ""
        progress = 0; total = queue.count
        defer { sending = false }
        if queue.contains(where: { !$0.normalizedDescription.isEmpty }) {
            do {
                guard try await bot.supportsCommandMediaDescriptions() else {
                    failed = true
                    status = "Máy chủ chưa hỗ trợ mô tả riêng. Chưa tải tệp nào. Cập nhật bot hoặc xóa phần mô tả để tải không kèm mô tả."
                    return
                }
            } catch {
                failed = true
                status = "Chưa kiểm tra được hỗ trợ mô tả. Chưa tải tệp nào. \(error.localizedDescription)"
                return
            }
        }
        var storedCount: Int?
        var lastError = ""
        var sent = 0
        var unknown = 0
        var missingDescriptions = 0
        for item in queue {
            guard !Task.isCancelled, bot.connected else { break }
            do {
                let receipt = try await bot.uploadCommandMedia(key, data: item.data, description: item.normalizedDescription)
                storedCount = receipt.count
                sent += 1
                pending.removeAll { $0.id == item.id }
                if !item.normalizedDescription.isEmpty && receipt.descriptionStored != true {
                    missingDescriptions += 1
                    break
                }
            } catch {
                guard !Task.isCancelled else { break }
                lastError = error.localizedDescription
                if !bot.wasCommandMediaRejected(error) {
                    pending.removeAll { $0.id == item.id }
                    unknown += 1
                    break
                }
            }
            progress += 1
        }
        guard !Task.isCancelled else { return }
        if pending.isEmpty { items = [] }
        if unknown > 0 || missingDescriptions > 0 {
            failed = true
            let caution = unknown > 0
                ? "Máy chủ chưa xác nhận 1 tệp. Kiểm tra kho trước khi thêm lại."
                : "Máy chủ đã nhận tệp nhưng chưa xác nhận lưu mô tả."
            status = "Đã xác nhận \(sent)/\(queue.count) tệp. \(caution) Còn \(pending.count) mục trong danh sách."
        } else if pending.isEmpty, let storedCount {
            items = []
            status = "Đã thêm \(sent) \(video ? "video" : "ảnh"). Kho hiện có \(storedCount) tệp."
        } else {
            failed = true
            let reason = lastError.isEmpty ? "Kiểm tra kết nối máy chủ." : lastError
            status = "Đã tải \(sent)/\(queue.count). Còn \(pending.count) mục có thể thử lại. \(reason)"
        }
        if sent > 0 || unknown > 0 { await refreshGallery() }
    }
}

private struct MusicLibrarySection: View {
    let soundcloudSearch: Bool
    @EnvironmentObject private var bot: BotStore
    @State private var tracks: [String] = []
    @State private var pick = false
    @State private var selected: URL?
    @State private var title = ""
    @State private var approved = false
    @State private var busy = false
    @State private var status = ""
    var body: some View {
        Section("Kho nhạc của bot") {
            Button { pick = true } label: {
                Label("Chọn tệp MP3 hoặc M4A", systemImage: "music.note")
            }.disabled(busy || !bot.connected)
            if let selected {
                Text(selected.lastPathComponent).font(.caption)
                TextField(soundcloudSearch ? "Tên bài để gõ sau .nhac local" : "Tên bài để gõ sau .nhac", text: $title)
                Toggle("Mình có quyền chia sẻ bản audio này", isOn: $approved)
                Button("Thêm vào kho nhạc") { Task { await save(selected) } }
                    .disabled(busy || !bot.connected || !approved || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.utf16.count > 100)
            }
            if busy { ProgressView() }
            ForEach(tracks, id: \.self) { item in
                Text((soundcloudSearch ? ".nhac local " : ".nhac ") + item)
                    .textSelection(.enabled)
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
            Text("Tối đa 16 MB mỗi tệp. Chỉ tải lên bản bạn có quyền chia sẻ.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task(id: bot.connected) { if bot.connected { await refresh() } else { tracks = []; selected = nil } }
        .fileImporter(isPresented: $pick, allowedContentTypes: [.audio]) { result in
            do {
                let file = try result.get()
                guard ["mp3", "m4a"].contains(file.pathExtension.lowercased()) else {
                    status = "Hãy chọn tệp MP3 hoặc M4A."; return
                }
                selected = file
                title = file.deletingPathExtension().lastPathComponent
                approved = false; status = ""
            } catch { status = error.localizedDescription }
        }
    }
    @MainActor private func refresh() async {
        do { tracks = try await bot.musicTracks(); status = "" }
        catch { status = "Không đọc được kho nhạc. Kiểm tra kết nối hoặc cập nhật bot trên máy chủ." }
    }
    @MainActor private func save(_ file: URL) async {
        guard !busy, approved else { return }
        busy = true; defer { busy = false }
        do {
            try await bot.addMusicTrack(title: title.trimmingCharacters(in: .whitespacesAndNewlines), file: file)
            selected = nil; title = ""; approved = false
            await refresh()
        } catch { status = error.localizedDescription }
    }
}

private struct RemixDocumentRequest: Identifiable {
    let id = UUID()
    let onFiles: ([URL]) -> Void
}

private struct RemixDocumentPicker: UIViewControllerRepresentable {
    let completed: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio, .data, .item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(completed: completed) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completed: ([URL]) -> Void
        private var finished = false
        init(completed: @escaping ([URL]) -> Void) { self.completed = completed }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish([])
        }

        private func finish(_ urls: [URL]) {
            guard !finished else { return }
            finished = true
            completed(urls)
        }
    }
}

private struct RemixLibrarySection: View {
    @EnvironmentObject private var bot: BotStore
    @State private var tracks: [String] = []
    @State private var pending: [Track] = []
    @State private var dropResults: [Int: ImportResult] = [:]
    @State private var dropWaiting = 0
    @State private var dropBatch: UUID?
    @Binding var picker: RemixDocumentRequest?
    @State private var targeted = false
    @State private var approved = false
    @State private var preparing = false
    @State private var busy = false
    @State private var uploading = ""
    @State private var status = ""
    @State private var issues: [String] = []
    private let batchLimit = 6

    private final class Staged: Sendable {
        let url: URL
        init(url: URL) { self.url = url }
        deinit { try? FileManager.default.removeItem(at: url) }
    }
    private struct Track: Identifiable, Sendable {
        let id = UUID()
        let filename: String
        let staged: Staged
    }
    private struct ImportResult: Sendable {
        var track: Track? = nil
        var error: String? = nil
    }
    private enum ImportError: LocalizedError {
        case wrongType, badData, unreadable, temporary
        var errorDescription: String? {
            switch self {
            case .wrongType: return "Không phải tệp MP3."
            case .badData: return "Không đọc được dữ liệu MP3 hợp lệ."
            case .unreadable: return "Không đọc được tệp. Nếu tệp ở iCloud, tải về máy rồi chọn lại."
            case .temporary: return "Không lưu được bản tạm. Kiểm tra dung lượng trên iPhone."
            }
        }
    }
    private var remaining: Int { max(0, batchLimit - pending.count) }
    private var canChoose: Bool { !busy && !preparing && dropWaiting == 0 && remaining > 0 }

    var body: some View {
        Section("Kho MP3 · .nhacremix") {
            Button {
                guard canChoose, picker == nil else { return }
                issues = []
                status = ""
                picker = RemixDocumentRequest(onFiles: prepare)
            } label: {
                Label("Chọn nhiều MP3 từ Tệp", systemImage: "folder")
            }
            .buttonStyle(.borderless)
            .disabled(!canChoose || picker != nil)
            Label("Kéo thả nhiều tệp MP3 vào đây", systemImage: "square.and.arrow.down")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.accentColor.opacity(targeted ? 0.16 : 0.04), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor.opacity(targeted ? 0.85 : 0.30),
                                      style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .onDrop(of: [UTType.mp3, .audio, .fileURL, .data, .item], isTargeted: $targeted) { providers in
                    acceptDrop(providers)
                }
                .accessibilityHint("Tệp được đưa vào danh sách chờ, chưa tải lên ngay.")
            Text("Trong Tệp, bấm Mở để đưa MP3 vào danh sách chờ. Sau đó xác nhận quyền chia sẻ và bấm Thêm vào kho.")
                .font(.footnote).foregroundStyle(.secondary)
            if !pending.isEmpty {
                ForEach(pending) { item in
                    HStack {
                        Label(item.filename, systemImage: "music.note").lineLimit(2)
                        Spacer()
                        Button {
                            pending.removeAll { $0.id == item.id }
                            approved = false
                        } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.borderless)
                            .disabled(busy || preparing || dropWaiting > 0)
                            .accessibilityLabel("Bỏ " + item.filename)
                    }
                }
                Toggle("Mình có quyền chia sẻ các tệp này", isOn: $approved)
                    .disabled(busy || preparing || dropWaiting > 0)
                Button("Thêm \(pending.count) tệp vào kho") { Task { await save() } }
                    .disabled(busy || preparing || dropWaiting > 0 || !bot.connected || !approved)
                if !bot.connected {
                    Text("Tệp đã chuẩn bị, nhưng chưa tải. Kết nối máy chủ để tiếp tục.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if preparing || dropWaiting > 0 { ProgressView("Đang chuẩn bị MP3 từ Tệp…") }
            if busy { ProgressView(uploading.isEmpty ? "Đang tải MP3…" : uploading) }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
            ForEach(Array(issues.enumerated()), id: \.offset) { row in
                Text(row.element).font(.caption).foregroundStyle(.red)
            }
            if !tracks.isEmpty {
                Text("Đã tải lên (\(tracks.count))").font(.headline)
                ForEach(tracks, id: \.self) { item in
                    Text(item).font(.subheadline).textSelection(.enabled)
                }
            }
            Text("Tối đa \(batchLimit) tệp chờ, dung lượng mỗi MP3 theo giới hạn máy chủ. Gõ .nhacremix để bot chọn ngẫu nhiên một bài.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task(id: bot.connected) {
            if bot.connected {
                if let error = await refresh(), !Task.isCancelled { issues.append(error) }
            } else {
                tracks = []
                approved = false
            }
        }

    }

    @MainActor private func prepare(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard canChoose else {
            status = "Danh sách chờ đã đủ hoặc app đang xử lý. Hãy thử lại sau."
            return
        }
        let selected = Array(files.prefix(remaining))
        preparing = true; approved = false; issues = []; status = ""
        // Retain picker-issued scopes before the importer callback returns.
        let sources = selected.map { ($0, $0.startAccessingSecurityScopedResource()) }
        Task {
            let results = await Task.detached(priority: .userInitiated) {
                sources.map { url, access in
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    return Self.stage(url, suggestedName: nil, coordinated: false)
                }
            }.value
            defer { preparing = false }
            finishSelection(results, offered: files.count)
        }
    }

    nonisolated private static func safeName(_ original: String) -> String {
        let normalized = original.precomposedStringWithCanonicalMapping
        let basename = normalized.lowercased().hasSuffix(".mp3") ? String(normalized.dropLast(4)) : normalized
        var visible = ""
        for scalar in basename.unicodeScalars where scalar.value != 47 && scalar.value != 92 &&
            scalar.properties.generalCategory != .control && scalar.properties.generalCategory != .format {
            visible.unicodeScalars.append(scalar)
        }
        let cleaned = visible.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned.isEmpty ? "Remix" : cleaned
        if base.utf16.count <= 96 { return base + ".mp3" }
        // Keep recognizable names and a stable suffix so distinct long files
        // with the same visible prefix do not collide in the server catalogue.
        var prefix = ""
        for c in base {
            if (prefix + String(c)).utf16.count > 85 { break }
            prefix.append(c)
        }
        let hash = SHA256.hash(data: Data(base.utf8)).prefix(4)
            .map { String(format: "%02x", $0) }.joined()
        return prefix.trimmingCharacters(in: .whitespacesAndNewlines) + "-" + hash + ".mp3"
    }

    nonisolated private static func validateAndCopyMP3(_ source: URL, to temporary: URL) throws {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey])
        guard values.isRegularFile == true else { throw ImportError.wrongType }
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        // Read just an MP3 header. The server decides the maximum upload size.
        guard let header = try handle.read(upToCount: 16), header.count == 16,
              header.prefix(3) == Data("ID3".utf8) ||
              (header[0] == 255 && (header[1] & 224) == 224) else { throw ImportError.badData }
        do {
            // Copy on disk, not to memory, even when the user selects several large files.
            try FileManager.default.copyItem(at: source, to: temporary)
        } catch {
            throw ImportError.temporary
        }
    }

    nonisolated private static func stage(_ url: URL, suggestedName: String?, coordinated: Bool) -> ImportResult {
        let original = suggestedName ?? url.lastPathComponent
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("bot-zalo-remix-" + UUID().uuidString + ".mp3", isDirectory: false)
        do {
            guard url.isFileURL else { throw ImportError.wrongType }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if coordinated {
                var underlying: NSError?
                var result: Result<Void, Error>?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &underlying) { source in
                    result = Result { try validateAndCopyMP3(source, to: temporary) }
                }
                if let underlying { throw underlying }
                guard let result else { throw ImportError.unreadable }
                try result.get()
            } else {
                try validateAndCopyMP3(url, to: temporary)
            }
            return ImportResult(track: Track(filename: safeName(original), staged: Staged(url: temporary)))
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            let explanation = (error as? ImportError)?.localizedDescription ?? ImportError.unreadable.localizedDescription
            return ImportResult(error: (original.isEmpty ? "Tệp đã chọn" : original) + ": " + explanation)
        }
    }

    @MainActor private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard canChoose, !providers.isEmpty else { return false }
        let selected = Array(providers.prefix(remaining))
        let batch = UUID()
        dropBatch = batch
        dropWaiting = selected.count
        dropResults = [:]
        status = ""; issues = []; approved = false
        for (index, provider) in selected.enumerated() {
            Self.importProvider(provider) { result in
                Task { @MainActor in
                    finishDrop(index, result: result, offered: providers.count, batch: batch)
                }
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(35))
            guard !Task.isCancelled, dropBatch == batch else { return }
            for index in selected.indices where dropResults[index] == nil {
                finishDrop(index, result: ImportResult(error: "Tệp chưa được nhà cung cấp chuyển tới. Hãy tải về iPhone rồi chọn lại."),
                           offered: providers.count, batch: batch)
            }
        }
        return true
    }

    nonisolated private static func importProvider(_ provider: NSItemProvider, completion: @escaping (ImportResult) -> Void) {
        let name = provider.suggestedName
        let provided = provider.registeredTypeIdentifiers
        // Use the concrete registered identifiers, including application/octet-stream / public.data.
        let ranked = provided.filter { UTType($0)?.conforms(to: .audio) == true } +
                     provided.filter { $0 != UTType.fileURL.identifier && UTType($0)?.conforms(to: .audio) != true }
        var seen = Set<String>()
        let candidates = Array((ranked + [UTType.mp3.identifier, UTType.data.identifier]).filter {
            seen.insert($0).inserted && provider.hasItemConformingToTypeIdentifier($0)
        }.prefix(6))
        func tryFile(_ index: Int, last: ImportResult? = nil) {
            if index < candidates.count {
                _ = provider.loadFileRepresentation(forTypeIdentifier: candidates[index]) { url, _ in
                    guard let url else { tryFile(index + 1, last: last); return }
                    // Apple may delete its temporary copy when this callback returns.
                    let result = stage(url, suggestedName: name, coordinated: false)
                    if result.track != nil {
                        completion(result)
                    } else {
                        tryFile(index + 1, last: result)
                    }
                }
                return
            }
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
                completion(last ?? ImportResult(error: (name ?? "Tệp đã thả") + ": không đọc được MP3 từ Tệp."))
                return
            }
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                guard let url, url.isFileURL else {
                    completion(last ?? ImportResult(error: (name ?? "Tệp đã thả") + ": không nhận được đường dẫn tệp."))
                    return
                }
                completion(stage(url, suggestedName: name, coordinated: true))
            }
        }
        tryFile(0)
    }

    @MainActor private func finishDrop(_ index: Int, result: ImportResult, offered: Int, batch: UUID) {
        guard dropBatch == batch, dropResults[index] == nil else { return }
        dropResults[index] = result
        dropWaiting -= 1
        guard dropWaiting == 0 else { return }
        let results = dropResults.keys.sorted().compactMap { dropResults[$0] }
        dropResults = [:]
        dropBatch = nil
        finishSelection(results, offered: offered)
    }

    @MainActor private func finishSelection(_ results: [ImportResult], offered: Int) {
        let added = results.compactMap(\.track)
        pending.append(contentsOf: added)
        issues = results.compactMap(\.error)
        if results.count < offered { issues.append("Bỏ qua \(offered - results.count) tệp không phù hợp hoặc vượt giới hạn mỗi lượt.") }
        status = "Đã chuẩn bị \(added.count)/\(offered) tệp; chưa tải lên."
    }

    @MainActor private func refresh() async -> String? {
        do {
            tracks = try await bot.remixTracks()
            return nil
        } catch {
            return "Không đọc được kho remix: " + error.localizedDescription
        }
    }

    @MainActor private func save() async {
        guard !busy, !preparing, dropWaiting == 0, bot.connected, approved else { return }
        busy = true; defer { busy = false; uploading = "" }
        let queue = pending
        var saved = 0
        issues = []
        for (index, item) in queue.enumerated() {
            guard !Task.isCancelled, bot.connected else { break }
            uploading = "Đang tải \(index + 1)/\(queue.count): \(item.filename)"
            do {
                try await bot.addRemixTrack(filename: item.filename, file: item.staged.url)
                pending.removeAll { $0.id == item.id }
                saved += 1
            } catch {
                if bot.wasCommandMediaRejected(error) {
                    issues.append(item.filename + ": " + error.localizedDescription)
                } else {
                    issues.append("Chưa xác nhận \(item.filename): \(error.localizedDescription). Kiểm tra kho trước khi tải lại.")
                    break
                }
            }
        }
        status = "Máy chủ đã xác nhận \(saved)/\(queue.count) tệp."
        approved = false
        if let error = await refresh() { issues.append(error) }
    }
}

private struct AllCommandMediaGallery: View {
    @EnvironmentObject private var bot: BotStore
    @State private var galleries: [String: CommandMediaGallery] = [:]
    @State private var problems: [String: String] = [:]
    @State private var loading = false
    @State private var editing: Selection?
    @State private var removal: Selection?
    @State private var removing = false
    @State private var removalError: String?
    private let shelves = ["anhgirl", "anhsexygirl", "vdgirl"]
    private struct Selection: Identifiable {
        let key: String
        let item: CommandMediaGalleryItem
        var id: String { key + ":" + item.id }
    }
    var body: some View {
        galleryList
            .listStyle(.insetGrouped)
            .navigationTitle("Kho đã tải lên")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await refresh() }
            .toolbar {
                Button { Task { await refresh() } } label: {
                    Label("Tải lại kho", systemImage: "arrow.clockwise")
                }
                .disabled(loading || !bot.connected)
            }
            .task(id: bot.connected) { await refreshForConnection() }
            .sheet(item: $editing, content: descriptionSheet)
            .alert("Xóa khỏi kho?", isPresented: removalPrompt, presenting: removal) { item in
                Button("Xóa", role: .destructive) { Task { await remove(item) } }
                Button("Hủy", role: .cancel) {}
            } message: { _ in
                Text("Bot sẽ không gửi tệp này nữa. Các bản sao khác vẫn được giữ.")
            }
    }

    private var galleryList: some View {
        List {
            if bot.connected {
                if loading { ProgressView("Đang tải kho…") }
                if removing { ProgressView("Đang xóa…") }
                if let removalError { Text(removalError).foregroundStyle(.secondary) }
                ForEach(shelves, id: \.self) { key in shelf(key) }
            } else {
                Label("Kết nối bot để xem kho đã tải lên.", systemImage: "wifi.slash")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func shelf(_ key: String) -> some View {
        let group = galleries[key]
        let heading = group.map { "." + key + " (" + String($0.count) + ")" } ?? "." + key
        return Section {
            if let group {
                if group.items.isEmpty {
                    Text(key == "vdgirl" ? "Chưa có video trong kho." : "Chưa có ảnh trong kho.")
                        .foregroundStyle(.secondary)
                }
                ForEach(group.items) { item in row(key: key, item: item) }
            }
            if let problem = problems[key] {
                Text(problem).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text(heading)
        }
    }

    private func row(key: String, item: CommandMediaGalleryItem) -> some View {
        HStack {
            editButton(key: key, item: item)
            if galleries[key]?.canDelete == true {
                Button {
                    removal = Selection(key: key, item: item)
                } label: {
                    Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .accessibilityLabel("Xóa khỏi kho")
            }
        }
        .disabled(removing || loading)
    }

    private func editButton(key: String, item: CommandMediaGalleryItem) -> some View {
        Button {
            editing = Selection(key: key, item: item)
        } label: {
            HStack(spacing: 12) {
                CommandMediaGalleryTile(key: key, item: item, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.description.isEmpty ? "Thêm mô tả" : item.description).lineLimit(2)
                    Text("\(item.width) × \(item.height)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "square.and.pencil").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading)
        .accessibilityHint("Mở để thêm hoặc sửa mô tả")
    }

    private func descriptionSheet(_ selection: Selection) -> some View {
        CommandMediaDescriptionEditor(key: selection.key, item: selection.item) { saved in
            updateDescription(saved, selection: selection)
        }
    }

    private var removalPrompt: Binding<Bool> {
        Binding(get: { removal != nil }, set: { if !$0 { removal = nil } })
    }

    @MainActor private func remove(_ selection: Selection) async {
        guard !removing, !loading, bot.connected else { return }
        removing = true
        removalError = nil
        defer { removing = false }
        do {
            try await bot.deleteCommandMedia(selection.key, id: selection.item.id)
            if let gallery = galleries[selection.key] {
                let remaining = gallery.items.filter { $0.id != selection.item.id }
                galleries[selection.key] = CommandMediaGallery(items: remaining, count: remaining.count, canDelete: gallery.canDelete)
            }
            await refresh()
        } catch {
            removalError = "Chưa xác nhận xóa: " + error.localizedDescription
            await refresh()
        }
    }

    private func updateDescription(_ saved: String, selection: Selection) {
        guard let gallery = galleries[selection.key] else { return }
        var items = gallery.items
        guard let index = items.firstIndex(where: { $0.id == selection.item.id }) else { return }
        items[index].description = saved
        galleries[selection.key] = CommandMediaGallery(items: items, count: gallery.count, canDelete: gallery.canDelete)
    }

    @MainActor private func refreshForConnection() async {
        if bot.connected { await refresh() }
        else {
            editing = nil
            galleries = [:]
            problems = [:]
        }
    }
    @MainActor private func refresh() async {
        guard !loading, bot.connected else { return }
        loading = true
        defer { loading = false }
        var next: [String: CommandMediaGallery] = [:]
        var issues: [String: String] = [:]
        for key in shelves {
            guard !Task.isCancelled, bot.connected else { return }
            do { next[key] = try await bot.loadCommandMediaGallery(key) }
            catch { issues[key] = "Không tải được kho .\(key). \(error.localizedDescription)" }
        }
        guard !Task.isCancelled, bot.connected else { return }
        galleries = next
        problems = issues
    }
}

private struct CommandMediaGalleryTile: View {
    @EnvironmentObject private var bot: BotStore
    let key: String
    let item: CommandMediaGalleryItem
    let size: CGFloat
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: key == "vdgirl" ? "video.fill" : "photo.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(Color.secondary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
        .task(id: item.id) {
            guard key != "vdgirl", image == nil,
                  let bytes = await bot.commandMediaThumbnail(key, id: item.id),
                  !Task.isCancelled else { return }
            image = UIImage(data: bytes)
        }
    }
}

private struct CommandMediaDescriptionEditor: View {
    @EnvironmentObject private var bot: BotStore
    @Environment(\.dismiss) private var dismiss
    let key: String
    let item: CommandMediaGalleryItem
    let onSaved: (String) -> Void
    @State private var description: String
    @State private var busy = false
    @State private var error = ""

    init(key: String, item: CommandMediaGalleryItem, onSaved: @escaping (String) -> Void) {
        self.key = key
        self.item = item
        self.onSaved = onSaved
        self._description = State(initialValue: item.description)
    }
    private var normalized: String {
        description.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    CommandMediaGalleryTile(key: key, item: item, size: 88)
                    TextField("Mô tả (không bắt buộc)", text: $description, axis: .vertical)
                        .lineLimit(2...6)
                        .disabled(busy)
                    Text("\(normalized.utf16.count)/240").font(.caption)
                        .foregroundStyle(normalized.utf16.count > 240 ? Color.red : Color.secondary)
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
                } footer: {
                    Text("Bot gửi mô tả cùng đúng tệp này. Xóa nội dung để bỏ mô tả.")
                }
            }
            .navigationTitle(key == "vdgirl" ? "Mô tả video" : "Mô tả ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { Task { await save() } }
                        .disabled(busy || !bot.connected || normalized.utf16.count > 240 || normalized == item.description)
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    @MainActor private func save() async {
        guard !busy, bot.connected, normalized.utf16.count <= 240 else { return }
        busy = true; error = ""
        defer { busy = false }
        do {
            let saved = try await bot.updateCommandMediaDescription(key, id: item.id, description: normalized)
            onSaved(saved)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct BuiltinCommandEditor: View {
    @Environment(\.dismiss) private var dismiss
    let action: BuiltinCommand
    @State var options: BuiltinOptions
    let editableMenuImage: Bool
    let editableCommandReplies: Bool
    let editableBakhiRatings: Bool
    let soundcloudSearch: Bool
    let commandTexts: [CommandTextInfo]
    @State var menuDescription: String?
    @State private var remixPicker: RemixDocumentRequest?
    @State private var sampleBakhiScore = 112.0

    private struct BakhiBand: Identifiable {
        let id: String
        let minimum: Int
        let maximum: Int
        let standard: String
        var rangeLabel: String { "\(minimum)–\(maximum)" }
        static let all: [Self] = [
            .init(id: "low", minimum: 0, maximum: 20, standard: "Ẩn tu, chờ ngày xuất sơn"),
            .init(id: "rising", minimum: 21, maximum: 40, standard: "Bá khí đang tích tụ"),
            .init(id: "steady", minimum: 41, maximum: 60, standard: "Khí chất bắt đầu lên"),
            .init(id: "high", minimum: 61, maximum: 80, standard: "Hào quang áp đảo"),
            .init(id: "elite", minimum: 81, maximum: 100, standard: "Trùm cuối"),
            .init(id: "super", minimum: 101, maximum: 120, standard: "Siêu cấp bá khí")
        ]
    }
    private enum BakhiHornStyle: String, CaseIterable, Identifiable {
        case neon, gold, off
        var id: Self { self }
        var label: String {
            switch self {
            case .neon: return "Neon"
            case .gold: return "Vàng"
            case .off: return "Không có"
            }
        }
    }
    private struct BakhiHorns: Shape {
        func path(in rect: CGRect) -> Path {
            var result = Path()
            for mirrored in [false, true] {
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: (mirrored ? 1 - x : x) * rect.width + rect.minX, y: y * rect.height + rect.minY)
                }
                result.move(to: point(0.32, 0.93))
                result.addQuadCurve(to: point(0.06, 0.04), control: point(0.06, 0.64))
                result.addQuadCurve(to: point(0.45, 0.76), control: point(0.17, 0.36))
                result.closeSubpath()
            }
            return result
        }
    }
    private var editedHornStyle: BakhiHornStyle {
        guard editableBakhiRatings else { return .neon }
        return BakhiHornStyle(rawValue: options.bakhiHornStyle ?? "") ?? .neon
    }
    private var hornStyleBinding: Binding<BakhiHornStyle> {
        Binding(get: { editedHornStyle }, set: { style in
            guard editableBakhiRatings else { return }
            options.bakhiHornStyle = style == .neon ? nil : style.rawValue
        })
    }
    private var hornColor: Color { editedHornStyle == .gold ? .yellow : .cyan }
    private var showsBakhiHorns: Bool { bakhiScore > 100 && editedHornStyle != .off }
    private var isBakhi: Bool { action.rawValue == "legacy-bakhi" }
    private var bakhiScore: Int { Int(sampleBakhiScore.rounded()) }
    private var selectedBakhiBand: BakhiBand {
        BakhiBand.all.first { ($0.minimum ... $0.maximum).contains(bakhiScore) } ?? BakhiBand.all[0]
    }
    private func bakhiRatingText(_ band: BakhiBand) -> String {
        guard editableBakhiRatings else { return band.standard }
        let stored = options.bakhiRatings?[band.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? band.standard : stored
    }
    private func bakhiRating(_ band: BakhiBand) -> Binding<String> {
        Binding(get: { options.bakhiRatings?[band.id] ?? "" }, set: { newValue in
            guard editableBakhiRatings else { return }
            var ratings = options.bakhiRatings ?? [:]
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            ratings[band.id] = cleaned.isEmpty ? nil : cleaned
            options.bakhiRatings = ratings.isEmpty ? nil : ratings
        })
    }
    private var bakhiRatingsTooLong: Bool {
        isBakhi && editableBakhiRatings && (options.bakhiRatings?.values.contains { $0.utf16.count > 160 } ?? false)
    }

    private var isStatusOnlyGroupCommand: Bool {
        ["group-onall", "group-blockspam"].contains(action.rawValue)
    }
    private var cleanMenuDescription: String? {
        menuDescription.map { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
    }
    private var menuDescriptionBinding: Binding<String> {
        Binding(get: { menuDescription ?? "" }, set: { menuDescription = $0 })
    }
    private var isGroupSwitch: Bool {
        ["legacy-welcome", "legacy-goodbye", "legacy-chananh", "legacy-chanlink", "legacy-chanfile", "legacy-chantuc", "legacy-onall"].contains(action.rawValue)
    }
    private var hasSeparateEventCaption: Bool {
        ["legacy-welcome", "legacy-goodbye"].contains(action.rawValue)
    }
    private var commandCaptionIsSupported: Bool {
        [BuiltinCommand.menu, .icon, .ai].contains(action)
            || ["legacy-bakhi", "legacy-canhcao", "group-addbot"].contains(action.rawValue)
    }
    private var captionLimit: Int { hasSeparateEventCaption ? 160 : 300 }
    private var configuredCaption: String {
        options.caption.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var eventCaptionTitle: String {
        action.rawValue == "legacy-welcome" ? "Khi có thành viên mới vào nhóm" : "Khi có thành viên rời nhóm"
    }
    private var eventCaptionPreview: String {
        if action.rawValue == "legacy-welcome" {
            let head = configuredCaption.isEmpty ? "👋 Chào mừng thành viên mới!" : configuredCaption
            return head + "\n@Thành viên mới"
        }
        return configuredCaption.isEmpty ? "👋 Có thành viên vừa rời nhóm." : configuredCaption
    }
    private var commandCaptionPreview: String {
        if isBakhi {
            let fallback = "\(bakhiScore)/100\n\(bakhiRatingText(selectedBakhiBand))"
            guard !configuredCaption.isEmpty else { return fallback }
            return configuredCaption.contains("{diem}")
                ? configuredCaption.replacingOccurrences(of: "{diem}", with: String(bakhiScore))
                : configuredCaption + "\n" + fallback
        }
        if action.rawValue == "legacy-canhcao", !configuredCaption.isEmpty {
            return configuredCaption.replacingOccurrences(of: "{solan}", with: "2")
        }
        if !configuredCaption.isEmpty { return configuredCaption }
        if action == .menu && options.textOnly { return "Bảng lệnh" }
        if action == .icon { return "Icon 512 × 512" }
        return "Đang dùng nội dung mặc định của bot."
    }
    private var commandCaptionPreviewTitle: String {
        if action == .menu { return "Chữ đi kèm menu · chạm để sửa" }
        if action == .ai { return "Lời mở đầu · chạm để sửa" }
        if action.rawValue == "legacy-bakhi" { return "Tin nhắn kèm thẻ .bakhi · chạm để sửa" }
        if action.rawValue == "legacy-canhcao" { return "Phần chữ cảnh báo · chạm để sửa" }
        return "Tin bot gửi · chạm để sửa"
    }
    private var helpPreview: String {
        let saved = options.help.trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isEmpty { return saved }
        if action == .nhac {
            return soundcloudSearch
                ? "Gõ .nhac tên bài để tìm trên SoundCloud. Gõ .nhac local tên bài để nghe bản có sẵn."
                : "Gõ .nhac tên bài để nghe bản có sẵn."
        }
        if action == .icon { return "Hãy trả lời trực tiếp một ảnh rồi gõ !icon." }
        if action == .ai { return "Gõ .ai <câu hỏi về shop>. Ví dụ: .ai Shop mở cửa mấy giờ?" }
        if action == .sensitivity {
            return "Gõ .donhayff <tên máy>. Ví dụ: .donhayff iPhone 18 Pro | 200 | duo hoặc .donhayff Android | 200\nChọn 100 hoặc 200 theo mức tối đa trong game. Bỏ trống thì dùng 200."
        }
        return "Đang dùng hướng dẫn mặc định của bot."
    }
    private var commandCaptionDraft: String {
        action.rawValue == "legacy-bakhi" && configuredCaption.isEmpty
            ? "🐉 ĐỘ BÁ KHÍ: {diem}/100" : ""
    }
    private func phasePreview(_ phase: String, active: Bool) -> String {
        let raw = options.commandReplies?[phase]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let state = (phase == "status" ? "Đang " : "Đã ") + (active ? "bật" : "tắt")
        if raw.isEmpty {
            let subject: String
            switch action.rawValue {
            case "legacy-chananh": subject = "chặn ảnh"
            case "legacy-chanlink": subject = "chặn liên kết"
            case "legacy-chanfile": subject = "chặn tệp"
            case "legacy-chantuc": subject = "chặn lời tục"
            case "legacy-onall": subject = "bảo vệ nhóm"
            default: subject = action.name
            }
            if phase == "status" {
                return subject + (active ? " đang bật." : " đang tắt.")
            }
            let location = subject.hasPrefix(".") ? " cho nhóm này." : " trong nhóm này."
            return state + " " + subject + location
        }
        return raw.contains("{trangthai}") ? raw.replacingOccurrences(of: "{trangthai}", with: state) : raw + "\n" + state + "."
    }
    private func commandReply(_ key: String) -> Binding<String> {
        Binding(get: { options.commandReplies?[key] ?? "" }, set: { newValue in
            var replies = options.commandReplies ?? [:]
            replies[key] = newValue.isEmpty ? nil : newValue
            options.commandReplies = replies.isEmpty ? nil : replies
        })
    }
    private func outgoingText(_ id: String) -> Binding<String> {
        Binding(get: { options.texts?[id] ?? "" }, set: { newValue in
            var texts = options.texts ?? [:]
            let value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            texts[id] = value.isEmpty ? nil : value
            options.texts = texts.isEmpty ? nil : texts
        })
    }
    private func preservesTokens(_ def: CommandTextInfo, _ value: String) -> Bool {
        guard value.utf16.count <= def.maximum else { return false }
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        let disallowed = def.multiline == true
            ? #"[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]"#
            : #"[\u0000-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]"#
        guard (!def.isCardText || value.range(of: disallowed, options: .regularExpression) == nil),
              let regex = try? NSRegularExpression(pattern: #"\{([a-z][a-zA-Z0-9]{0,31})\}"#) else { return false }
        let matches = regex.matches(in: value, range: NSRange(value.startIndex..., in: value))
        let keys = matches.compactMap { match in Range(match.range(at: 1), in: value).map { String(value[$0]) } }
        return keys.sorted() == def.variables.sorted()
    }
    private func bakhiCardSample(_ id: String, fallback: String) -> String {
        guard let field = commandTexts.first(where: { $0.isCardText && $0.id == id }) else { return fallback }
        let custom = options.texts?[id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (custom.isEmpty ? field.standard : custom)
            .replacingOccurrences(of: "{diem}", with: String(bakhiScore))
            .replacingOccurrences(of: "{ten}", with: "Người bạn tag")
    }
    private var invalidCommandTexts: Bool {
        commandTexts.contains { !preservesTokens($0, options.texts?[$0.id] ?? "") }
    }
    private var replyTooLong: Bool {
        options.commandReplies?.values.contains { $0.utf16.count > 300 } ?? false
    }
    private var variableKey: String? {
        switch action.rawValue {
        case "legacy-bakhi": return "{diem}"
        case "legacy-canhcao": return "{solan}"
        default: return nil
        }
    }
    private var variableLabel: String {
        action.rawValue == "legacy-bakhi" ? "Điểm do bot tính" : "Số lần bot ghi nhận"
    }
    private var menuTitle: Binding<String> {
        Binding(get: { options.menuTitle ?? "" }, set: { options.menuTitle = $0.isEmpty ? nil : $0 })
    }
    private var menuFooter: Binding<String> {
        Binding(get: { options.menuFooter ?? "" }, set: { options.menuFooter = $0.isEmpty ? nil : $0 })
    }
    private var menuTheme: Binding<String> {
        Binding(get: { options.menuTheme ?? "midnight" }, set: { options.menuTheme = $0 })
    }
    let commit: (BuiltinOptions, String?) -> Void

    private let glassInk = Color(red: 0.20, green: 0.24, blue: 0.30)

    /// A low white glint and upward graphite edge give the ink a glass bevel.
    private func bakhiGlassLettering(_ value: String, font: Font, prominent: Bool = false) -> some View {
        Text(verbatim: value)
            .font(font)
            .foregroundStyle(LinearGradient(colors: [
                Color.white.opacity(0.98),
                Color.white.opacity(0.92),
                Color(red: 0.86, green: 0.89, blue: 0.92)
            ], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.44), radius: 0.7, x: 0.4, y: 1.0)
            .shadow(color: glassInk.opacity(prominent ? 0.29 : 0.18), radius: 0.4, x: -0.2, y: -0.55)
    }

    @ViewBuilder private var bakhiPreviewSections: some View {
        Section("Thẻ .bakhi") {
            HStack(spacing: 14) {
                ZStack(alignment: .top) {
                    bakhiGlassLettering("NB", font: .headline.weight(.black))
                        .frame(width: 56, height: 56)
                        .background(.black.opacity(0.55), in: Circle())
                        .overlay { Circle().strokeBorder(.white, lineWidth: 1.7) }
                    if showsBakhiHorns {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 0))
                            path.addLine(to: CGPoint(x: 23, y: 18))
                            path.addLine(to: CGPoint(x: 28, y: 28))
                            path.addLine(to: CGPoint(x: 4, y: 23))
                            path.closeSubpath()
                            path.move(to: CGPoint(x: 68, y: 0))
                            path.addLine(to: CGPoint(x: 45, y: 18))
                            path.addLine(to: CGPoint(x: 40, y: 28))
                            path.addLine(to: CGPoint(x: 64, y: 23))
                            path.closeSubpath()
                        }
                        .fill(LinearGradient(colors: hornStyleBinding.wrappedValue == .gold
                            ? [Color(red: 1, green: 0.78, blue: 0.38), Color(red: 0.95, green: 0.62, blue: 0.29)]
                            : [Color(red: 0.33, green: 0.77, blue: 0.96), Color(red: 0.66, green: 0.55, blue: 0.87)],
                            startPoint: .leading, endPoint: .trailing))
                        .frame(width: 68, height: 28)
                        .offset(y: -14)
                    }
                }
                .frame(width: 68, height: 56)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 7) {
                    bakhiGlassLettering(bakhiCardSample("cardMember", fallback: "Người bạn tag"), font: .title3.weight(.black))
                    bakhiGlassLettering(bakhiCardSample("cardScore", fallback: "\(bakhiScore)/100"), font: .title2.weight(.black).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.62)
                    bakhiGlassLettering(bakhiRatingText(selectedBakhiBand), font: .caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 17)
                .padding(.vertical, 19)
                .background(.black.opacity(0.60), in: RoundedRectangle(cornerRadius: 27))
                .overlay { RoundedRectangle(cornerRadius: 27).strokeBorder(.white.opacity(0.62), lineWidth: 0.7) }
            }
            .padding(13)
            .background {
                GeometryReader { proxy in
                    Image("BakhiBackdrop").resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped().blur(radius: 3, opaque: true)
                }
                .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            Slider(value: $sampleBakhiScore, in: 0...120, step: 1)
                .accessibilityLabel("Chọn điểm minh họa, không thay đổi điểm của bot")
                .accessibilityValue("\(bakhiScore) trên 100")
            if editableBakhiRatings {
                Picker("Sừng avatar trên 100 điểm", selection: hornStyleBinding) {
                    ForEach(BakhiHornStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
            }
            Text("Thanh trượt thử từ 0–120; chỉ đổi mẫu trên màn hình này. Điểm thật và ảnh thành viên do bot tự điền.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        Section("Nhận xét theo mức điểm") {
            if !editableBakhiRatings {
                Text("Máy chủ chưa hỗ trợ lưu nhận xét. Bạn vẫn có thể xem các mức mặc định.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(BakhiBand.all) { band in
                let name = band.id == "super" ? band.rangeLabel + " · Siêu cấp bá khí" : band.rangeLabel + " điểm"
                if editableBakhiRatings {
                    ReplyPreviewEditRow(title: name, preview: bakhiRatingText(band),
                                        limit: 160, template: bakhiRating(band))
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: band.standard)
                    }
                }
            }
            if editableBakhiRatings {
                Text("Chạm để sửa từng nhận xét. Để trống để dùng mặc định. Tối đa 160 ký tự mỗi mức.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func textSection(_ title: String, fields: [CommandTextInfo]) -> some View {
        Section(title) {
            ForEach(fields) { item in
                let configured = options.texts?[item.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                ReplyPreviewEditRow(title: item.label, preview: configured.isEmpty ? item.standard : configured,
                                    limit: item.maximum, defaultDraft: item.standard,
                                    insertToken: item.variables.count == 1 ? item.variables.first.map { "{" + $0 + "}" } : nil,
                                    template: outgoingText(item.id))
                if !item.variables.isEmpty {
                    Label(item.variables.map { "{" + $0 + "}" }.joined(separator: " · "), systemImage: "lock")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("Để trống dùng mặc định. Các biến mẫu được bot thay bằng giá trị thật.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let description = cleanMenuDescription {
                    Section("Mô tả trên menu") {
                        TextField("Dùng mô tả mặc định", text: menuDescriptionBinding, axis: .vertical)
                            .lineLimit(2...4)
                        Text("\(description.utf16.count)/140 ký tự")
                            .font(.caption).foregroundStyle(description.utf16.count > 140 ? Color.red : Color.secondary)
                        Text("Để trống để dùng mô tả mặc định. Mục này không đổi cú pháp lệnh.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section(action == .nhac && soundcloudSearch ? "Tìm bài trên SoundCloud" : action.detail) {
                    if action == .sensitivity {
                        Text("Bot gửi một ảnh độ nhạy, không kèm tin nhắn khi có tên máy. Bạn chỉnh được hướng dẫn khi gõ thiếu tên máy.").font(.footnote).foregroundStyle(.secondary)
                    } else if commandTexts.isEmpty && !isGroupSwitch && !commandCaptionIsSupported && !hasSeparateEventCaption {
                        Text("App chưa hỗ trợ chỉnh nội dung bot gửi cho lệnh này.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if isStatusOnlyGroupCommand {
                        Text("Chỉ sửa chữ; bật hoặc tắt riêng trong từng nhóm Zalo.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if action.rawValue != "group-removebot" {
                        Toggle("Bật lệnh", isOn: $options.enabled)
                    } else {
                        Text("Luôn bật để bạn có thể gỡ bot khỏi nhóm.").foregroundStyle(.secondary)
                    }
                    if commandCaptionIsSupported {
                        ReplyPreviewEditRow(title: commandCaptionPreviewTitle,
                                            preview: commandCaptionPreview, limit: captionLimit,
                                            defaultDraft: commandCaptionDraft, insertToken: variableKey, template: $options.caption)
                    }
                    if isBakhi {
                        Text("Sửa chữ gửi kèm thẻ ở trên. Bạn cũng có thể chỉnh riêng nhận xét theo từng mức điểm ở bên dưới.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let marker = variableKey {
                        Label(variableLabel + " · ví dụ " + (isBakhi ? "\(bakhiScore)/100" : "2"),
                              systemImage: "lock").font(.footnote)
                        Text("Số trên chỉ minh họa. Giữ " + marker + " để bot tự điền kết quả thật.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if action == .menu {
                        Toggle("Gửi menu dạng chữ thay vì ảnh", isOn: $options.textOnly)
                        Text("Câu này khác với tiêu đề và chân trang in trong ảnh menu.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if action == .nhac || action == .icon || action == .ai || action == .sensitivity {
                        ReplyPreviewEditRow(title: "Hướng dẫn khi nhập thiếu · chạm để sửa",
                                            preview: helpPreview, template: $options.help)
                        if action == .nhac {
                            Text(soundcloudSearch
                                 ? "Chọn bài bằng số trong tin nhắn riêng. Bot gửi thẻ có liên kết nghe trên SoundCloud. Kho MP3/M4A vẫn dùng qua .nhac local."
                                 : "Bot gửi bản âm thanh có sẵn trên máy chủ, không gửi link tìm kiếm.").font(.footnote)
                        } else if action == .icon {
                            Text("Ảnh icon lấy từ ảnh bạn trả lời trong Zalo. Mục này chỉ sửa chữ đi kèm, không thay ảnh gốc.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                let cards = commandTexts.filter(\.isCardText)
                let replies = commandTexts.filter { !$0.isCardText }
                if !cards.isEmpty { textSection("Chữ trong thẻ HTML", fields: cards) }
                if !replies.isEmpty { textSection("Các câu bot có thể gửi", fields: replies) }
                if invalidCommandTexts {
                    Text("Kiểm tra độ dài, ký tự và giữ nguyên các biến nằm trong ngoặc nhọn.")
                        .font(.footnote).foregroundStyle(.red)
                }
                if action == .nhac { MusicLibrarySection(soundcloudSearch: soundcloudSearch) }
                if action == .nhacremix { RemixLibrarySection(picker: $remixPicker) }
                if isBakhi { bakhiPreviewSections }
                if hasSeparateEventCaption {
                    Section(eventCaptionTitle) {
                        ReplyPreviewEditRow(title: "Xem trước · chạm để sửa", preview: eventCaptionPreview,
                                            limit: captionLimit, template: $options.caption)
                        Text(action.rawValue == "legacy-welcome"
                             ? "Chỉ sửa lời chào. Bot tự thêm @tên người mới; không cần nhập vào ô trên. Để trống để dùng mẫu mặc định."
                             : "Để trống để dùng mẫu mặc định.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Text("\(options.caption.utf16.count)/\(captionLimit) ký tự · Tin sự kiện không tự thu hồi.")
                            .font(.caption)
                            .foregroundStyle(options.caption.utf16.count > captionLimit ? Color.red : Color.secondary)
                    }
                }
                if isGroupSwitch {
                    Section("Tin bot trả lời khi gõ lệnh") {
                        if editableCommandReplies {
                            ReplyPreviewEditRow(title: "Khi xem trạng thái · ví dụ đang bật",
                                                preview: phasePreview("status", active: true), insertToken: "{trangthai}",
                                                template: commandReply("status"))
                            ReplyPreviewEditRow(title: "Sau khi bật thành công", preview: phasePreview("on", active: true),
                                                insertToken: "{trangthai}", template: commandReply("on"))
                            ReplyPreviewEditRow(title: "Sau khi tắt thành công", preview: phasePreview("off", active: false),
                                                insertToken: "{trangthai}", template: commandReply("off"))
                            Text("Để trống để dùng câu mặc định. {trangthai} là kết quả thật, ví dụ “Đang bật” hoặc “Đã tắt”. Tối đa 300 ký tự mỗi câu.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("Máy chủ chưa hỗ trợ sửa các tin trả lời này. Cập nhật bot trên VPS rồi tải lại danh sách lệnh.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if ["legacy-anhgirl", "legacy-anhsexygirl", "legacy-vdgirl"].contains(action.rawValue) {
                    CommandMediaSection(key: String(action.rawValue.dropFirst(7)))
                }
                if action == .menu {
                    Section("Nội dung trong ảnh") {
                        if options.textOnly {
                            Text("Đang gửi menu dạng chữ. Tắt chế độ đó để chỉnh tiêu đề, chân trang và màu của ảnh.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if editableMenuImage {
                            ReplyPreviewEditRow(title: "Tiêu đề ảnh · chạm để sửa", preview: options.menuTitle ?? "Đang dùng tiêu đề mặc định",
                                                limit: 48, template: menuTitle)
                            ReplyPreviewEditRow(title: "Chữ cuối ảnh · chạm để sửa", preview: options.menuFooter ?? "Đang dùng chữ cuối ảnh mặc định",
                                                limit: 90, template: menuFooter)
                            Picker("Màu ảnh", selection: menuTheme) {
                                Text("Xanh đêm").tag("midnight")
                                Text("Than chì").tag("graphite")
                                Text("Tím trầm").tag("plum")
                            }
                            Text("Tên và mô tả lấy từ danh sách lệnh bot đang bật. Bấm Xong, rồi Lưu lên máy chủ.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("Máy chủ hiện tại chưa hỗ trợ sửa chữ và màu trong ảnh menu.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .sheet(item: $remixPicker) { request in
                RemixDocumentPicker { urls in
                    request.onFiles(urls)
                    remixPicker = nil
                }
                .ignoresSafeArea()
            }
            .navigationTitle("Chỉnh " + action.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { commit(options, cleanMenuDescription); dismiss() }
                        .disabled((cleanMenuDescription?.utf16.count ?? 0) > 140 || invalidCommandTexts || replyTooLong || bakhiRatingsTooLong || ((commandCaptionIsSupported || hasSeparateEventCaption) && options.caption.utf16.count > captionLimit) || options.help.utf16.count > 300
                                  || (options.menuTitle?.utf16.count ?? 0) > 48
                                  || (options.menuFooter?.utf16.count ?? 0) > 90)
                }
            }
        }
    }
}
