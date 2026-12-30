import SwiftUI

/// Ajustes de captura: resolución y FPS del vídeo, y resolución y calidad de las fotos.
struct CaptureSettingsView: View {
    @Bindable var settings: CaptureSettings

    var body: some View {
        List {
            Section {
                Picker("Resolución", selection: $settings.videoResolution) {
                    ForEach(CaptureSettings.VideoResolution.allCases) { r in
                        Text("\(r.title) · \(r.sizeText)").tag(r)
                    }
                }
                Picker("Fotogramas por segundo", selection: $settings.frameRate) {
                    ForEach(CaptureSettings.frameRates, id: \.self) { Text("\($0) fps").tag($0) }
                }
                Toggle("Audio con el vídeo", isOn: $settings.recordAudioWithVideo)
            } header: { Text("Vídeo y grabación") } footer: {
                Text("Se aplica al iniciar el vídeo de nuevo. El audio dentro del stream es experimental: el SDK lo marca como solo para versiones de desarrollo y beta, y puede no estar disponible en tus gafas.")
            }
            .listRowBackground(MaraColor.surface)

            Section {
                Picker("Sin vídeo en directo", selection: $settings.photoMode) {
                    ForEach(CaptureSettings.PhotoMode.allCases) { Text($0.title).tag($0) }
                }
                Picker("Resolución (modo directo)", selection: $settings.photoResolution) {
                    ForEach(CaptureSettings.PhotoResolution.allCases) { Text($0.title).tag($0) }
                }
                Picker("Calidad (modo directo)", selection: $settings.photoQuality) {
                    ForEach(CaptureSettings.PhotoQuality.allCases) { Text($0.title).tag($0) }
                }
                Picker("Formato con vídeo en directo", selection: $settings.livePhotoFormat) {
                    ForEach(CaptureSettings.LivePhotoFormat.allCases) { Text($0.title).tag($0) }
                }
            } header: { Text("Fotografía") } footer: {
                Text("«Rápida» abre el vídeo un instante, hace la foto con él y lo cierra: es la más fiable. «Directa» usa la cámara de foto del SDK con la resolución y calidad elegidas, pero puede agotar el tiempo. Con el vídeo ya en directo, la foto sale del stream y solo se elige el formato.")
            }
            .listRowBackground(MaraColor.surface)
        }
        .font(MaraFont.subheadline)
        .scrollContentBackground(.hidden)
        .background(MaraColor.background.ignoresSafeArea())
        .tabBarInset()
        .navigationTitle("Captura y grabación")
        .navigationBarTitleDisplayMode(.inline)
    }
}
