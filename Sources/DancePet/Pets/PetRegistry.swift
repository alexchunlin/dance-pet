/// Every pet the app knows about, in menu order. Add yours at the end of the list.
enum PetRegistry {
    static let all: [Pet.Type] = [
        Thor.self,
        Chomper.self,
        Visor.self,
        Astronaut.self,
    ]

    static func find(_ id: String) -> Pet.Type? {
        all.first { $0.id == id }
    }
}
