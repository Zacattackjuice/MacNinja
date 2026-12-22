import Foundation
import simd

// MARK: - MacNinja 3D mascot model
//
// Runtime loader for the ninja GLB (Resources/NinjaMascot.glb, copied from
// "Raw assets/1 (3).glb"). It is a deliberately small, dependency-free
// glTF-binary reader: nodes with TRS transforms, indexed triangle
// primitives with POSITION / NORMAL, and pbrMetallicRoughness factors.
// Geometry is baked into one normalised model space (height 2, centred on
// x/z) and split into the body plus each eye's rim and pupil so the Metal
// renderer can steer the gaze toward the cursor. Material factors are
// remapped through `NinjaMascotPalette` so the figure adopts the Smart Scan
// violet/magenta palette (the GLB on disk is never modified). New file in
// NinjaKit/ only; nothing upstream is touched.

/// Smart Scan colourway for the ninja, derived from the `.brand` palette
/// (violet base, hot-magenta wash, indigo counter-wash) so the mascot sits
/// naturally in the page instead of the GLB's original orange/red.
enum NinjaMascotPalette {
    struct Material {
        var color: SIMD3<Float> // linear RGB
        var roughness: Float
        var metallic: Float
    }

    /// Converts an sRGB hex literal to linear RGB (glTF base-colour space).
    static func linear(_ hex: UInt32) -> SIMD3<Float> {
        func convert(_ shift: UInt32) -> Float {
            let c = Float((hex >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return SIMD3<Float>(convert(16), convert(8), convert(0))
    }

    static let hat = Material(color: linear(0x7A4BFF), roughness: 0.42, metallic: 0.25)    // hat, handles, talisman
    static let scarf = Material(color: linear(0xF056FF), roughness: 0.40, metallic: 0)    // scarf, tassel beads, chin ball
    static let cloak = Material(color: linear(0x1A0C3D), roughness: 0.52, metallic: 0)    // robe, hood, mask, scabbards
    static let lining = Material(color: linear(0x2A1354), roughness: 0.50, metallic: 0)   // hood lining
    static let skin = Material(color: linear(0xDCCBFF), roughness: 0.55, metallic: 0)     // face
    static let metal = Material(color: linear(0xCFC2FF), roughness: 0.22, metallic: 0.85) // rings, caps
    static let pattern = Material(color: linear(0xF5EEFF), roughness: 0.50, metallic: 0)  // sword diamonds
    static let eyeRim = Material(color: linear(0xF28BE8), roughness: 0.42, metallic: 0)
    static let eyePupil = Material(color: linear(0x130A2C), roughness: 0.14, metallic: 0)

    /// Override keyed by the GLB material name (stable for this asset).
    static func override(forMaterialName name: String) -> Material? {
        switch name {
        case "Material.024": return hat
        case "Material.025": return scarf
        case "Material.023": return cloak
        case "Material.008": return lining
        case "Material.009": return skin
        case "Material.022": return metal
        case "white.001": return pattern
        case "Material.007": return eyeRim
        case "Material.012": return eyePupil
        default: return nil
        }
    }
}

/// One vertex of the ninja mascot. The layout must match `NinjaVIn` in
/// the Metal shader (64 bytes: float3 + float3 + float4 + float4).
struct NinjaMascotVertex {
    var position: SIMD3<Float>
    var normal: SIMD3<Float>
    /// Linear RGB base colour + roughness (from the glTF material).
    var baseColor: SIMD4<Float>
    /// x = metallic, y = part kind (0 body, 1 eye rim, 2 pupil).
    var params: SIMD4<Float>
}

struct NinjaMascotMesh {
    var vertices: [NinjaMascotVertex]
    var indices: [UInt32]
}

/// Parsed ninja: body geometry plus the four steerable eye meshes.
struct NinjaMascotAsset {
    var body: NinjaMascotMesh
    var leftEyeRing: NinjaMascotMesh
    var leftEyePupil: NinjaMascotMesh
    var rightEyeRing: NinjaMascotMesh
    var rightEyePupil: NinjaMascotMesh
    /// Normalised-space bounds (y spans -1…1, model is 2 units tall).
    var boundsMin: SIMD3<Float>
    var boundsMax: SIMD3<Float>

    /// Parsed once per process and reused by every Smart Scan visit.
    static let shared: NinjaMascotAsset? = NinjaMascotAsset.loadBundled()

    static func loadBundled() -> NinjaMascotAsset? {
        guard let url = Bundle.main.url(forResource: "NinjaMascot", withExtension: "glb") else {
            NSLog("[NinjaMascot] NinjaMascot.glb is missing from the app bundle")
            return nil
        }
        do {
            return try NinjaMascotAsset(contentsOf: url)
        } catch {
            NSLog("[NinjaMascot] Failed to parse NinjaMascot.glb: \(error)")
            return nil
        }
    }
}

enum NinjaMascotError: Error, CustomStringConvertible {
    case invalidFormat(String)
    case missingResource(String)

    var description: String {
        switch self {
        case .invalidFormat(let detail): return "Invalid GLB: \(detail)"
        case .missingResource(let name): return "Missing resource: \(name)"
        }
    }
}

// MARK: - GLB decoding

private struct NinjaGLTF: Decodable {
    struct Scene: Decodable { let nodes: [Int]? }
    struct Node: Decodable {
        let name: String?
        let mesh: Int?
        let children: [Int]?
        let translation: [Float]?
        let rotation: [Float]?
        let scale: [Float]?
    }
    struct Primitive: Decodable {
        let attributes: [String: Int]
        let indices: Int?
        let material: Int?
    }
    struct Mesh: Decodable { let primitives: [Primitive] }
    struct Accessor: Decodable {
        let bufferView: Int?
        let byteOffset: Int?
        let componentType: Int
        let count: Int
        let type: String
    }
    struct BufferView: Decodable {
        let byteOffset: Int?
        let byteLength: Int
        let byteStride: Int?
    }
    struct PBR: Decodable {
        let baseColorFactor: [Float]?
        let metallicFactor: Float?
        let roughnessFactor: Float?
    }
    struct Material: Decodable {
        let name: String?
        let pbrMetallicRoughness: PBR?
    }

    let scene: Int?
    let scenes: [Scene]?
    let nodes: [Node]
    let meshes: [Mesh]
    let accessors: [Accessor]
    let bufferViews: [BufferView]
    let materials: [Material]?
}

private struct NinjaGLBBinary {
    let doc: NinjaGLTF
    let bin: Data

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count >= 20 else { throw NinjaMascotError.invalidFormat("file is too small") }
        let magic = data.readUInt32LE(at: 0)
        let version = data.readUInt32LE(at: 4)
        guard magic == 0x4654_6C67 else { throw NinjaMascotError.invalidFormat("bad magic") }
        guard version == 2 else { throw NinjaMascotError.invalidFormat("unsupported version \(version)") }

        let total = min(Int(data.readUInt32LE(at: 8)), data.count)
        var offset = 12
        var jsonData: Data?
        var binData: Data?
        while offset + 8 <= total {
            let chunkLength = Int(data.readUInt32LE(at: offset))
            let chunkType = data.readUInt32LE(at: offset + 4)
            let start = offset + 8
            guard start + chunkLength <= total else { break }
            if chunkType == 0x4E4F_534A {
                jsonData = data.subdata(in: start..<(start + chunkLength))
            } else if chunkType == 0x004E_4942 {
                binData = data.subdata(in: start..<(start + chunkLength))
            }
            offset = start + chunkLength
        }
        guard let jsonData else { throw NinjaMascotError.invalidFormat("missing JSON chunk") }
        self.doc = try JSONDecoder().decode(NinjaGLTF.self, from: jsonData)
        self.bin = binData ?? Data()
    }
}

private extension Data {
    func readUInt32LE(at offset: Int) -> UInt32 {
        withUnsafeBytes { raw in
            UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }
}

private struct NinjaGeometryReader {
    let doc: NinjaGLTF
    let bin: Data

    func vectors(_ accessorIndex: Int) throws -> [SIMD3<Float>] {
        guard accessorIndex >= 0, accessorIndex < doc.accessors.count else {
            throw NinjaMascotError.invalidFormat("accessor \(accessorIndex) out of range")
        }
        let acc = doc.accessors[accessorIndex]
        guard acc.componentType == 5126, acc.type == "VEC3",
              let bvIndex = acc.bufferView, bvIndex >= 0, bvIndex < doc.bufferViews.count else {
            throw NinjaMascotError.invalidFormat("unsupported vertex accessor")
        }
        let bv = doc.bufferViews[bvIndex]
        let stride = bv.byteStride ?? 12
        let base = (bv.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        guard acc.count == 0 || base + stride * (acc.count - 1) + 12 <= bin.count else {
            throw NinjaMascotError.invalidFormat("vertex accessor out of bounds")
        }
        var out = [SIMD3<Float>]()
        out.reserveCapacity(acc.count)
        bin.withUnsafeBytes { raw in
            for i in 0..<acc.count {
                let o = base + i * stride
                let x = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: UInt32.self)))
                let y = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o + 4, as: UInt32.self)))
                let z = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o + 8, as: UInt32.self)))
                out.append(SIMD3<Float>(x, y, z))
            }
        }
        return out
    }

    func indices(_ accessorIndex: Int) throws -> [UInt32] {
        guard accessorIndex >= 0, accessorIndex < doc.accessors.count else {
            throw NinjaMascotError.invalidFormat("index accessor out of range")
        }
        let acc = doc.accessors[accessorIndex]
        guard acc.type == "SCALAR", let bvIndex = acc.bufferView,
              bvIndex >= 0, bvIndex < doc.bufferViews.count else {
            throw NinjaMascotError.invalidFormat("unsupported index accessor")
        }
        let size: Int
        switch acc.componentType {
        case 5121: size = 1
        case 5123: size = 2
        case 5125: size = 4
        default: throw NinjaMascotError.invalidFormat("unsupported index width \(acc.componentType)")
        }
        let bv = doc.bufferViews[bvIndex]
        let stride = bv.byteStride ?? size
        let base = (bv.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        guard acc.count == 0 || base + stride * (acc.count - 1) + size <= bin.count else {
            throw NinjaMascotError.invalidFormat("index accessor out of bounds")
        }
        var out = [UInt32]()
        out.reserveCapacity(acc.count)
        bin.withUnsafeBytes { raw in
            for i in 0..<acc.count {
                let o = base + i * stride
                switch acc.componentType {
                case 5121:
                    out.append(UInt32(raw.loadUnaligned(fromByteOffset: o, as: UInt8.self)))
                case 5123:
                    out.append(UInt32(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: UInt16.self))))
                default:
                    out.append(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: UInt32.self)))
                }
            }
        }
        return out
    }
}

