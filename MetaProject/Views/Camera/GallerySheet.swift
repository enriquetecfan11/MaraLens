import SwiftUI

/// Biblioteca: capturas de la sesión (cuadrícula nativa) con detalle, guardado y compartir.
struct GallerySheet: View {
    let photos: [UIImage]
    let onSave: (UIImage) -> Void

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: MaraSpace.xs)]

    var body: some View {
        NavigationStack {
            Group {
                if photos.isEmpty {
                    StateView(kind: .idle, title: "Sin capturas",
                              message: "Las fotos que hagas en esta sesión aparecerán aquí.", systemImage: "photo.on.rectangle")
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: MaraSpace.xs) {
                            ForEach(photos, id: \.self) { image in
                                NavigationLink(value: image) {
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
            .tabBarInset()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UIImage.self) { image in
                PhotoDetail(image: image) { onSave(image) }
            }
        }
        .tint(MaraColor.accent)
    }
}

struct PhotoDetail: View {
    let image: UIImage
    let onSave: () -> Void
    @State private var saved = false

    var body: some View {
        Image(uiImage: image).resizable().scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: MaraRadius.l, style: .continuous))
            .padding(MaraSpace.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MaraColor.background.ignoresSafeArea())
            .tabBarInset()
            .navigationTitle("Foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Foto de Mara Lens", image: Image(uiImage: image)))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onSave()
                        saved = true
                    } label: {
                        Label(saved ? "Guardada" : "Guardar", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .fontWeight(.semibold)
                    .disabled(saved)
                }
            }
            .animation(.smooth, value: saved)
            .sensoryFeedback(.success, trigger: saved)
    }
}
