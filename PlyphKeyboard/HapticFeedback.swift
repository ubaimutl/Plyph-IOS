import UIKit

/// Native iOS 26 tactile and audio feedback engine for the Plyph keyboard extension.
///
/// Uses view-attached feedback generators (`init(style:view:)` / `init(view:)`)
/// bound directly to the keyboard's root view to avoid deprecated zero-argument
/// initializers and keep Taptic Engine latency near zero across rapid keystrokes.
@MainActor
final class HapticFeedback {
    static let shared = HapticFeedback()

    private weak var hostView: UIView?
    private var characterGenerator: UIImpactFeedbackGenerator?
    private var modifierGenerator: UIImpactFeedbackGenerator?
    private var deleteRepeatGenerator: UIImpactFeedbackGenerator?
    private var selectionGenerator: UISelectionFeedbackGenerator?
    private var notificationGenerator: UINotificationFeedbackGenerator?

    private var hapticsEnabled = true
    private var strength: KeyboardHapticStrength = .standard
    private var soundEnabled = false

    private init() {}

    func attach(to view: UIView) {
        if hostView === view, characterGenerator != nil {
            warmUp()
            return
        }
        hostView = view
        characterGenerator = UIImpactFeedbackGenerator(style: .light, view: view)
        modifierGenerator = UIImpactFeedbackGenerator(style: .rigid, view: view)
        deleteRepeatGenerator = UIImpactFeedbackGenerator(style: .soft, view: view)
        selectionGenerator = UISelectionFeedbackGenerator(view: view)
        notificationGenerator = UINotificationFeedbackGenerator(view: view)
        warmUp()
    }

    func configure(settings: AppSettings) {
        hapticsEnabled = settings.isKeyboardHapticsEnabled
        strength = settings.resolvedKeyboardHapticStrength
        soundEnabled = settings.isKeyboardSoundEnabled
    }

    func warmUp() {
        guard hapticsEnabled else { return }
        characterGenerator?.prepare()
        modifierGenerator?.prepare()
        selectionGenerator?.prepare()
    }

    func characterKeyTapped() {
        playClickIfEnabled()
        guard hapticsEnabled else { return }
        let intensity = CGFloat(strength.characterIntensity)
        characterGenerator?.impactOccurred(intensity: intensity)
        characterGenerator?.prepare()
    }

    func modifierKeyTapped() {
        playClickIfEnabled()
        guard hapticsEnabled else { return }
        let intensity = CGFloat(strength.modifierIntensity)
        modifierGenerator?.impactOccurred(intensity: intensity)
        modifierGenerator?.prepare()
    }

    func deleteKeyTapped(isRepeat: Bool = false) {
        if !isRepeat {
            playClickIfEnabled()
        }
        guard hapticsEnabled else { return }
        if isRepeat {
            deleteRepeatGenerator?.impactOccurred(intensity: CGFloat(strength.characterIntensity * 0.65))
            deleteRepeatGenerator?.prepare()
        } else {
            modifierGenerator?.impactOccurred(intensity: CGFloat(strength.modifierIntensity * 0.85))
            modifierGenerator?.prepare()
        }
    }

    func cursorMoved() {
        guard hapticsEnabled else { return }
        selectionGenerator?.selectionChanged()
        selectionGenerator?.prepare()
    }

    func accentChanged() {
        guard hapticsEnabled else { return }
        selectionGenerator?.selectionChanged()
        selectionGenerator?.prepare()
    }

    func actionTapped() {
        guard hapticsEnabled else { return }
        modifierGenerator?.impactOccurred(intensity: CGFloat(strength.characterIntensity * 0.9))
        modifierGenerator?.prepare()
    }

    func notifySuccess() {
        guard hapticsEnabled else { return }
        notificationGenerator?.notificationOccurred(.success)
        notificationGenerator?.prepare()
    }

    func notifyWarning() {
        guard hapticsEnabled else { return }
        notificationGenerator?.notificationOccurred(.warning)
        notificationGenerator?.prepare()
    }

    func notifyError() {
        guard hapticsEnabled else { return }
        notificationGenerator?.notificationOccurred(.error)
        notificationGenerator?.prepare()
    }

    private func playClickIfEnabled() {
        guard soundEnabled else { return }
        UIDevice.current.playInputClick()
    }
}
