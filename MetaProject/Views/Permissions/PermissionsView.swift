import MWDATCore
import SwiftUI

/// Permisos de la app. Con `onContinue` es la pantalla de bienvenida tras conectar; sin él, una pantalla más de Dispositivo.
struct PermissionsView: View {
    var onContinue: (() -> Void)?
    @State private var model = PermissionsViewModel(wearables: Wearables.shared)
    @Environment(\.scenePhase) private var scenePhase

    private var isOnboarding: Bool { onContinue != nil }

    var body: some View {
        VStack(spacing: MaraSpace.m) {
            if isOnboarding { header }
            MaraCard(padding: MaraSpace.s) {
                VStack(spacing: 0) {
                    ForEach(Array(PermissionsViewModel.Kind.allCases.enumerated()), id: \.element) { index, kind in
                        if index > 0 { Divider().overlay(MaraColor.stroke) }
                        row(kind)
                    }
                }
            }
            if let error = model.lastError {
                Label(error, systemImage: "exclamationmark.triangle").font(MaraFont.caption).foregroundStyle(MaraColor.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if isOnboarding { Spacer(minLength: 0) }
            actions
        }
        .padding(.horizontal, MaraSpace.l)
        .padding(.vertical, MaraSpace.s)
        .frame(maxHeight: isOnboarding ? .infinity : nil, alignment: .top)
        .background(MaraColor.background.ignoresSafeArea())
        .navigationTitle("Permisos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isOnboarding ? .hidden : .visible, for: .navigationBar)
        .task { await model.refresh() }
        // Al volver de Meta AI o de Ajustes se vuelve a comprobar.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await model.refresh() } } }
        .animation(.smooth, value: model.grantedCount)
        .sensoryFeedback(.success, trigger: model.allGranted)
    }

    // MARK: - Cabecera

    private var header: some View {
        VStack(spacing: MaraSpace.s) {
            Image("MaraMark").renderingMode(.template).resizable().scaledToFit()
                .frame(height: 28).foregroundStyle(MaraColor.accent).accessibilityHidden(true)
            Text("Antes de empezar").font(MaraFont.largeTitle).foregroundStyle(MaraColor.textPrimary)
            Text("Mara Lens necesita estos permisos para usar las gafas. Todo se procesa en tu iPhone.")
                .font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary).multilineTextAlignment(.center)
            StatusPill(text: "\(model.grantedCount) de \(PermissionsViewModel.Kind.allCases.count) concedidos",
                       tint: model.allGranted ? MaraColor.accent : MaraColor.warning).monospacedDigit()
        }
        .padding(.top, MaraSpace.l)
    }

    // MARK: - Filas

    private func row(_ kind: PermissionsViewModel.Kind) -> some View {
        HStack(spacing: MaraSpace.m) {
            Image(systemName: kind.icon).font(.system(size: 16))
                .foregroundStyle(MaraColor.accentText)
                .frame(width: 32, height: 32)
                .background(MaraColor.accentSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(kind.title).font(MaraFont.subheadline.weight(.semibold)).foregroundStyle(MaraColor.textPrimary)
                    if kind.isEssential { Text("· necesario").font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary) }
                }
                Text(kind.detail).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary).lineLimit(2)
            }
            Spacer(minLength: MaraSpace.xs)
            trailing(kind)
        }
        .padding(.vertical, MaraSpace.s)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func trailing(_ kind: PermissionsViewModel.Kind) -> some View {
        switch model.status(kind) {
        case .checking:
            ProgressView().controlSize(.small)
        case .granted:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(MaraColor.accent).font(.system(size: 20))
                .accessibilityLabel("Concedido")
        case .pending:
            Button("Permitir") { DebugConsole.tap("permisos: permitir \(kind.title)"); Task { await model.request(kind) } }
                .buttonStyle(.bordered).controlSize(.small).tint(MaraColor.accent)
                .disabled(model.isRequestingAll)
        case .denied:
            Button("Ajustes") { DebugConsole.tap("permisos: abrir Ajustes"); model.openSettings() }
                .buttonStyle(.bordered).controlSize(.small).tint(MaraColor.warning)
        }
    }

    // MARK: - Acciones

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: MaraSpace.s) {
            if !model.allGranted {
                Button { DebugConsole.tap("permisos: permitir todos"); Task { await model.requestAll() } } label: {
                    if model.isRequestingAll { HStack { ProgressView().tint(MaraColor.onAccent); Text("Solicitando…") } }
                    else { Label("Permitir todos", systemImage: "checkmark.shield") }
                }
                .buttonStyle(MaraPrimaryButtonStyle())
                .disabled(model.isRequestingAll || !hasPending)
            }
            if let onContinue {
                Button(model.essentialsGranted ? "Continuar" : "Continuar sin los necesarios") { DebugConsole.tap("permisos: continuar"); onContinue() }
                    .maraButton(primary: model.allGranted)
            }
        }
    }

    private var hasPending: Bool { PermissionsViewModel.Kind.allCases.contains { model.status($0) == .pending } }
}
