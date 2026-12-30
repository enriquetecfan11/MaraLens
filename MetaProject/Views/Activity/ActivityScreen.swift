import MWDATCore
import SwiftUI

/// Sección Actividad: estado de la conexión, diagnóstico y consola de eventos.
struct ActivityScreen: View {
    let vm: CameraViewModel
    let wearablesViewModel: WearablesViewModel

    /// Tono visual de un estado: define el color del punto y del valor.
    private enum Tone { case ok, neutral, warning, error }

    private var sessionText: (String, Tone) {
        switch vm.sessionState {
        case .idle: return ("Inactiva", .neutral)
        case .starting: return ("Iniciando", .warning)
        case .started: return ("Activa", .ok)
        case .paused: return ("En pausa", .warning)
        case .stopping: return ("Cerrando", .warning)
        case .stopped: return ("Terminada", .neutral)
        }
    }

    private var errorCount: Int { vm.eventLog.filter { $0.level == .error }.count }
    private var warningCount: Int { vm.eventLog.filter { $0.level == .warning }.count }

    var body: some View {
        List {
            connectionSection
            diagnosticsSection
            eventsSection
        }
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 34)
        .scrollContentBackground(.hidden)
        .background(MaraColor.background.ignoresSafeArea())
        .tabBarInset()
        .navigationTitle("Actividad")
            .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Terminar sesión", systemImage: "stop.circle", role: .destructive) { DebugConsole.tap("actividad: terminar sesión"); vm.endSession() }
                        .disabled(!vm.hasSession)
                    Button("Desconectar gafas", systemImage: "eyeglasses", role: .destructive) {
                        DebugConsole.tap("actividad: desconectar gafas")
                        wearablesViewModel.disconnectGlasses()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Más opciones")
            }
        }
        .animation(.smooth, value: vm.eventLog.count)
    }

    // MARK: - Secciones

    private var connectionSection: some View {
        Section {
            let registered = wearablesViewModel.registrationState == .registered
            let registering = wearablesViewModel.registrationState == .registering
            status("Registro", wearablesViewModel.registrationState.displayText,
                   tone: registered ? .ok : (registering ? .warning : .neutral))
            status("Gafas", vm.hasActiveDevice ? "Activas" : "No disponibles", tone: vm.hasActiveDevice ? .ok : .neutral)
            status("Sesión", sessionText.0, tone: sessionText.1)
            status("Vídeo", vm.streamStateText.prefix(1).uppercased() + vm.streamStateText.dropFirst(),
                   tone: vm.isStreaming ? .ok : (vm.hasStream ? .warning : .neutral))
        } header: { sectionHeader("Conexión") }
    }

    private var diagnosticsSection: some View {
        Section {
            value("Fotogramas", vm.isStreaming ? "\(vm.fps) fps" : nil)
            value("Resolución", vm.currentVideoFrame?.pixelSizeText)
            value("Fotos de la sesión", "\(vm.photoCount)")
            LabeledContent {
                if let start = vm.sessionStartDate {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let t = Int(context.date.timeIntervalSince(start))
                        Text(String(format: "%02d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60))
                            .font(MaraFont.subheadline.weight(.medium)).monospacedDigit()
                            .foregroundStyle(MaraColor.textPrimary)
                    }
                } else {
                    unavailable
                }
            } label: { rowLabel("Tiempo de sesión") }
            .listRowBackground(MaraColor.surface)
        .listRowInsets(EdgeInsets(top: 5, leading: MaraSpace.l, bottom: 5, trailing: MaraSpace.l))
            status("Motion", vm.motion.isRunning ? (vm.motion.hasData ? "Con datos" : "Esperando") : "Detenido",
                   tone: vm.motion.isRunning ? (vm.motion.hasData ? .ok : .warning) : .neutral)
            status("Voz", vm.speech.isListening ? "Escuchando" : "Detenida", tone: vm.speech.isListening ? .ok : .neutral)
        } header: { sectionHeader("Diagnóstico") }
    }

    private var eventsSection: some View {
        Section {
            if vm.eventLog.isEmpty {
                StateView(kind: .idle, title: "Sin eventos", message: "Aquí aparecerá la actividad de tus gafas.",
                          systemImage: "tray")
                    .listRowBackground(Color.clear)
            } else {
                ForEach(vm.eventLog.reversed()) { line in eventRow(line) }
            }
        } header: {
            HStack {
                sectionHeader("Eventos")
                Spacer()
                if errorCount > 0 || warningCount > 0 {
                    HStack(spacing: MaraSpace.s) {
                        if errorCount > 0 { counter(errorCount, systemImage: "xmark.octagon.fill", color: MaraColor.danger) }
                        if warningCount > 0 { counter(warningCount, systemImage: "exclamationmark.triangle.fill", color: MaraColor.warning) }
                    }
                    .textCase(nil)
                }
            }
        }
    }

    // MARK: - Filas

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary).textCase(.uppercase)
    }

    private func rowLabel(_ title: String) -> some View {
        Text(title).font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
    }

    private var unavailable: some View {
        Text("—").font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
            .accessibilityLabel("No disponible")
    }

    /// Estado con punto de color: el valor gana peso y color cuando importa.
    private func status(_ title: String, _ text: String, tone: Tone) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                Circle().fill(dot(tone)).frame(width: 7, height: 7)
                Text(text)
                    .font(MaraFont.subheadline.weight(tone == .neutral ? .regular : .semibold))
                    .foregroundStyle(valueColor(tone))
            }
        } label: { rowLabel(title) }
        .listRowBackground(MaraColor.surface)
        .listRowInsets(EdgeInsets(top: 5, leading: MaraSpace.l, bottom: 5, trailing: MaraSpace.l))
        .accessibilityElement(children: .combine)
    }

    private func value(_ title: String, _ text: String?) -> some View {
        LabeledContent {
            if let text {
                Text(text).font(MaraFont.subheadline.weight(.medium)).monospacedDigit()
                    .foregroundStyle(MaraColor.textPrimary)
            } else {
                unavailable
            }
        } label: { rowLabel(title) }
        .listRowBackground(MaraColor.surface)
        .listRowInsets(EdgeInsets(top: 5, leading: MaraSpace.l, bottom: 5, trailing: MaraSpace.l))
        .accessibilityElement(children: .combine)
    }

    private func counter(_ count: Int, systemImage: String, color: Color) -> some View {
        Label("\(count)", systemImage: systemImage)
            .font(MaraFont.caption).monospacedDigit().foregroundStyle(color)
            .labelStyle(.titleAndIcon)
    }

    private func eventRow(_ line: LogLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: MaraSpace.s) {
            Image(systemName: icon(line.level))
                .font(.caption.weight(.semibold))
                .foregroundStyle(levelColor(line.level))
                .frame(width: 16)
            Text(line.text)
                .font(MaraFont.subheadline.weight(line.level == .error ? .semibold : .regular))
                .foregroundStyle(line.level == .info ? MaraColor.textPrimary : levelColor(line.level))
            Spacer(minLength: MaraSpace.s)
            Text(line.time).font(MaraFont.caption).monospacedDigit().foregroundStyle(MaraColor.textSecondary)
        }
        .padding(.vertical, 1)
        .listRowBackground(MaraColor.surface)
        .listRowInsets(EdgeInsets(top: 5, leading: MaraSpace.l, bottom: 5, trailing: MaraSpace.l))
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(levelName(line.level)): \(line.text), \(line.time)")
    }

    // MARK: - Estilo por tono y nivel

    private func dot(_ tone: Tone) -> Color {
        switch tone {
        case .ok: return MaraColor.accent
        case .neutral: return MaraColor.textSecondary.opacity(0.5)
        case .warning: return MaraColor.warning
        case .error: return MaraColor.danger
        }
    }

    private func valueColor(_ tone: Tone) -> Color {
        switch tone {
        case .ok, .neutral: return tone == .ok ? MaraColor.textPrimary : MaraColor.textSecondary
        case .warning: return MaraColor.warning
        case .error: return MaraColor.danger
        }
    }

    private func icon(_ level: LogLevel) -> String {
        switch level {
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func levelColor(_ level: LogLevel) -> Color {
        switch level {
        case .info: return MaraColor.textSecondary
        case .warning: return MaraColor.warning
        case .error: return MaraColor.danger
        }
    }

    private func levelName(_ level: LogLevel) -> String {
        switch level {
        case .info: return "Información"
        case .warning: return "Advertencia"
        case .error: return "Error"
        }
    }
}
