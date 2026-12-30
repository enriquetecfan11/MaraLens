import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Almacenamiento local persistente: archivos en Application Support/MaraMedia y un índice JSON.
/// No conoce Meta DAT ni la interfaz.
@Observable
final class MediaStore {
    private(set) var items: [MediaItem] = []
    private(set) var loadError: String?

    @ObservationIgnored private let root: URL
    @ObservationIgnored private let thumbsDir: URL
    @ObservationIgnored private let indexURL: URL
    @ObservationIgnored private let thumbCache = NSCache<NSUUID, UIImage>()

    init(root: URL? = nil) {
        let base = root ?? URL.applicationSupportDirectory.appending(path: "MaraMedia", directoryHint: .isDirectory)
        self.root = base
        thumbsDir = base.appending(path: "thumbs", directoryHint: .isDirectory)
        indexURL = base.appending(path: "index.json")
        do {
            try FileManager.default.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
            var values = URLResourceValues(); values.isExcludedFromBackup = false
            var dir = base; try? dir.setResourceValues(values)
        } catch {
            loadError = "No se pudo preparar el almacenamiento: \(error.localizedDescription)"
        }
        load()
    }

    // MARK: - Consulta

    func url(for item: MediaItem) -> URL { root.appending(path: item.fileName) }
    func items(of kind: MediaKind?) -> [MediaItem] { kind.map { k in items.filter { $0.kind == k } } ?? items }
    var totalBytes: Int64 { items.reduce(0) { $0 + $1.byteSize } }

    /// Reserva nombre de archivo para que un grabador escriba directamente.
    func reserveFile(kind: MediaKind) -> (id: UUID, url: URL) {
        let id = UUID()
        return (id, root.appending(path: "\(id.uuidString).\(kind.fileExtension)"))
    }

    // MARK: - Altas

    /// Guarda una foto tal cual llega (JPEG o HEIC), detectando el formato real.
    @discardableResult
    func addPhoto(data: Data, date: Date = .now) async throws -> MediaItem {
        let id = UUID()
        let ext = Self.photoExtension(for: data)
        let name = "\(id.uuidString).\(ext)"
        let url = root.appending(path: name)
        let size = try await Self.writePhoto(data, to: url)
        let item = MediaItem(id: id, kind: .photo, fileName: name, createdAt: date, byteSize: Int64(data.count),
                             width: size?.width, height: size?.height, duration: nil, hasAudio: nil)
        insert(item)
        return item
    }

    /// Registra un archivo de vídeo o audio ya escrito en `reserveFile`.
    @discardableResult
    func addFile(id: UUID, kind: MediaKind, url: URL, duration: Double, width: Int? = nil, height: Int? = nil,
                 hasAudio: Bool? = nil, date: Date = .now) throws -> MediaItem {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        guard bytes > 0 else { throw MediaError.unreadable }
        let item = MediaItem(id: id, kind: kind, fileName: url.lastPathComponent, createdAt: date, byteSize: bytes,
                             width: width, height: height, duration: duration, hasAudio: hasAudio)
        insert(item)
        return item
    }

    func setTranscript(_ text: String?, locale: String?, for id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].transcript = text
        items[i].transcriptLocale = locale
        persist()
        DebugConsole.post("media: transcripción \(text == nil ? "eliminada" : "guardada (\(text?.count ?? 0) caracteres)")", "media")
    }

    func delete(_ item: MediaItem) {
        DebugConsole.post("media: eliminado \(item.kind.rawValue) \(item.fileName)", "media")
        try? FileManager.default.removeItem(at: url(for: item))
        try? FileManager.default.removeItem(at: thumbURL(item))
        thumbCache.removeObject(forKey: item.id as NSUUID)
        items.removeAll { $0.id == item.id }
        persist()
    }

    // MARK: - Miniaturas

    func thumbnail(for item: MediaItem) async -> UIImage? {
        guard item.kind != .audio else { return nil }
        if let cached = thumbCache.object(forKey: item.id as NSUUID) { return cached }
        let source = url(for: item), thumb = thumbURL(item), kind = item.kind
        let data = await Self.loadOrMakeThumbnail(source: source, thumb: thumb, kind: kind)
        guard let data, let image = UIImage(data: data) else { return nil }
        thumbCache.setObject(image, forKey: item.id as NSUUID)
        return image
    }

    private func thumbURL(_ item: MediaItem) -> URL { thumbsDir.appending(path: "\(item.id.uuidString).jpg") }

    // MARK: - Índice

    private func insert(_ item: MediaItem) {
        items.insert(item, at: 0)
        items.sort { $0.createdAt > $1.createdAt }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        do {
            let decoded = try JSONDecoder().decode([MediaItem].self, from: data)
            // Descarta entradas cuyo archivo ya no existe.
            items = decoded.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
                .sorted { $0.createdAt > $1.createdAt }
            if items.count != decoded.count { persist() }
        } catch {
            loadError = "El índice de la biblioteca está dañado."
        }
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            loadError = "No se pudo guardar el índice: \(error.localizedDescription)"
        }
    }

    // MARK: - Trabajo fuera del hilo principal

    nonisolated private static func photoExtension(for data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source).map({ $0 as String }),
              let ext = UTType(type)?.preferredFilenameExtension else { return "jpg" }
        return ext
    }

    @concurrent
    private static func writePhoto(_ data: Data, to url: URL) async throws -> (width: Int, height: Int)? {
        try data.write(to: url, options: .atomic)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        // Con orientación EXIF 5…8 el ancho y el alto visibles se intercambian.
        if let o = props[kCGImagePropertyOrientation] as? Int, (5...8).contains(o) { return (h, w) }
        return (w, h)
    }

    @concurrent
    private static func loadOrMakeThumbnail(source: URL, thumb: URL, kind: MediaKind) async -> Data? {
        if let cached = try? Data(contentsOf: thumb) { return cached }
        let image: CGImage?
        switch kind {
        case .photo:
            guard let src = CGImageSourceCreateWithURL(source as CFURL, nil) else { return nil }
            image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 360,
            ] as CFDictionary)
        case .video:
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 360, height: 360)
            image = try? await generator.image(at: .zero).image
        case .audio:
            return nil
        }
        guard let image, let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.7) else { return nil }
        try? data.write(to: thumb, options: .atomic)
        return data
    }
}
