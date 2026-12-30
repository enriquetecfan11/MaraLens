import SwiftUI

/// Visión IA: analiza una imagen (de las gafas o de la biblioteca) con Apple Vision y Core ML, en local.
struct VisionScreen: View {
    let vision: VisionViewModel
    let camera: CameraViewModel

    @State private var showPicker = false
    @State private var layer: OverlayLayer = .all

    enum OverlayLayer: String, CaseIterable, Identifiable {
        case all = "Todo", objects = "Objetos", text = "Texto", codes = "Códigos"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: MaraSpace.m) {
                    imageArea
                    sourceButtons
                    if vision.image != nil { analyzeButton }
                    results
                }
                .padding(MaraSpace.l)
            }
            .background(MaraColor.background.ignoresSafeArea())
            .tabBarInset()
            .toolbar(.hidden, for: .navigationBar)
        }
        .animation(.smooth, value: vision.analysis != nil)
        .animation(.smooth, value: vision.isAnalyzing)
        .animation(.smooth, value: vision.image != nil)
        .sensoryFeedback(.success, trigger: vision.analysis?.duration)
        .sensoryFeedback(.error, trigger: failureMessage)
        .sheet(isPresented: $showPicker) {
            PhotoPickerSheet(photos: camera.photos) { vision.select($0) }
        }
    }

    private var failureMessage: String? {
        if case .failed(let m) = vision.phase { m } else { nil }
    }

    // MARK: - Imagen

    @ViewBuilder
    private var imageArea: some View {
        if let image = vision.image {
            Image(uiImage: image)
                .resizable().scaledToFit()
                .overlay { DetectionOverlay(analysis: vision.analysis, layer: layer) }
                .overlay { if vision.isAnalyzing { analyzingVeil } }
                .overlay(alignment: .topTrailing) {
                    Button { DebugConsole.tap("visión: quitar imagen"); vision.clear() } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(MaraColor.textPrimary)
                            .frame(width: 30, height: 30).background(.regularMaterial, in: Circle())
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Quitar imagen")
                    .disabled(vision.isWaitingForGlasses)
                }
                .clipShape(RoundedRectangle(cornerRadius: MaraRadius.xl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: MaraRadius.xl, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
                .accessibilityLabel("Imagen a analizar")
                .accessibilityHint(vision.analysis == nil ? "" : "Con regiones detectadas")
            if vision.analysis != nil {
                Picker("Capa", selection: $layer) {
                    ForEach(OverlayLayer.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        } else if vision.isWaitingForGlasses {
            MaraCard {
                StateView(kind: .loading, title: "Capturando…", message: "Esperando la foto de las gafas.", systemImage: "eyeglasses")
                    .frame(maxWidth: .infinity)
            }
        } else {
            MaraCard {
                StateView(kind: .idle, title: "Elige una imagen",
                          message: "Haz una foto con las gafas o selecciona una de tu biblioteca. El análisis se hace en tu iPhone.",
                          systemImage: "eye")
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var analyzingVeil: some View {
        ZStack {
            Color.black.opacity(0.35)
            VStack(spacing: MaraSpace.s) {
                ProgressView().controlSize(.large).tint(.white)
                Text("Analizando…").font(MaraFont.subheadline).foregroundStyle(.white)
            }
        }
        .transition(.opacity)
    }

    // MARK: - Acciones

    private var sourceButtons: some View {
        HStack(spacing: MaraSpace.m) {
            Button {
                DebugConsole.tap(vision.isWaitingForGlasses ? "visión: cancelar captura de gafas" : "visión: capturar con gafas")
                if vision.isWaitingForGlasses {
                    vision.cancelGlassesCapture()
                } else {
                    vision.beginGlassesCapture()
                    camera.takePhoto()
                }
            } label: {
                Label(vision.isWaitingForGlasses ? "Cancelar" : "Gafas",
                      systemImage: vision.isWaitingForGlasses ? "xmark" : "eyeglasses")
            }
            .buttonStyle(MaraSecondaryButtonStyle())
            .disabled(!camera.isSessionStarted || vision.isAnalyzing)

            Button { DebugConsole.tap("visión: elegir de la biblioteca"); showPicker = true } label: {
                Label("Biblioteca", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(MaraSecondaryButtonStyle())
            .disabled(vision.isAnalyzing || vision.isWaitingForGlasses)
        }
        .overlay(alignment: .bottom) {
            if !camera.isSessionStarted {
                Text("Para capturar con las gafas, inicia sesión en Inicio.")
                    .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                    .offset(y: 22)
            }
        }
        .padding(.bottom, camera.isSessionStarted ? 0 : MaraSpace.l)
    }

    private var analyzeButton: some View {
        Button {
            DebugConsole.tap(vision.isAnalyzing ? "visión: cancelar análisis" : "visión: analizar")
            if vision.isAnalyzing { vision.cancel() } else { vision.analyze() }
        } label: {
            Label(vision.isAnalyzing ? "Cancelar análisis" : (vision.analysis == nil ? "Analizar" : "Analizar de nuevo"),
                  systemImage: vision.isAnalyzing ? "xmark" : "sparkle.magnifyingglass")
        }
        .buttonStyle(MaraPrimaryButtonStyle())
        .disabled(vision.isWaitingForGlasses)
    }

    // MARK: - Resultados

    @ViewBuilder
    private var results: some View {
        if case .failed(let message) = vision.phase {
            MaraCard {
                StateView(kind: .error, title: "No se pudo analizar", message: message,
                          systemImage: "exclamationmark.triangle", actionTitle: "Reintentar") { DebugConsole.tap("visión: reintentar"); vision.analyze() }
                    .frame(maxWidth: .infinity)
            }
        } else if let analysis = vision.analysis {
            if analysis.isEmpty && analysis.failures.isEmpty {
                MaraCard {
                    StateView(kind: .idle, title: "Sin resultados",
                              message: "No se ha detectado nada reconocible en esta imagen.", systemImage: "questionmark.circle")
                        .frame(maxWidth: .infinity)
                }
            } else {
                ResultSections(analysis: analysis)
            }
        }
    }
}

// MARK: - Regiones sobre la imagen

private struct DetectionOverlay: View {
    let analysis: ImageAnalysis?
    let layer: VisionScreen.OverlayLayer

    var body: some View {
        GeometryReader { geo in
            if let analysis {
                ZStack(alignment: .topLeading) {
                    if layer == .all || layer == .text {
                        ForEach(analysis.text) { box($0.region, in: geo.size, color: .white, label: nil) }
                    }
                    if layer == .all || layer == .codes {
                        ForEach(analysis.codes) {
                            box($0.region, in: geo.size, color: MaraColor.warning, label: "\($0.symbology) \(percent($0.confidence))")
                        }
                    }
                    if layer == .all || layer == .objects {
                        ForEach(analysis.objects) {
                            box($0.region, in: geo.size, color: MaraColor.accent, label: "\($0.label) \(percent($0.confidence))")
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func box(_ r: CGRect, in size: CGSize, color: Color, label: String?) -> some View {
        let rect = CGRect(x: r.minX * size.width, y: r.minY * size.height,
                          width: r.width * size.width, height: r.height * size.height)
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .stroke(color, lineWidth: 2)
            .frame(width: rect.width, height: rect.height)
            .overlay(alignment: .topLeading) {
                if let label {
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(MaraColor.onAccent)
                        .lineLimit(1)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(color, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .fixedSize()
                        .offset(y: -17)
                }
            }
            .offset(x: rect.minX, y: rect.minY)
    }
}

private func percent(_ confidence: Float) -> String { "\(Int((confidence * 100).rounded())) %" }

// MARK: - Resultados por categoría

private struct ResultSections: View {
    let analysis: ImageAnalysis

    var body: some View {
        VStack(spacing: MaraSpace.m) {
            section("Escena", "photo", .scene, count: analysis.scene.count) {
                ForEach(analysis.scene) { item in
                    confidenceRow(item.label, item.confidence)
                }
            }
            section("Objetos", "cube.transparent", .objects, count: analysis.objects.count) {
                ForEach(analysis.objects) { item in
                    confidenceRow(item.label, item.confidence)
                }
            }
            section("Texto", "text.viewfinder", .text, count: analysis.text.count) {
                Text(analysis.fullText)
                    .font(MaraFont.body).foregroundStyle(MaraColor.textPrimary)
                    .textSelection(.enabled)
                HStack(spacing: MaraSpace.m) {
                    Button("Copiar", systemImage: "doc.on.doc") { DebugConsole.tap("visión: copiar texto"); UIPasteboard.general.string = analysis.fullText }
                    ShareLink(item: analysis.fullText) { Label("Compartir", systemImage: "square.and.arrow.up") }
                    Spacer()
                    Text("Confianza media \(percent(averageTextConfidence))")
                        .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                }
                .font(MaraFont.subheadline)
                .buttonStyle(.borderless)
            }
            section("Códigos", "qrcode", .codes, count: analysis.codes.count) {
                ForEach(analysis.codes) { code in
                    VStack(alignment: .leading, spacing: MaraSpace.xs) {
                        HStack {
                            StatusPill(text: code.symbology, systemImage: "qrcode")
                            Spacer()
                            Text(percent(code.confidence)).font(MaraFont.caption).monospacedDigit()
                                .foregroundStyle(MaraColor.textSecondary)
                        }
                        Text(code.payload ?? "No se pudo leer el contenido")
                            .font(MaraFont.subheadline)
                            .foregroundStyle(code.payload == nil ? MaraColor.textSecondary : MaraColor.textPrimary)
                            .textSelection(.enabled)
                        if let payload = code.payload {
                            Button("Copiar", systemImage: "doc.on.doc") { DebugConsole.tap("visión: copiar código"); UIPasteboard.general.string = payload }
                                .font(MaraFont.subheadline).buttonStyle(.borderless)
                        }
                    }
                }
            }
            Text("Analizado en el dispositivo en \(analysis.duration.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow, fractionalPart: .hide)))")
                .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
        }
    }

    private var averageTextConfidence: Float {
        analysis.text.isEmpty ? 0 : analysis.text.map(\.confidence).reduce(0, +) / Float(analysis.text.count)
    }

    private func section<Content: View>(
        _ title: LocalizedStringKey, _ icon: String, _ category: AnalysisCategory, count: Int,
        @ViewBuilder content: () -> Content
    ) -> some View {
        MaraCard {
            VStack(alignment: .leading, spacing: MaraSpace.m) {
                HStack {
                    Label(title, systemImage: icon).font(MaraFont.headline).foregroundStyle(MaraColor.textPrimary)
                    Spacer()
                    if count > 0 {
                        Text("\(count)").font(MaraFont.caption).monospacedDigit().foregroundStyle(MaraColor.textSecondary)
                    }
                }
                if let failure = analysis.failures[category] {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .font(MaraFont.subheadline).foregroundStyle(MaraColor.warning)
                } else if count == 0 {
                    Text("Sin resultados").font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
                } else {
                    content()
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func confidenceRow(_ label: String, _ confidence: Float) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(MaraFont.subheadline).foregroundStyle(MaraColor.textPrimary)
                Spacer()
                Text(percent(confidence)).font(MaraFont.subheadline).monospacedDigit().foregroundStyle(MaraColor.textSecondary)
            }
            ProgressView(value: Double(confidence)).tint(MaraColor.accent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(percent(confidence))
    }
}

// MARK: - Selector de la biblioteca

private struct PhotoPickerSheet: View {
    let photos: [UIImage]
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: MaraSpace.xs)]

    var body: some View {
        NavigationStack {
            Group {
                if photos.isEmpty {
                    StateView(kind: .idle, title: "Sin capturas",
                              message: "Las fotos que hagas con las gafas aparecerán aquí.", systemImage: "photo.on.rectangle")
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: MaraSpace.xs) {
                            ForEach(photos, id: \.self) { image in
                                Button { DebugConsole.tap("visión: foto elegida"); onPick(image); dismiss() } label: {
                                    Color.clear.aspectRatio(1, contentMode: .fit)
                                        .overlay { Image(uiImage: image).resizable().scaledToFill() }
                                        .clipShape(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Foto")
                            }
                        }
                        .padding(MaraSpace.l)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MaraColor.background.ignoresSafeArea())
            .navigationTitle("Elegir foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .tint(MaraColor.accent)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