// MARK: - Scene baking

private struct NinjaRawPrimitive {
    let nodeName: String
    let materialName: String
    let primitiveIndex: Int
    let positions: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
    let indices: [UInt32]
    let baseColor: SIMD4<Float>
    let metallic: Float
}

private func ninjaLocalMatrix(_ node: NinjaGLTF.Node) -> simd_float4x4 {
    var m = matrix_identity_float4x4
    if let q = node.rotation, q.count == 4 {
        let (x, y, z, w) = (q[0], q[1], q[2], q[3])
        let xx = x * x, yy = y * y, zz = z * z
        let xy = x * y, xz = x * z, yz = y * z
        let wx = w * x, wy = w * y, wz = w * z
        m = simd_float4x4(columns: (
            SIMD4<Float>(1 - 2 * (yy + zz), 2 * (xy + wz), 2 * (xz - wy), 0),
            SIMD4<Float>(2 * (xy - wz), 1 - 2 * (xx + zz), 2 * (yz + wx), 0),
            SIMD4<Float>(2 * (xz + wy), 2 * (yz - wx), 1 - 2 * (xx + yy), 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }
    if let s = node.scale, s.count == 3 {
        m.columns.0 *= s[0]
        m.columns.1 *= s[1]
        m.columns.2 *= s[2]
    }
    if let t = node.translation, t.count == 3 {
        m.columns.3 = SIMD4<Float>(t[0], t[1], t[2], 1)
    }
    return m
}

private final class NinjaMeshBuilder {
    private(set) var vertices: [NinjaMascotVertex] = []
    private(set) var indices: [UInt32] = []

    func append(_ raw: NinjaRawPrimitive, center: SIMD3<Float>, scale: Float, kind: Float) {
        let base = UInt32(vertices.count)
        vertices.reserveCapacity(vertices.count + raw.positions.count)
        for i in 0..<raw.positions.count {
            let p = (raw.positions[i] - center) * scale
            let n = i < raw.normals.count ? raw.normals[i] : SIMD3<Float>(0, 1, 0)
            vertices.append(NinjaMascotVertex(
                position: p,
                normal: n,
                baseColor: raw.baseColor,
                params: SIMD4<Float>(raw.metallic, kind, 0, 0)
            ))
        }
        indices.reserveCapacity(indices.count + raw.indices.count)
        for index in raw.indices {
            indices.append(base + index)
        }
    }

    var mesh: NinjaMascotMesh { NinjaMascotMesh(vertices: vertices, indices: indices) }
}

extension NinjaMascotAsset {
    init(contentsOf url: URL) throws {
        let glb = try NinjaGLBBinary(contentsOf: url)
        let doc = glb.doc
        let reader = NinjaGeometryReader(doc: doc, bin: glb.bin)

        // 1. World matrix for every node reachable from the scene roots.
        var world = [simd_float4x4?](repeating: nil, count: doc.nodes.count)
        func visit(_ index: Int, _ parent: simd_float4x4) {
            guard index >= 0, index < doc.nodes.count else { return }
            let m = parent * ninjaLocalMatrix(doc.nodes[index])
            world[index] = m
            for child in doc.nodes[index].children ?? [] { visit(child, m) }
        }
        let sceneIndex = doc.scene ?? 0
        if let scenes = doc.scenes, sceneIndex >= 0, sceneIndex < scenes.count,
           let roots = scenes[sceneIndex].nodes, !roots.isEmpty {
            for root in roots { visit(root, matrix_identity_float4x4) }
        } else {
            for (i, node) in doc.nodes.enumerated() where node.mesh != nil {
                world[i] = ninjaLocalMatrix(node)
            }
        }

        // 2. Flatten every primitive into world space.
        var raws: [NinjaRawPrimitive] = []
        var rawMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var rawMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for (nodeIndex, node) in doc.nodes.enumerated() {
            guard let meshIndex = node.mesh, meshIndex >= 0, meshIndex < doc.meshes.count,
                  let m = world[nodeIndex] else { continue }
            let upper = simd_float3x3(
                SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z),
                SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z)
            )
            let normalMatrix: simd_float3x3
            if abs(simd_determinant(upper)) > 1e-9 {
                normalMatrix = simd_transpose(simd_inverse(upper))
            } else {
                normalMatrix = upper
            }

            for (primIndex, prim) in doc.meshes[meshIndex].primitives.enumerated() {
                guard let positionIndex = prim.attributes["POSITION"] else { continue }
                let localPositions = try reader.vectors(positionIndex)
                let localNormals: [SIMD3<Float>]
                if let normalIndex = prim.attributes["NORMAL"] {
                    localNormals = try reader.vectors(normalIndex)
                } else {
                    localNormals = []
                }
                var positions = [SIMD3<Float>]()
                positions.reserveCapacity(localPositions.count)
                var normals = [SIMD3<Float>]()
                normals.reserveCapacity(localPositions.count)
                for (i, p) in localPositions.enumerated() {
                    let wp = m * SIMD4<Float>(p.x, p.y, p.z, 1)
                    let worldPos = SIMD3<Float>(wp.x, wp.y, wp.z)
                    positions.append(worldPos)
                    rawMin = simd_min(rawMin, worldPos)
                    rawMax = simd_max(rawMax, worldPos)
                    let localNormal = i < localNormals.count ? localNormals[i] : SIMD3<Float>(0, 1, 0)
                    let transformed = normalMatrix * localNormal
                    let length = simd_length(transformed)
                    normals.append(length > 1e-8 ? transformed / length : SIMD3<Float>(0, 1, 0))
                }
                let indices: [UInt32]
                if let indexAccessor = prim.indices {
                    indices = try reader.indices(indexAccessor)
                } else {
                    indices = (0..<UInt32(clamping: localPositions.count)).map { $0 }
                }

                var baseColor = SIMD4<Float>(0.8, 0.8, 0.8, 0.5)
                var metallic: Float = 0.0
                var materialName = ""
                if let materialIndex = prim.material,
                   let materials = doc.materials,
                   materialIndex >= 0, materialIndex < materials.count {
                    let material = materials[materialIndex]
                    materialName = material.name ?? ""
                    if let pbr = material.pbrMetallicRoughness {
                        let factor = pbr.baseColorFactor ?? []
                        baseColor = SIMD4<Float>(
                            factor.count > 0 ? factor[0] : 0.8,
                            factor.count > 1 ? factor[1] : 0.8,
                            factor.count > 2 ? factor[2] : 0.8,
                            pbr.roughnessFactor ?? 0.6
                        )
                        metallic = pbr.metallicFactor ?? 0.0
                    }
                }
                // Smart Scan colourway: remap the GLB's original orange/red
                // factors into the violet/magenta brand palette.
                if let tint = NinjaMascotPalette.override(forMaterialName: materialName) {
                    baseColor = SIMD4<Float>(tint.color.x, tint.color.y, tint.color.z, tint.roughness)
                    metallic = tint.metallic
                } else if prim.material == nil {
                    // Unmaterialed primitives (hat underside) sit in deep
                    // shadow — give them a dark violet so they never flash grey.
                    let shadow = NinjaMascotPalette.cloak.color * 1.6
                    baseColor = SIMD4<Float>(shadow.x, shadow.y, shadow.z, 0.6)
                    metallic = 0.0
                }
                raws.append(NinjaRawPrimitive(
                    nodeName: node.name ?? "",
                    materialName: materialName,
                    primitiveIndex: primIndex,
                    positions: positions,
                    normals: normals,
                    indices: indices,
                    baseColor: baseColor,
                    metallic: metallic
                ))
            }
        }

        // 3. Normalise: model height becomes 2 units, centred on x/z/y.
        let extent = rawMax - rawMin
        guard extent.y > 1e-6 else { throw NinjaMascotError.invalidFormat("empty geometry") }
        let scale = 2.0 / extent.y
        let center = (rawMin + rawMax) * 0.5

        let body = NinjaMeshBuilder()
        let leftRing = NinjaMeshBuilder()
        let leftPupil = NinjaMeshBuilder()
        let rightRing = NinjaMeshBuilder()
        let rightPupil = NinjaMeshBuilder()

        for raw in raws {
            let isEye = raw.nodeName.lowercased().hasPrefix("eye")
            if !isEye {
                body.append(raw, center: center, scale: scale, kind: 0)
                continue
            }
            // Eye side from its position in normalised X (+X is the viewer's
            // right, matching the model's front view).
            var sumX: Float = 0
            for p in raw.positions { sumX += p.x }
            let rawCenterX = raw.positions.isEmpty ? 0 : sumX / Float(raw.positions.count)
            let normalizedX = (rawCenterX - center.x) * scale
            let isRight = normalizedX >= 0

            // Material.007 is the warm rim around the eye, Material.012 the
            // glossy pupil dome in front of it. Fall back to primitive order.
            let lowerName = raw.materialName.lowercased()
            let isPupil: Bool
            if lowerName.contains("012") {
                isPupil = true
            } else if lowerName.contains("007") {
                isPupil = false
            } else {
                isPupil = raw.primitiveIndex > 0
            }
            let kind: Float = isPupil ? 2 : 1
            let target: NinjaMeshBuilder
            switch (isRight, isPupil) {
            case (true, true): target = rightPupil
            case (true, false): target = rightRing
            case (false, true): target = leftPupil
            case (false, false): target = leftRing
            }
            target.append(raw, center: center, scale: scale, kind: kind)
        }

        self.init(
            body: body.mesh,
            leftEyeRing: leftRing.mesh,
            leftEyePupil: leftPupil.mesh,
            rightEyeRing: rightRing.mesh,
            rightEyePupil: rightPupil.mesh,
            boundsMin: (rawMin - center) * scale,
            boundsMax: (rawMax - center) * scale
        )
    }
}
