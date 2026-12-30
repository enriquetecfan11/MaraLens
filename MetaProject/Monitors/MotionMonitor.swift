import Foundation
import MWDATCore
import MWDATMotion
import Observation

/// Telemetría de movimiento de las gafas (acelerómetro y orientación) para el horizonte del HUD.
/// Capacidad experimental: hay que habilitar Motion para la app en el Wearables Developer Center.
@Observable
@MainActor
final class MotionMonitor {
    private(set) var isRunning = false
    private(set) var hasData = false
    /// Ángulos en grados.
    private(set) var pitch = 0.0
    private(set) var roll = 0.0
    private(set) var yaw = 0.0
    /// Referencia de calibración: la orientación actual pasa a ser "cero".
    private(set) var offsetPitch = 0.0
    private(set) var offsetRoll = 0.0
    private(set) var offsetYaw = 0.0
    private(set) var isCalibrated = false
    /// Valores relativos a la calibración (iguales a los absolutos si no hay calibración).
    var relativePitch: Double { pitch - offsetPitch }
    var relativeRoll: Double { roll - offsetRoll }
    var relativeYaw: Double {
        var d = (yaw - offsetYaw).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 } else if d < -180 { d += 360 }
        return d
    }
    /// Módulo de la aceleración en m/s² (≈ 9,8 en reposo).
    private(set) var accel = 0.0
    /// La app lo usa para escribir en la consola de eventos.
    /// Último error de la capacidad, para mostrarlo en la pantalla (se borra al iniciar de nuevo).
    private(set) var lastError: String?
    @ObservationIgnored var onEvent: (String) -> Void = { _ in }

    @ObservationIgnored private var motion: Motion?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let tokens = ListenerTokenBag()

    /// Motion solo se puede añadir con la sesión en `.started`. Se devuelve parado: primero
    /// registramos los observadores y después llamamos a start().
    func start(session: DeviceSession) {
        guard motion == nil else { return }
        lastError = nil
        do {
            guard let newMotion = try session.addMotion(configuration: MotionConfiguration(samplingRate: .hz30)) else {
                lastError = "Motion no está disponible en esta sesión."
                onEvent("motion: no disponible (addMotion devolvió nil)")
                return
            }
            motion = newMotion
            newMotion.errorPublisher.listen { [weak self] error in
                Task { @MainActor [weak self] in
                    self?.lastError = "\(error)"
                    self?.onEvent("motion error: \(error)")
                }
            }.store(in: tokens)
            newMotion.statePublisher.listen { [weak self] state in
                Task { @MainActor [weak self] in self?.onEvent("motion: \(state)") }
            }.store(in: tokens)
            let samples = newMotion.samples
            task = Task { [weak self] in
                for await sample in samples { self?.handle(sample) }
            }
            newMotion.start()
            isRunning = true
        } catch {
            lastError = "No se pudo activar Motion: \(error)"
            onEvent("motion: no se pudo activar (\(error))")
        }
    }

    /// Toma la orientación actual como referencia (cero).
    func calibrate() {
        guard hasData else { return }
        offsetPitch = pitch
        offsetRoll = roll
        offsetYaw = yaw
        isCalibrated = true
        onEvent("motion: orientación calibrada")
    }

    func resetCalibration() {
        offsetPitch = 0
        offsetRoll = 0
        offsetYaw = 0
        isCalibrated = false
    }

    /// Cancela la tarea antes de quitar la capacidad (quitarla es terminal).
    func stop(session: DeviceSession?) {
        task?.cancel()
        task = nil
        tokens.clear()
        if let motion {
            motion.stop()
            try? session?.removeMotion()
        }
        motion = nil
        isRunning = false
        hasData = false
        resetCalibration()
    }

    private func handle(_ sample: MotionSample) {
        if let a = sample.accelerometer {
            accel = Double(sqrt(a.x * a.x + a.y * a.y + a.z * a.z))
        }
        if let q = sample.orientation {
            // Cuaternión -> ángulos de Euler (convención ZYX).
            let x = Double(q.x), y = Double(q.y), z = Double(q.z), w = Double(q.w)
            roll = atan2(2 * (w * x + y * z), 1 - 2 * (x * x + y * y)) * 180 / .pi
            pitch = asin(max(-1, min(1, 2 * (w * y - z * x)))) * 180 / .pi
            yaw = atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)) * 180 / .pi
            hasData = true
        } else if let a = sample.accelerometer {
            // Sin orientación: inclinación aproximada a partir de la gravedad.
            let ax = Double(a.x), ay = Double(a.y), az = Double(a.z)
            roll = atan2(ay, az) * 180 / .pi
            pitch = atan2(-ax, (ay * ay + az * az).squareRoot()) * 180 / .pi
            hasData = true
        }
    }
}
