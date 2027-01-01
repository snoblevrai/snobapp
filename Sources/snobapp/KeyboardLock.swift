import AppKit

/// v9.2 : bloque tout le clavier (touches, modificateurs, touches média/luminosité).
/// L'état n'est gardé qu'en mémoire : chaque lancement de l'app repart débloqué.
/// Se débloque seul après la durée réglée (Key.keyboardLockMinutes) ou en décochant le menu.
enum KeyboardLock {
    private static var tap: CFMachPort?
    private static var timer: Timer?
    private(set) static var until: Date?

    /// Selon l'heure réelle : la minuterie, elle, ne compte pas le temps passé en veille.
    static var isOn: Bool { until.map { $0 > Date() } ?? false }

    static func set(_ on: Bool) {
        timer?.invalidate(); timer = nil; until = nil
        if on {
            if tap == nil { tap = makeTap() }
            guard let tap else { NSLog("snobapp: blocage du clavier impossible (permission Accessibilité ?)"); return }
            let minutes = max(1, UserDefaults.standard.integer(forKey: Key.keyboardLockMinutes))
            until = Date().addingTimeInterval(Double(minutes) * 60)
            timer = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: false) { _ in set(false) }
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    /// Minutes restantes, arrondies au supérieur (pour l'intitulé du menu).
    static var minutesLeft: Int { until.map { max(1, Int(($0.timeIntervalSinceNow / 60).rounded(.up))) } ?? 0 }

    /// Touches média/luminosité : évènement « système » de sous-type 8 (NX_SUBTYPE_AUX_CONTROL_BUTTONS).
    /// Les autres sous-types (boutons de souris auxiliaires…) passent.
    static func shouldBlock(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .keyDown, .keyUp, .flagsChanged: return true
        case CGEventType(rawValue: 14)!: return NSEvent(cgEvent: event)?.subtype.rawValue == 8
        default: return false
        }
    }

    private static func makeTap() -> CFMachPort? {
        let types: [UInt32] = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue,
                               CGEventType.flagsChanged.rawValue, 14 /* NX_SYSDEFINED */]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if KeyboardLock.isOn, let tap = KeyboardLock.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            return KeyboardLock.isOn && KeyboardLock.shouldBlock(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: false)
        return port
    }
}
