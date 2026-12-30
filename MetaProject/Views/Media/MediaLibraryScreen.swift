import SwiftUI

func clockText(_ seconds: Double) -> String {
    let t = max(0, Int(seconds.rounded()))
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}

/// Biblioteca: fotos, vídeos y audios guardados en el dispositivo, con filtros por tipo.
struct MediaLibraryScreen: View {
    let media: MediaCenter
    let camera: CameraViewModel

    @State private var filter: MediaKind?
    @State private var showRecorder = false
    @State private var pendingDelete: MediaItem?

    private var store: MediaStore { media.store }
    private var visible: [MediaItem] { store.items(of: filter) }
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: MaraSpace.xs)]

    var body: some View {
        NavigationStack {
            VStack(spacing: MaraSpace.s) {
                toolbarRow
                if let error = store.loadError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(MaraFont.caption).foregroundStyle(MaraColor.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if visible.isEmpty { emptyState } else { grid }
            }
            .padding(.horizontal, MaraSpace.l)
            .padding(.top, MaraSpace.s)
            .background(MaraColor.background.ignoresSafeArea())
            .tabBarInset()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaItem.self) { item in
                MediaDetailView(item: item, media: media)
            }
        }
        .onChange(of: filter) { _, new in DebugConsole.tap("biblioteca: filtro \(new?.rawValue ?? "todo")") }
        .animation(.smooth, value: filter)
        .animation(.smooth, value: store.items.count)
        .sheet(isPresented: $showRecorder) { AudioRecorderSheet(media: media, camera: camera) }
        .confirmationDialog("¿Eliminar este archivo?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible, presenting: pendingDelete) { item in
            Button("Eliminar", role: .destructive) { DebugConsole.tap("biblioteca: confirmar eliminar"); store.delete(item) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in Text("Se borrará de este dispositivo. No se puede deshacer.") }
    }

    // MARK: - Filtros

    private var toolbarRow: some View {
        VStack(spacing: MaraSpace.xs) {
            HStack(spacing: MaraSpace.s) {
                Picker("Tipo", selection: $filter) {
                    Text("Todo").tag(MediaKind?.none)
                    Text("Fotos").tag(MediaKind?.some(.photo))
                    Text("Vídeos").tag(MediaKind?.some(.video))
                    Text("Audios").tag(MediaKind?.some(.audio))
                }
                .pickerStyle(.segmented)
                Button { DebugConsole.tap("biblioteca: abrir grabador de audio"); showRecorder = true } label: {
                    Image(systemName: media.audio.isBusy ? "waveform.circle.fill" : "mic.badge.plus")
                        .font(.system(size: 19))
                        .foregroundStyle(media.audio.isBusy ? MaraColor.danger : MaraColor.accentText)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Grabar audio")
            }
            HStack {
                Text("\(visible.count) elementos").font(MaraFont.caption).monospacedDigit()
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: store.totalBytes, countStyle: .file))
                    .font(MaraFont.caption).monospacedDigit()
            }
            .foregroundStyle(MaraColor.textSecondary)
        }
    }

    // MARK: - Contenido

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: MaraSpace.xs) {
                ForEach(visible) { item in
                    NavigationLink(value: item) { MediaCell(item: item, store: store) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            ShareLink(item: store.url(for: item)) { Label("Compartir", systemImage: "square.and.arrow.up") }
                            Button("Eliminar", systemImage: "trash", role: .destructive) { DebugConsole.tap("biblioteca: eliminar (menú)"); pendingDelete = item }
                        }
                }
            }
            .padding(.bottom, MaraSpace.s)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var emptyState: some View {
        let (title, message, icon): (String, String, String) = switch filter {
        case .photo?: ("Sin fotos", "Las fotos que hagas con las gafas se guardan aquí.", "photo")
        case .video?: ("Sin vídeos", "Graba el vídeo en directo desde Inicio y aparecerá aquí.", "video")
        case .audio?: ("Sin audios", "Graba audio con el micrófono de las gafas con el botón de arriba.", "waveform")
        case nil: ("Biblioteca vacía", "Fotos, vídeos y audios de tus gafas, guardados en este iPhone.", "photo.on.rectangle")
        }
        StateView(kind: .idle, title: title, message: message, systemImage: icon)
            .frame(maxHeight: .infinity)
    }
}

// MARK: - Celda

private struct MediaCell: View {
    let item: MediaItem
    let store: MediaStore
    @State private var thumbnail: UIImage?

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                ZStack {
                    MaraColor.surface
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFill().transition(.opacity)
                    } else {
                        Image(systemName: icon).font(.system(size: 22, weight: .light)).foregroundStyle(MaraColor.accentText)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) { badge }
            .clipShape(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
            .task(id: item.id) { thumbnail = await store.thumbnail(for: item) }
            .animation(.smooth, value: thumbnail != nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }

    private var icon: String {
        switch item.kind {
        case .photo: "photo"
        case .video: "video"
        case .audio: "waveform"
        }
    }

    @ViewBuilder
    private var badge: some View {
        if item.transcript != nil {
            Image(systemName: "text.bubble.fill").font(.system(size: 10)).foregroundStyle(MaraColor.onAccent)
                .padding(4).background(MaraColor.accent, in: Circle()).padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        if item.kind != .photo, let d = item.duration {
            HStack(spacing: 3) {
                Image(systemName: item.kind == .video ? "play.fill" : "waveform").font(.system(size: 8))
                Text(clockText(d)).font(.caption2.weight(.semibold)).monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(5)
        }
    }

    private var label: String {
        let kind = switch item.kind { case .photo: "Foto"; case .video: "Vídeo"; case .audio: "Audio" }
        let date = item.createdAt.formatted(date: .abbreviated, time: .shortened)
        return item.duration.map { "\(kind), \(date), \(clockText($0))" } ?? "\(kind), \(date)"
    }
}
