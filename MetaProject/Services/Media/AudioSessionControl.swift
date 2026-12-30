import AVFoundation

/// Operaciones de `AVAudioSession` que pueden bloquear: se ejecutan siempre fuera del hilo principal.
nonisolated enum AudioSessionControl {
    /// Activa `.playback` (A2DP hacia las gafas si están emparejadas).
    @concurrent
    static func activatePlayback() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true)
    }

    /// Prepara la captura por Bluetooth manos libres y elige el micrófono de las gafas como entrada.
    /// Devuelve el nombre de la entrada elegida.
    @concurrent
    static func activateGlassesMicrophone() async throws -> String {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        guard let hfp = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) else {
            throw MediaError.glassesMicrophoneUnavailable
        }
        try session.setPreferredInput(hfp)
        return hfp.portName
    }

    @concurrent
    static func deactivate() async {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
