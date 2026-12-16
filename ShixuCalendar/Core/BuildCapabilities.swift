import Foundation

enum BuildCapabilities {
    #if SHIXU_SIDELOAD
    static let cloudKit = false
    static let widgets = false
    #else
    static let cloudKit = true
    static let widgets = true
    #endif
}
