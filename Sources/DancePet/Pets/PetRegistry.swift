/// Every pet the app knows about, in menu order. Add yours at the end of the list.
enum PetRegistry {
    static let all: [Pet.Type] = [
        Chomper.self,
        Visor.self,
        Astronaut.self,
        Pip.self,
        PixelPip.self,
        Cosmo.self,
        PixelCosmo.self,
        Bolt.self,
        PixelBolt.self,
    ]

    static func find(_ id: String) -> Pet.Type? {
        all.first { $0.id == id }
    }
}
