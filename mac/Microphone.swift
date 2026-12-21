import AppKit
import AVFoundation

// Merely negotiating AUDIN must never prompt or open the physical microphone.
// Ask only for enabled capture at login or an explicit click in an active session.
@MainActor
enum Microphone {
    enum Decision {case disabled, allowed, ask, denied}

    static func decision(enabled:Bool,status:AVAuthorizationStatus)->Decision {
        guard enabled else{return .disabled}
        switch status {
        case .authorized: return .allowed
        case .notDetermined: return .ask
        case .denied,.restricted: return .denied
        @unknown default: return .denied
        }
    }

    static func current(_ enabled:Bool)->Decision {
        guard enabled else{return .disabled}
        #if PREVIEW
        return .denied
        #else
        return decision(enabled:true,status:AVCaptureDevice.authorizationStatus(for:.audio))
        #endif
    }

    static func request() async ->Bool {
        #if PREVIEW
        return false
        #else
        return await AVCaptureDevice.requestAccess(for:.audio)
        #endif
    }

    private static func settings(){
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    static func liveDenied(){
        #if !PREVIEW
        let alert=NSAlert()
        alert.messageText=L("micDenied")
        alert.addButton(withTitle:L("micSettings"))
        alert.addButton(withTitle:L("cancel")).keyEquivalent="\u{1b}"
        if alert.runModal() == .alertFirstButtonReturn {settings()}
        #endif
    }

    static func continueWithoutInput()->Bool {
        #if PREVIEW
        return true
        #else
        let alert=NSAlert()
        alert.messageText=L("micDenied")
        alert.informativeText=L("micHelp")
        alert.addButton(withTitle:L("micContinue"))
        alert.addButton(withTitle:L("micSettings"))
        alert.addButton(withTitle:L("cancel")).keyEquivalent="\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn:
            settings()
            return false
        default: return false
        }
        #endif
    }
}
