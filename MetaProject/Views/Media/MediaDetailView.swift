import AVKit
import SwiftUI

/// Visualización y reproducción de un archivo, con su información y acciones nativas (compartir, exportar, eliminar).
struct MediaDetailView: View {
    let item: MediaItem
    let media: MediaCenter

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var confirmDelete = false
    @State private var savedToPhotos = false

    private var url: URL { media.store.url(for: item) }
    /// Copia actualizada del índice (la transcripción cambia mientras la vista está abierta).
    private var liveItem: MediaItem { media.store.items.first { $0.id == item.id } ?? item }

    var body: some View {
        ScrollView {
            VStack(spacing: MaraSpace.m) {
                content
                info
                if item.kind == .audio { AudioPlayerControls(playback: media.playback, url: url) }
                if item.kind == .audio || item.hasAudio == true { TranscriptCard(item: liveItem, url: url, store: media.store) }
            }
            .padding(.horizontal, MaraSpace.l).padding(.vertical, MaraSpace.s)
        }
        .scrollIndicators(.hidden)
        .background(MaraColor.background.ignoresSafeArea())
        .tabBarInset()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if item.kind != .audio {
                        Button("Guardar en Fotos", systemImage: savedToPhotos ? "checkmark" : "square.and.arrow.down") { DebugConsole.tap("detalle: guardar en Fotos"); saveToPhotos() }
                            .disabled(savedToPhotos)
                    }
                    ShareLink(item: url) { Label("Exportar…", systemImage: "square.and.arrow.up.on.square") }
                    Button("Eliminar", systemImage: "trash", role: .destructive) { DebugConsole.tap("detalle: eliminar"); confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Más acciones")
            }
        }
        .confirmationDialog("¿Eliminar este archivo?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { DebugConsole.tap("detalle: confirmar eliminar"); media.store.delete(item); dismiss() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Se borrará de este dispositivo. No se puede deshacer.") }
        .sensoryFeedback(.success, trigger: savedToPhotos)
        .task { await load() }
        .onDisappear { player?.pause(); media.playback.stop() }
    }

    private var title: String {
        switch item.kind { case .photo: "Foto"; case .video: "Vídeo"; case .audio: "Audio" }
    }

    // MARK: - Contenido

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .photo:
            Group {
                if let image { Image(uiImage: image).resizable().scaledToFit() }
                else { ProgressView().frame(height: 240) }
            }
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
            .accessibilityLabel("Foto")
        case .video:
            Group {
                if let player { VideoPlayer(player: player) } else { ProgressView() }
            }
            .aspectRatio(CGFloat(item.width ?? 9) / CGFloat(max(item.height ?? 16, 1)), contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 460)
            .clipShape(RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
        case .audio:
            MaraCard {
                HStack { Spacer(); Image(systemName: "waveform").font(.system(size: 40, weight: .light))
                    .foregroundStyle(MaraColor.accentText); Spacer() }
                    .padding(.vertical, MaraSpace.l)
            }
        }
    }

    private var info: some View {
        MaraCard {
            VStack(spacing: MaraSpace.s) {
                row("Fecha", item.createdAt.formatted(date: .long, time: .shortened))
                row("Tamaño", ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))
                if let r = item.resolutionText { row("Resolución", r) }
                if let d = item.duration { row("Duración", clockText(d)) }
                if item.kind == .video, let a = item.hasAudio { row("Audio", a ? "Incluido" : "Sin audio") }
                row("Formato", (url.pathExtension).uppercased())
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
            Spacer()
            Text(value).font(MaraFont.subheadline).monospacedDigit().foregroundStyle(MaraColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Carga y acciones

    private func load() async {
        switch item.kind {
        case .photo:
            image = await Self.loadImage(at: url)
        case .video:
            try? await AudioSessionControl.activatePlayback()
            player = AVPlayer(url: url)
        case .audio:
            break  // lo carga AudioPlayerControls
        }
    }

    @concurrent
    private static func loadImage(at url: URL) async -> UIImage? {
        UIImage(contentsOfFile: url.path)?.preparingForDisplay()
    }

    private func saveToPhotos() {
        switch item.kind {
        case .photo: if let image { UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil); savedToPhotos = true }
        case .video: UISaveVideoAtPathToSavedPhotosAlbum(url.path, nil, nil, nil); savedToPhotos = true
        case .audio: break
        }
    }
}

// MARK: - Reproductor de audio

private struct AudioPlayerControls: View {
    let playback: MediaPlayback
    let url: URL

    var body: some View {
        MaraCard {
            VStack(spacing: MaraSpace.m) {
                HStack(spacing: MaraSpace.m) {
                    Button { DebugConsole.tap(playback.isPlaying ? "audio: pausar" : "audio: reproducir"); playback.togglePlay() } label: {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(MaraCircleButtonStyle(isActive: playback.isPlaying))
                    .accessibilityLabel(playback.isPlaying ? "Pausar" : "Reproducir")
                    VStack(spacing: 2) {
                        Slider(value: Binding(get: { playback.currentTime }, set: { playback.seek(to: $0) }),
                               in: 0...max(playback.duration, 0.1))
                            .tint(MaraColor.accent)
                        HStack {
                            Text(clockText(playback.currentTime)); Spacer(); Text(clockText(playback.duration))
                        }
                        .font(MaraFont.caption).monospacedDigit().foregroundStyle(MaraColor.textSecondary)
                    }
                }
                Divider().overlay(MaraColor.stroke)
                HStack(spacing: MaraSpace.s) {
                    Image(systemName: playback.outputIsBluetooth ? "eyeglasses" : "speaker.wave.2")
                        .foregroundStyle(playback.outputIsBluetooth ? MaraColor.accentText : MaraColor.textSecondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Salida").font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                        Text(playback.outputName).font(MaraFont.subheadline).foregroundStyle(MaraColor.textPrimary)
                    }
                    Spacer()
                    RoutePicker().frame(width: 44, height: 44)
                        .accessibilityLabel("Elegir salida de audio")
                }
                if let error = playback.lastError {
                    Label(error, systemImage: "exclamationmark.triangle").font(MaraFont.caption).foregroundStyle(MaraColor.warning)
                }
            }
        }
        .task { await playback.load(url) }
        .animation(.smooth, value: playback.isPlaying)
    }
}

// MARK: - Transcripción

private struct TranscriptCard: View {
    let item: MediaItem
    let url: URL
    let store: MediaStore

    @State private var locale = TranscriptionService.defaultLocale()
    @State private var working = false
    @State private var partial = ""
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    private let locales = TranscriptionService.availableLocales()

    var body: some View {
        MaraCard {
            VStack(alignment: .leading, spacing: MaraSpace.m) {
                HStack {
                    Label("Transcripción", systemImage: "text.bubble").font(MaraFont.headline).foregroundStyle(MaraColor.textPrimary)
                    Spacer()
                    languageMenu
                }
                if working {
                    HStack(spacing: MaraSpace.s) { ProgressView().tint(MaraColor.accent); Text("Transcribiendo en el dispositivo…")
                        .font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary) }
                    if !partial.isEmpty {
                        Text(partial).font(MaraFont.subheadline).foregroundStyle(MaraColor.accentText)
                    }
                    Button("Cancelar", role: .cancel) { task?.cancel() }.font(MaraFont.subheadline)
                } else if let text = item.transcript {
                    if text.isEmpty {
                        Text("No se detectó voz en este archivo.").font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
                    } else {
                        Text(text).font(MaraFont.body).foregroundStyle(MaraColor.textPrimary).textSelection(.enabled)
                    }
                    actions(text)
                } else {
                    Text("Convierte el audio en texto sin salir del iPhone. Puedes copiarlo o compartirlo después.")
                        .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                    Button { DebugConsole.tap("transcribir"); start() } label: { Label("Transcribir", systemImage: "text.badge.plus") }
                        .buttonStyle(MaraPrimaryButtonStyle())
                        .disabled(locales.isEmpty)
                }
                if locales.isEmpty {
                    Label("Ningún idioma admite reconocimiento sin conexión en este dispositivo.", systemImage: "exclamationmark.triangle")
                        .font(MaraFont.caption).foregroundStyle(MaraColor.warning)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").font(MaraFont.caption).foregroundStyle(MaraColor.warning)
                }
            }
        }
        .animation(.smooth, value: working)
        .animation(.smooth, value: item.transcript)
        .sensoryFeedback(.success, trigger: item.transcript)
        .onAppear {
            if let code = item.transcriptLocale { locale = Locale(identifier: code) }
        }
        .onDisappear { task?.cancel() }
    }

    private var languageMenu: some View {
        Menu {
            Picker("Idioma", selection: $locale) {
                ForEach(locales, id: \.identifier) { l in
                    Text(l.localizedString(forIdentifier: l.identifier)?.capitalized ?? l.identifier).tag(l)
                }
            }
        } label: {
            Label(locale.localizedString(forIdentifier: locale.identifier)?.capitalized ?? locale.identifier, systemImage: "globe")
                .font(MaraFont.caption)
        }
        .disabled(working || locales.isEmpty)
    }

    private func actions(_ text: String) -> some View {
        HStack(spacing: MaraSpace.m) {
            Button("Copiar", systemImage: "doc.on.doc") { DebugConsole.tap("transcripción: copiar"); UIPasteboard.general.string = text }
            if !text.isEmpty { ShareLink(item: text) { Label("Compartir", systemImage: "square.and.arrow.up") } }
            Spacer()
            Button("Repetir", systemImage: "arrow.clockwise") { DebugConsole.tap("transcripción: repetir"); start() }
            Button("Borrar", systemImage: "trash", role: .destructive) { DebugConsole.tap("transcripción: borrar"); store.setTranscript(nil, locale: nil, for: item.id) }
        }
        .font(MaraFont.caption)
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private func start() {
        error = nil; partial = ""; working = true
        let id = item.id, code = locale.identifier, loc = locale
        DebugConsole.post("transcripción iniciada (\(code))", "media")
        task = Task {
            do {
                let text = try await TranscriptionService().transcribe(url: url, locale: loc) { p in
                    Task { @MainActor in partial = p }
                }
                store.setTranscript(text, locale: code, for: id)
            } catch is CancellationError {
                DebugConsole.post("transcripción cancelada", "media")
            } catch {
                self.error = error.localizedDescription
                DebugConsole.post("transcripción fallida: \(error.localizedDescription)", "media", level: .error)
            }
            working = false
        }
    }
}
