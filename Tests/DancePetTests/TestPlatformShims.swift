#if os(Windows)
@testable import DancePet

// Disambiguate DancePet's Double-backed geometry types from Foundation's CG* types in tests.
typealias CGFloat = DancePet.CGFloat
typealias CGPoint = DancePet.CGPoint
typealias CGSize = DancePet.CGSize
typealias CGRect = DancePet.CGRect
#endif
