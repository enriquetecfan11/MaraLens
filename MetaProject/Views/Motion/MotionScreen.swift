import SwiftUI

/// Sección Motion: horizonte artificial y telemetría de orientación y aceleración.
struct MotionScreen: View {
    let vm: CameraViewModel

    private var monitor: MotionMonitor { vm.motion }
    /// Hay telemetría llegando de verdad.
    private var isLive: Bool { monitor.isRunning && monitor.hasData }

    var body: some View {
        ScrollView {
            VStack(spacing: MaraSpace.m) {
                stateCard
                metrics
                if monitor.isRunning { calibrationControls.transition(.opacity.combined(with: .move(edge: .bottom))) }
            }
            .padding(.horizontal, MaraSpace.l).padding(.vertical, MaraSpace.s)
        }
        .background(MaraColor.background.ignoresSafeArea())
        .navigationTitle("Motion")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { toggleBar }
        .tabBarInset()
        .animation(.smooth, value: monitor.isRunning)
        .animation(.smooth, value: monitor.hasData)
        .animation(.smooth, value: monitor.isCalibrated)
        .animation(.smooth, value: monitor.lastError)
        .sensoryFeedback(.impact(weight: .light), trigger: monitor.isRunning)
        .sensoryFeedback(.impact(weight: .medium), trigger: monitor.isCalibrated)
    }

    // MARK: - Estados

    @ViewBuilder
    private var stateCard: some View {
        MaraCard {
            if let error = monitor.lastError {
                StateView(kind: .error, title: "Motion no responde", message: error, systemImage: "exclamationmark.triangle")
            } else if !monitor.isRunning {
                if vm.isSessionStarted {
                    StateView(kind: .idle, title: "Telemetría detenida",
                              message: "Actívala para ver la orientación de tus gafas.", systemImage: "move.3d")
                } else {
                    StateView(kind: .waiting, title: "Sin sesión",
                              message: "Inicia una sesión en Cámara para activar la telemetría.", systemImage: "eyeglasses")
                }
            } else if !monitor.hasData {
                StateView(kind: .loading, title: "Esperando datos…",
                          message: "Moviendo las gafas deberían llegar muestras.", systemImage: "move.3d")
            } else {
                VStack(spacing: MaraSpace.s) {
                    liveIndicator
                    HorizonView(pitch: monitor.relativePitch, roll: monitor.relativeRoll)
                        .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// Indicador de telemetría activa (y si la orientación es relativa).
    private var liveIndicator: some View {
        HStack(spacing: MaraSpace.s) {
            HStack(spacing: 2) {
                PulsingDot()
                Text("Telemetría activa").font(MaraFont.caption).foregroundStyle(MaraColor.textPrimary)
            }
            .padding(.leading, MaraSpace.xs).padding(.trailing, MaraSpace.m).padding(.vertical, 4)
            .background(MaraColor.accentSoft, in: Capsule())
            if monitor.isCalibrated {
                Label("Relativa", systemImage: "scope")
                    .font(MaraFont.caption).foregroundStyle(MaraColor.accentText)
                    .padding(.horizontal, MaraSpace.m).padding(.vertical, 6)
                    .background(MaraColor.surfaceSecondary, in: Capsule())
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Métricas (cifras monoespaciadas; «—» si no hay dato)

    private func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return String(format: "%+d", rounded == 0 ? 0 : rounded)
    }

    private var metrics: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: MaraSpace.s), GridItem(.flexible())], spacing: MaraSpace.s) {
            MetricTile(title: "Cabeceo", value: isLive ? signed(monitor.relativePitch) : nil, unit: "°")
            MetricTile(title: "Alabeo", value: isLive ? signed(monitor.relativeRoll) : nil, unit: "°")
            MetricTile(title: "Guiñada", value: isLive ? signed(monitor.relativeYaw) : nil, unit: "°")
            MetricTile(title: "Aceleración", value: isLive ? String(format: "%.1f", monitor.accel) : nil, unit: "m/s²")
        }
    }

    // MARK: - Calibración

    private var calibrationControls: some View {
        VStack(spacing: MaraSpace.s) {
            HStack(spacing: MaraSpace.m) {
                Button { DebugConsole.tap("motion: calibrar"); monitor.calibrate() } label: {
                    Label("Calibrar", systemImage: "scope")
                }
                .buttonStyle(MaraSecondaryButtonStyle())
                .disabled(!isLive)
                if monitor.isCalibrated {
                    Button { DebugConsole.tap("motion: restablecer calibración"); monitor.resetCalibration() } label: {
                        Label("Restablecer", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(MaraSecondaryButtonStyle())
                    .transition(.scale.combined(with: .opacity))
                }
            }
            Text("Calibrar toma la orientación actual como referencia (0°).")
                .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var toggleBar: some View {
        Button { DebugConsole.tap(monitor.isRunning ? "motion: detener telemetría" : "motion: iniciar telemetría"); vm.toggleMotion() } label: {
            Label(monitor.isRunning ? "Detener telemetría" : "Iniciar telemetría",
                  systemImage: monitor.isRunning ? "stop.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
        }
        .maraButton(primary: !monitor.isRunning)
        .disabled(!vm.isSessionStarted && !monitor.isRunning)
        .padding(.horizontal, MaraSpace.l)
        .padding(.vertical, MaraSpace.s)
        .background(MaraColor.background)
    }
}

/// Horizonte artificial: el cielo gira con el alabeo y se desplaza con el cabeceo.
struct HorizonView: View {
    let pitch: Double
    let roll: Double
    var size: CGFloat = 180

    var body: some View {
        let perDegree = size / 70
        ZStack {
            // Mundo: cielo, suelo, línea de horizonte y escala de cabeceo.
            ZStack {
                VStack(spacing: 0) {
                    LinearGradient(colors: [MaraColor.accent.opacity(0.35), MaraColor.accent.opacity(0.12)],
                                   startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [MaraColor.surfaceSecondary, MaraColor.textSecondary.opacity(0.35)],
                                   startPoint: .top, endPoint: .bottom)
                }
                Rectangle().fill(MaraColor.textPrimary.opacity(0.9)).frame(height: 1.5)
                ForEach([-30, -20, -10, 10, 20, 30], id: \.self) { deg in
                    Rectangle()
                        .fill(MaraColor.textPrimary.opacity(0.55))
                        .frame(width: deg % 20 == 0 ? size * 0.28 : size * 0.16, height: 1)
                        .offset(y: -CGFloat(deg) * perDegree)
                }
            }
            .frame(width: size * 3, height: size * 3)
            .offset(y: CGFloat(max(-40, min(40, pitch))) * perDegree)
            .rotationEffect(.degrees(-roll))
            .animation(.smooth(duration: 0.12), value: pitch)
            .animation(.smooth(duration: 0.12), value: roll)

            // Marca fija central.
            HStack(spacing: size * 0.12) {
                Capsule().fill(MaraColor.textPrimary).frame(width: size * 0.18, height: 4)
                Circle().fill(MaraColor.accent).frame(width: 9, height: 9)
                Capsule().fill(MaraColor.textPrimary).frame(width: size * 0.18, height: 4)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(MaraColor.stroke, lineWidth: 2))
        .overlay(Circle().stroke(MaraColor.accent.opacity(0.5), lineWidth: 1).padding(-6))
        .accessibilityLabel("Horizonte artificial")
        .accessibilityValue("Cabeceo \(Int(pitch)) grados, alabeo \(Int(roll)) grados")
    }
}

