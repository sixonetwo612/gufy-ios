import UIKit

// Shake to shuffle: every window tells the app when the phone was shaken. PlayerModel listens
// (it checks the setting, that the app is in front, and the 3 second wait).
extension Notification.Name {
    static let gufyDeviceShaken = Notification.Name("gufy.deviceShaken")
}

extension UIWindow {
    public override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .gufyDeviceShaken, object: nil)
        }
    }
}
