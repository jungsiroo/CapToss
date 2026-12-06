import Foundation

/// Tiny two-language helper: Korean when the system prefers it, English otherwise.
let prefersKorean = Locale.preferredLanguages.first?.hasPrefix("ko") ?? false
func L(_ en: String, _ ko: String) -> String { prefersKorean ? ko : en }
