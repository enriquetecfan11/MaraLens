import MWDATCore
import SwiftUI

/// Device Center: estado real de las gafas según Meta DAT. Sin datos simulados:
/// lo que el SDK no informa se muestra como «No disponible».
/// Se presenta dentro del `NavigationStack` de la sección Dispositivo.
struct DeviceCenterSheet: View {
    let monitor: DeviceMonitor
    let onUpdateFirmware: () -> Void

    var body: some View {
        List {
            if monitor.entries.isEmpty {
                StateView(kind: .waiting, title: "Sin gafas registradas",
                          message: "Cuando el SDK detecte tus gafas, aquí verás su estado.", systemImage: "eyeglasses")
                    .listRowBackground(Color.clear)
            } else {
                ForEach(monitor.entries) { entry in
                    Section { rows(for: entry) } header: { header(for: entry) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MaraColor.background.ignoresSafeArea())
        .tabBarInset()
        .listSectionSpacing(.compact)
        .navigationTitle("Device Center")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.smooth, value: monitor.entries)
    }

    // MARK: - Cabecera de cada dispositivo

    private func header(for entry: DeviceMonitor.Entry) -> some View {
        HStack(spacing: MaraSpace.m) {
            Image(systemName: "eyeglasses")
                .font(.title3)
                .foregroundStyle(MaraColor.accentText)
                .frame(width: 34, height: 34)
                .background(MaraColor.accentSoft, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).font(MaraFont.headline).foregroundStyle(MaraColor.textPrimary)
                Text(entry.type.displayName).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
            }
        }
        .textCase(nil)
        .padding(.bottom, MaraSpace.xs)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Filas

    @ViewBuilder
    private func rows(for entry: DeviceMonitor.Entry) -> some View {
        let s = entry.state

        batteryRow(s)

        row("Conectividad", s.linkState.displayText,
            tone: s.linkState == .connected ? .ok : (s.linkState == .connecting ? .warning : .neutral))
        row("Carga", s.chargingState.displayText, tone: s.chargingState == .charging ? .ok : .neutral)
        row("Uso", s.donState.displayText, tone: s.donState == .donned ? .ok : .neutral)
        row("Patillas", s.hingeState.displayText, tone: .neutral)
        row("Estado térmico", s.thermalLevel.displayText, tone: thermalTone(s.thermalLevel))
        row("Compatibilidad", s.compatibility.displayText,
            tone: s.compatibility == .compatible ? .ok : (s.compatibility == .undefined ? .neutral : .warning))

        if s.compatibility == .deviceUpdateRequired {
            Button { DebugConsole.tap("device center: actualizar las gafas"); onUpdateFirmware() } label: {
                Label("Actualizar las gafas", systemImage: "arrow.down.circle")
            }
            .listRowBackground(MaraColor.surface)
        }
    }

    @ViewBuilder
    private func batteryRow(_ s: DeviceState) -> some View {
        if let level = s.batteryLevel {
            VStack(alignment: .leading, spacing: MaraSpace.s) {
                HStack {
                    Text("Batería").font(MaraFont.subheadline).foregroundStyle(MaraColor.textPrimary)
                    Spacer()
                    HStack(spacing: 4) {
                        if s.chargingState == .charging {
                            Image(systemName: "bolt.fill").font(.caption).foregroundStyle(MaraColor.accentText)
                        }
                        Text("\(level) %").font(MaraFont.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(batteryColor(level, charging: s.chargingState == .charging))
                            .contentTransition(.numericText())
                    }
                }
                Gauge(value: Double(level), in: 0...100) { EmptyView() }
                    .gaugeStyle(.linearCapacity)
                    .tint(batteryColor(level, charging: s.chargingState == .charging))
            }
            .padding(.vertical, MaraSpace.xs)
            .listRowBackground(MaraColor.surface)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Batería")
            .accessibilityValue("\(level) por ciento" + (s.chargingState == .charging ? ", cargando" : ""))
        } else {
            row("Batería", nil, tone: .neutral)
        }
    }

    private enum Tone { case ok, neutral, warning, error }

    private func row(_ title: String, _ value: String?, tone: Tone) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                if value != nil { Circle().fill(color(for: tone)).frame(width: 7, height: 7) }
                Text(value ?? "No disponible")
                    .font(MaraFont.subheadline.weight(value == nil ? .regular : .medium))
                    .foregroundStyle(value == nil ? MaraColor.textSecondary : (tone == .neutral ? MaraColor.textPrimary : color(for: tone)))
                    .multilineTextAlignment(.trailing)
            }
        } label: {
            Text(title).font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
        }
        .listRowBackground(MaraColor.surface)
        .accessibilityElement(children: .combine)
    }

    private func color(for tone: Tone) -> Color {
        switch tone {
        case .ok: return MaraColor.accent
        case .neutral: return MaraColor.textSecondary.opacity(0.6)
        case .warning: return MaraColor.warning
        case .error: return MaraColor.danger
        }
    }

    private func thermalTone(_ level: ThermalLevel) -> Tone {
        switch level {
        case .none, .light: return .ok
        case .moderate: return .warning
        case .severe, .critical, .emergency, .shutdown: return .error
        case .unknown: return .neutral
        @unknown default: return .neutral
        }
    }

    private func batteryColor(_ level: Int, charging: Bool) -> Color {
        if charging { return MaraColor.accent }
        if level <= 10 { return MaraColor.danger }
        if level <= 20 { return MaraColor.warning }
        return MaraColor.accent
    }
}
