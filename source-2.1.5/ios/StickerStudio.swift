import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct StickerPNG: FileDocument {
    static var readableContentTypes: [UTType] { [.png] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct StickerCheckerboard: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 16
            let dark = colorScheme == .dark
            let low = Color(white: dark ? 0.19 : 0.86)
            let high = Color(white: dark ? 0.28 : 0.96)
            for row in 0..<Int(ceil(size.height / cell)) {
                for col in 0..<Int(ceil(size.width / cell)) {
                    let rect = CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color((row + col).isMultiple(of: 2) ? low : high))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct StickerStudio: View {
    @Environment(\.colorScheme) private var scheme
    @State private var photo: PhotosPickerItem?
    @State private var source: UIImage?
    @State private var output: UIImage?
    @State private var document: StickerPNG?
    @State private var exporting = false
    @State private var busy = false
    @State private var failure = ""
    @State private var saved = false

    private var accent: Color {
        scheme == .dark ? Color(red: 0.35, green: 0.90, blue: 0.94) : Color(red: 0.00, green: 0.37, blue: 0.42)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("XỬ LÝ TRÊN IPHONE", systemImage: "lock.shield")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                    Text("Tạo sticker từ ảnh").font(.title2.bold())
                    Text("Chọn ảnh, tạo PNG rồi lưu vào Tệp. Ảnh không được tải lên máy chủ.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)

                panel {
                    Text("1. Chọn ảnh").font(.headline)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(LocalizedStringKey(source == nil ? "Chọn ảnh" : "Đổi ảnh"), systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(busy || exporting)

                    if busy { ProgressView("Đang mở ảnh…") }
                    if let source {
                        Image(uiImage: source)
                            .resizable().scaledToFit()
                            .frame(maxHeight: 168).frame(maxWidth: .infinity)
                            .accessibilityLabel("Ảnh nguồn")
                    }

                    Button(action: createSticker) {
                        Label("Tạo sticker PNG", systemImage: "square.on.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(source == nil || busy || exporting)
                }

                if let output {
                    panel {
                        Label("2. Sticker đã sẵn sàng", systemImage: "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(accent)
                        Text("PNG · 512 × 512 px").font(.subheadline).foregroundStyle(.secondary)
                        ZStack {
                            StickerCheckerboard()
                            Image(uiImage: output)
                                .resizable().scaledToFit()
                                .accessibilityLabel("Xem trước sticker đã tạo")
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .frame(maxWidth: .infinity)
                        Button { exporting = true } label: {
                            Label("Lưu PNG vào Tệp", systemImage: "folder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(exporting || busy)
                        if saved {
                            Label("Đã lưu PNG.", systemImage: "checkmark")
                                .font(.footnote.weight(.semibold)).foregroundStyle(accent)
                        }
                    }
                }

                if !failure.isEmpty {
                    Label(failure, systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(.red)
                }

                Text("Ô caro chỉ để nhìn phần trong suốt và không xuất hiện trong PNG. App giữ nguyên nền có sẵn của ảnh và không tạo icon app hay ID sticker Zalo.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
            .padding(16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Sticker Studio")
        .navigationBarTitleDisplayMode(.inline)
        .tint(accent)
        .onChange(of: photo) { _, next in
            guard let next, !busy else { return }
            busy = true
            Task { await load(next) }
        }
        .fileExporter(
            isPresented: $exporting,
            document: document,
            contentType: .png,
            defaultFilename: "Sticker-512"
        ) { result in
            switch result {
            case .success: saved = true
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    failure = "Không lưu được PNG. Thử chọn thư mục khác."
                }
            }
        }
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(accent.opacity(0.15), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    @MainActor
    private func load(_ item: PhotosPickerItem) async {
        failure = ""
        defer { busy = false; photo = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let imageSource = CGImageSourceCreateWithData(data as CFData, nil) else {
                failure = "Không đọc được ảnh này."
                return
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1536,
            ]
            guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
                failure = "Không đọc được ảnh này."
                return
            }
            source = UIImage(cgImage: thumbnail)
            output = nil
            document = nil
            saved = false
        } catch {
            failure = "Không tải được ảnh. Hãy thử chọn lại."
        }
    }

    @MainActor
    private func createSticker() {
        guard let source, source.size.width > 0, source.size.height > 0 else { return }
        failure = ""
        let side: CGFloat = 512
        let scale = min(side / source.size.width, side / source.size.height)
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let frame = CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let rendered = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            source.draw(in: frame)
        }
        guard let bytes = rendered.pngData() else {
            failure = "Không tạo được PNG. Hãy thử một ảnh khác."
            return
        }
        saved = false
        output = rendered
        document = StickerPNG(data: bytes)
    }
}
