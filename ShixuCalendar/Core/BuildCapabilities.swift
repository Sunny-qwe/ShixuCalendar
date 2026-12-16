import Foundation

enum BuildCapabilities {
    #if SHIXU_SIDELOAD
    static let cloudKit = false
    static let widgets = false
    #elseif targetEnvironment(simulator)
    // CI runs unsigned simulator apps, which have no CloudKit entitlements.
    // Avoid creating CKContainer there; standard device builds retain iCloud.
    static let cloudKit = false
    static let widgets = true
    #else
    static let cloudKit = true
    static let widgets = true
    #endif
}
