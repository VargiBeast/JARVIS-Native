import SwiftUI
import SceneKit

/// Cinematic holographic Earth + energy pedestal centerpiece.
/// Uses the bundled 8K NASA Blue Marble texture enhanced with custom SceneKit Metal shaders
/// for deep sapphire oceans, crisp sculpted continents, delicate clouds, organic warm city lights,
/// and a razor-sharp electric cyan Fresnel atmospheric rim.
struct OrbVisualizerView: View {
    let state: AssistantState

    var body: some View {
        GeometryReader { proxy in
            let globeScale = min(proxy.size.width * 0.90, proxy.size.height)

            ZStack {
                // Soft deep-blue cosmic halo behind the globe (prevents harsh black void)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                accent.opacity(0.30),
                                JARVISTheme.Colors.blue.opacity(0.22),
                                JARVISTheme.Colors.blueDeep.opacity(0.14),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: globeScale * 0.14,
                            endRadius: globeScale * 0.62
                        )
                    )
                    .frame(width: globeScale * 1.35, height: globeScale * 1.35)
                    .blur(radius: 28)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * 0.45)

                // Full-bounds SceneKit 3D scene so vertical FOV keeps Earth + pedestal framed cleanly
                // at any aspect ratio (1440x900 through ultrawide).
                EarthSceneView(accent: nsAccent)
                    .frame(width: proxy.size.width, height: proxy.size.height)

                // Centered crisp wordmark across lower-center face of the globe
                VStack(spacing: max(3, globeScale * 0.006)) {
                    Text("J.A.R.V.I.S.")
                        .font(.system(size: max(30, min(64, globeScale * 0.072)), weight: .medium, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    Color.white,
                                    Color(red: 0.88, green: 0.96, blue: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .tracking(max(8, min(16, globeScale * 0.019)))
                        .shadow(color: Color.black.opacity(0.65), radius: 10, x: 0, y: 2)
                        .shadow(color: accent.opacity(0.95), radius: 14)
                        .shadow(color: JARVISTheme.Colors.blue.opacity(0.70), radius: 28)

                    Text("YOUR PERSONAL AI ASSISTANT")
                        .font(.system(size: max(9.5, min(14.5, globeScale * 0.0175)), weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 0.88, green: 0.96, blue: 1.0).opacity(0.95))
                        .tracking(max(2.6, min(4.8, globeScale * 0.006)))
                        .shadow(color: Color.black.opacity(0.70), radius: 8, x: 0, y: 1)
                        .shadow(color: accent.opacity(0.75), radius: 10)
                }
                .position(x: proxy.size.width / 2, y: proxy.size.height * 0.56)
            }
        }
        .allowsHitTesting(false)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var accent: Color {
        switch state {
        case .idle, .listening, .speaking: return JARVISTheme.Colors.cyan
        case .thinking, .executing: return JARVISTheme.Colors.blueElectric
        case .waiting: return JARVISTheme.Colors.blueSoft
        case .error: return JARVISTheme.Colors.statusError
        }
    }

    private var nsAccent: NSColor {
        switch state {
        case .idle, .listening, .speaking:
            return NSColor(red: 0.14, green: 0.84, blue: 1.0, alpha: 1.0)
        case .thinking, .executing:
            return NSColor(red: 0.20, green: 0.58, blue: 1.0, alpha: 1.0)
        case .waiting:
            return NSColor(red: 0.36, green: 0.70, blue: 1.0, alpha: 1.0)
        case .error:
            return NSColor(red: 1.0, green: 0.34, blue: 0.36, alpha: 1.0)
        }
    }
}

// MARK: - SceneKit Earth

struct EarthSceneView: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    var accent: NSColor
    var sphereOnly = false

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = buildScene(coordinator: context.coordinator)
        view.backgroundColor = .clear
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.isPlaying = !reduceMotion
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        nsView.isPlaying = !reduceMotion && phase == .active
        nsView.scene?.isPaused = reduceMotion || phase != .active
        let c = context.coordinator
        guard c.lastAccent != accent else { return }
        c.lastAccent = accent
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.45
        for mat in c.ringMaterials {
            mat.emission.contents = accent
        }
        for mat in c.beamMaterials {
            mat.multiply.contents = accent
        }
        c.atmoMaterial?.setValue(
            SCNVector3(accent.redComponent, accent.greenComponent, accent.blueComponent),
            forKey: "uRimColor"
        )
        SCNTransaction.commit()
    }

    final class Coordinator {
        var lastAccent: NSColor?
        var ringMaterials: [SCNMaterial] = []
        var beamMaterials: [SCNMaterial] = []
        var atmoMaterial: SCNMaterial?
    }

    // MARK: - Scene Construction

    private func buildScene(coordinator: Coordinator) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear

        // Camera slightly elevated looking across the pedestal & Earth
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 39
        cameraNode.camera?.zNear = 0.1
        cameraNode.camera?.zFar = 50
        cameraNode.position = SCNVector3(0, 0.26, 5.45)
        cameraNode.look(at: SCNVector3(0, -0.10, 0))
        scene.rootNode.addChildNode(cameraNode)

        // Restrained directional key light from top-front (keeps oceans dark & dramatic!)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.color = NSColor(red: 0.78, green: 0.90, blue: 1.0, alpha: 1.0)
        key.light?.intensity = 720
        key.eulerAngles = SCNVector3(-0.78, 0.30, 0)
        scene.rootNode.addChildNode(key)

        // Gentle cool rim fill from left
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.color = NSColor(red: 0.10, green: 0.44, blue: 0.95, alpha: 1.0)
        fill.light?.intensity = 120
        fill.position = SCNVector3(-2.6, -0.4, 2.2)
        scene.rootNode.addChildNode(fill)

        // Subtle upward bounce from pedestal core
        let bounce = SCNNode()
        bounce.light = SCNLight()
        bounce.light?.type = .omni
        bounce.light?.color = NSColor(red: 0.08, green: 0.70, blue: 1.0, alpha: 1.0)
        bounce.light?.intensity = 135
        bounce.position = SCNVector3(0, -1.60, 0.9)
        scene.rootNode.addChildNode(bounce)

        // Very low deep-space ambient so dark oceans stay rich midnight blue
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = NSColor(red: 0.04, green: 0.10, blue: 0.26, alpha: 1.0)
        ambient.light?.intensity = 85
        scene.rootNode.addChildNode(ambient)

        let centerY: Float = 0.16
        let earthRadius: CGFloat = 1.08

        let earthRoot = SCNNode()
        earthRoot.position = SCNVector3(0, centerY, 0)
        scene.rootNode.addChildNode(earthRoot)

        // SCNSphere puts u=0.5 (Prime Meridian: Europe/Africa) at +Z.
        // Yaw ~ -0.82 rad & tilt ~ 0.30 rad places Europe, Mediterranean & Africa dead-center.
        let earthGroup = SCNNode()
        earthGroup.eulerAngles = SCNVector3(0.30, -0.82, -0.04)
        earthRoot.addChildNode(earthGroup)

        // High-res 8K NASA Blue Marble Earth sphere
        let earth = SCNSphere(radius: earthRadius)
        earth.segmentCount = 192
        let earthMat = SCNMaterial()
        earthMat.lightingModel = .physicallyBased
        earthMat.metalness.contents = 0.04
        earthMat.roughness.contents = 0.78

        if let img = loadEarthTexture() {
            earthMat.diffuse.contents = img
            earthMat.diffuse.wrapS = .repeat
            earthMat.diffuse.wrapT = .clamp
        } else {
            earthMat.diffuse.contents = NSColor(red: 0.03, green: 0.15, blue: 0.42, alpha: 1)
        }

        earthMat.shaderModifiers = [
            .fragment: Self.earthFragmentShader
        ]
        earth.firstMaterial = earthMat

        let earthNode = SCNNode(geometry: earth)
        earthGroup.addChildNode(earthNode)

        if sphereOnly {
            cameraNode.camera?.fieldOfView = 23.2
            cameraNode.look(at: SCNVector3(0, centerY, 0))
            earthNode.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 105)))
            return scene
        }

        // Tight razor-crisp Fresnel atmospheric corona (no milky haze over continents!)
        let atmo = SCNSphere(radius: earthRadius * 1.068)
        atmo.segmentCount = 96
        let atmoMat = SCNMaterial()
        atmoMat.lightingModel = .constant
        atmoMat.diffuse.contents = NSColor.clear
        atmoMat.writesToDepthBuffer = false
        atmoMat.readsFromDepthBuffer = true
        atmoMat.blendMode = .add
        atmoMat.cullMode = .back
        atmoMat.setValue(SCNVector3(0.14, 0.84, 1.0), forKey: "uRimColor")
        atmoMat.shaderModifiers = [
            .fragment: Self.atmosphereFragmentShader
        ]
        atmo.firstMaterial = atmoMat
        coordinator.atmoMaterial = atmoMat
        earthRoot.addChildNode(SCNNode(geometry: atmo))

        // Soft ambient wide glow plane behind Earth (fades cleanly to transparent)
        let haloPlane = SCNPlane(width: 3.35, height: 3.35)
        let haloMat = SCNMaterial()
        haloMat.lightingModel = .constant
        haloMat.diffuse.contents = makeRadialGlowImage(
            size: 512,
            stops: [
                (0.00, (0.38, 0.88, 1.00, 0.42)),
                (0.30, (0.10, 0.56, 1.00, 0.24)),
                (0.56, (0.03, 0.26, 0.84, 0.10)),
                (1.00, (0.00, 0.00, 0.00, 0.00))
            ]
        )
        haloMat.writesToDepthBuffer = false
        haloMat.blendMode = .add
        haloPlane.firstMaterial = haloMat
        let haloNode = SCNNode(geometry: haloPlane)
        haloNode.position = SCNVector3(0, 0, -1.25)
        earthRoot.addChildNode(haloNode)

        // Feathered vertical polar energy flares (strictly premultiplied alpha CGContext — zero hard edges!)
        addPolarFlares(to: scene.rootNode, centerY: centerY, earthRadius: Float(earthRadius), coordinator: coordinator)

        // Ultra-thin wispy tilted orbital rings sweeping wide around Earth
        let ringConfigs: [(radius: CGFloat, thickness: CGFloat, rx: Float, ry: Float, rz: Float, opacity: Double, speed: Double)] = [
            (1.36, 0.0032, Float.pi / 2.22, 0.16, -0.32, 0.48, 38),
            (1.58, 0.0024, Float.pi / 2.38, -0.34, 0.24, 0.34, -48),
            (1.86, 0.0020, Float.pi / 2.12, 0.46, -0.18, 0.24, 62),
            (2.14, 0.0018, Float.pi / 2.52, -0.18, 0.40, 0.18, -74)
        ]

        for cfg in ringConfigs {
            let ring = makeGlowRing(radius: cfg.radius, thickness: cfg.thickness, opacity: cfg.opacity, coordinator: coordinator)
            ring.position = SCNVector3(0, centerY, 0)
            ring.eulerAngles = SCNVector3(cfg.rx, cfg.ry, cfg.rz)
            let spin = SCNAction.repeatForever(
                SCNAction.rotateBy(x: 0, y: CGFloat(cfg.speed > 0 ? 1 : -1) * CGFloat.pi * 2, z: 0, duration: abs(cfg.speed))
            )
            ring.runAction(spin)
            scene.rootNode.addChildNode(ring)
        }

        // Sleek multi-tiered holographic circular pedestal below Earth
        addPedestal(to: scene.rootNode, y: -1.16, coordinator: coordinator)

        // Fine ambient orbiting stardust motes
        addOrbitalParticles(to: scene.rootNode, centerY: centerY)

        // Calm, majestic rotation (keeps Europe/Africa in view smoothly for a long time)
        let rotate = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 240))
        earthGroup.runAction(rotate)

        return scene
    }

    // MARK: - Feathered Polar Flares (Zero Hard Edges)

    private func addPolarFlares(to root: SCNNode, centerY: Float, earthRadius: Float, coordinator: Coordinator) {
        let flareTex = makeRadialGlowImage(
            size: 256,
            stops: [
                (0.00, (1.00, 1.00, 1.00, 0.95)),
                (0.14, (0.52, 0.94, 1.00, 0.72)),
                (0.38, (0.10, 0.62, 1.00, 0.24)),
                (0.70, (0.04, 0.30, 0.85, 0.05)),
                (1.00, (0.00, 0.00, 0.00, 0.00))
            ]
        )
        let flareMat = SCNMaterial()
        flareMat.lightingModel = .constant
        flareMat.diffuse.contents = flareTex
        flareMat.emission.contents = flareTex
        flareMat.emission.intensity = 0.65
        flareMat.transparent.contents = flareTex
        flareMat.transparencyMode = .aOne
        flareMat.writesToDepthBuffer = false
        flareMat.blendMode = .add
        flareMat.isDoubleSided = true
        coordinator.beamMaterials.append(flareMat)

        // North pole soft star flare + narrow tapered vertical ray
        let northFlare = SCNPlane(width: 1.05, height: 0.38)
        northFlare.firstMaterial = flareMat
        let northNode = SCNNode(geometry: northFlare)
        northNode.position = SCNVector3(0, centerY + earthRadius - 0.01, 0.14)
        root.addChildNode(northNode)

        let northRay = SCNPlane(width: 0.24, height: 0.92)
        northRay.firstMaterial = flareMat
        let northRayNode = SCNNode(geometry: northRay)
        northRayNode.position = SCNVector3(0, centerY + earthRadius + 0.14, 0.10)
        root.addChildNode(northRayNode)

        // South pole luminous flare linking gracefully into pedestal energy well
        let southFlare = SCNPlane(width: 1.25, height: 0.44)
        southFlare.firstMaterial = flareMat
        let southNode = SCNNode(geometry: southFlare)
        southNode.position = SCNVector3(0, centerY - earthRadius - 0.08, 0.14)
        root.addChildNode(southNode)

        let southRay = SCNPlane(width: 0.30, height: 0.72)
        southRay.firstMaterial = flareMat
        let southRayNode = SCNNode(geometry: southRay)
        southRayNode.position = SCNVector3(0, centerY - earthRadius - 0.16, 0.08)
        root.addChildNode(southRayNode)
    }

    // MARK: - Sleek Holographic Pedestal

    private func addPedestal(to root: SCNNode, y: Float, coordinator: Coordinator) {
        let pedestal = SCNNode()
        pedestal.position = SCNVector3(0, y, 0)
        root.addChildNode(pedestal)

        // Dark brushed metallic outer plinth
        let baseDisc = SCNCylinder(radius: 1.02, height: 0.055)
        baseDisc.radialSegmentCount = 128
        let baseMat = SCNMaterial()
        baseMat.lightingModel = .physicallyBased
        baseMat.diffuse.contents = NSColor(red: 0.015, green: 0.045, blue: 0.11, alpha: 0.94)
        baseMat.metalness.contents = 0.88
        baseMat.roughness.contents = 0.22
        baseMat.emission.contents = NSColor(red: 0.02, green: 0.16, blue: 0.42, alpha: 1.0)
        baseMat.emission.intensity = 0.35
        baseDisc.firstMaterial = baseMat
        let baseNode = SCNNode(geometry: baseDisc)
        baseNode.position = SCNVector3(0, -0.04, 0)
        pedestal.addChildNode(baseNode)

        // Inner elevated glass core ring
        let innerDisc = SCNCylinder(radius: 0.68, height: 0.065)
        innerDisc.radialSegmentCount = 96
        let innerMat = SCNMaterial()
        innerMat.lightingModel = .physicallyBased
        innerMat.diffuse.contents = NSColor(red: 0.02, green: 0.09, blue: 0.22, alpha: 0.96)
        innerMat.metalness.contents = 0.78
        innerMat.roughness.contents = 0.16
        innerMat.emission.contents = NSColor(red: 0.04, green: 0.32, blue: 0.72, alpha: 1.0)
        innerMat.emission.intensity = 0.42
        innerDisc.firstMaterial = innerMat
        let innerNode = SCNNode(geometry: innerDisc)
        innerNode.position = SCNVector3(0, 0.002, 0)
        pedestal.addChildNode(innerNode)

        // Refined thin glowing concentric neon-cyan pedestal rings
        let rings: [(radius: CGFloat, thickness: CGFloat, yOffset: Float, opacity: Double)] = [
            (0.42, 0.009, 0.040, 0.85),
            (0.68, 0.010, 0.036, 0.78),
            (1.02, 0.011, 0.000, 0.72),
            (1.28, 0.0055, -0.034, 0.44),
            (1.56, 0.0038, -0.056, 0.26)
        ]

        for r in rings {
            let torus = makeGlowRing(radius: r.radius, thickness: r.thickness, opacity: r.opacity, coordinator: coordinator)
            torus.position = SCNVector3(0, r.yOffset, 0)
            pedestal.addChildNode(torus)
        }

        // Soft glowing blue energy pool across pedestal surface
        let pool = SCNPlane(width: 2.85, height: 2.85)
        let poolMat = SCNMaterial()
        poolMat.lightingModel = .constant
        poolMat.diffuse.contents = makeRadialGlowImage(
            size: 512,
            stops: [
                (0.00, (0.90, 0.98, 1.00, 0.78)),
                (0.14, (0.28, 0.86, 1.00, 0.56)),
                (0.36, (0.05, 0.46, 0.98, 0.24)),
                (0.68, (0.02, 0.20, 0.65, 0.06)),
                (1.00, (0.00, 0.00, 0.00, 0.00))
            ]
        )
        poolMat.writesToDepthBuffer = false
        poolMat.blendMode = .add
        pool.firstMaterial = poolMat
        let poolNode = SCNNode(geometry: pool)
        poolNode.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        poolNode.position = SCNVector3(0, 0.045, 0)
        pedestal.addChildNode(poolNode)

        // Subtle downward reflection sheen beneath pedestal (soft radial, zero clipped cylinder!)
        let reflect = SCNPlane(width: 2.40, height: 0.72)
        let reflectMat = SCNMaterial()
        reflectMat.lightingModel = .constant
        reflectMat.diffuse.contents = makeRadialGlowImage(
            size: 256,
            stops: [
                (0.00, (0.12, 0.62, 1.00, 0.34)),
                (0.45, (0.04, 0.30, 0.78, 0.14)),
                (1.00, (0.00, 0.00, 0.00, 0.00))
            ]
        )
        reflectMat.writesToDepthBuffer = false
        reflectMat.blendMode = .add
        reflect.firstMaterial = reflectMat
        let reflectNode = SCNNode(geometry: reflect)
        reflectNode.position = SCNVector3(0, -0.26, 0)
        pedestal.addChildNode(reflectNode)
    }

    // MARK: - Ambient Stardust Particles

    private func addOrbitalParticles(to root: SCNNode, centerY: Float) {
        let holder = SCNNode()
        holder.position = SCNVector3(0, centerY, 0)
        root.addChildNode(holder)

        let dotGeo = SCNSphere(radius: 0.0085)
        let dotMat = SCNMaterial()
        dotMat.lightingModel = .constant
        dotMat.diffuse.contents = NSColor(red: 0.72, green: 0.94, blue: 1.0, alpha: 0.85)
        dotMat.emission.contents = NSColor(red: 0.34, green: 0.86, blue: 1.0, alpha: 1.0)
        dotMat.emission.intensity = 1.2
        dotGeo.firstMaterial = dotMat

        var seed: UInt64 = 0x1337_BEEF_CAFE_0042
        func rand() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0xFFFF) / 65535.0
        }

        for _ in 0..<26 {
            let angle = rand() * Double.pi * 2
            let dist = 1.32 + rand() * 0.72
            let y = (rand() - 0.5) * 1.65
            let node = SCNNode(geometry: dotGeo)
            let s = Float(0.4 + rand() * 0.8)
            node.scale = SCNVector3(s, s, s)
            node.position = SCNVector3(Float(cos(angle) * dist), Float(y), Float(sin(angle) * dist * 0.70))
            holder.addChildNode(node)
        }

        let drift = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 92))
        holder.runAction(drift)
    }

    // MARK: - Helpers

    private func makeGlowRing(radius: CGFloat, thickness: CGFloat, opacity: Double, coordinator: Coordinator) -> SCNNode {
        let torus = SCNTorus(ringRadius: radius, pipeRadius: thickness)
        torus.ringSegmentCount = 144
        torus.pipeSegmentCount = 16
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = NSColor(red: 0.56, green: 0.94, blue: 1.0, alpha: CGFloat(opacity))
        mat.emission.contents = NSColor(red: 0.14, green: 0.80, blue: 1.0, alpha: 1.0)
        mat.emission.intensity = CGFloat(0.65 + opacity * 0.65)
        mat.blendMode = .add
        mat.writesToDepthBuffer = false
        torus.firstMaterial = mat
        coordinator.ringMaterials.append(mat)
        return SCNNode(geometry: torus)
    }

    private func loadEarthTexture() -> NSImage? {
        let packaged = Bundle.main.url(forResource: "JARVIS_JARVIS", withExtension: "bundle")
            .flatMap { Bundle(url: $0) }
        let resources = packaged ?? Bundle.module
        if let url = resources.url(forResource: "earth-day", withExtension: "jpg"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let url = resources.url(forResource: "earth-day", withExtension: "jpg", subdirectory: "Earth"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSImage(named: "earth_day") ?? NSImage(named: "Earth")
    }

    /// Creates a clean transparent-backed premultiplied RGBA radial glow bitmap with zero hard edges.
    private func makeRadialGlowImage(size: Int, stops: [(CGFloat, (CGFloat, CGFloat, CGFloat, CGFloat))]) -> NSImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return NSImage(size: NSSize(width: size, height: size))
        }

        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
        var components: [CGFloat] = []
        var locations: [CGFloat] = []
        for (loc, rgba) in stops {
            locations.append(loc)
            components.append(contentsOf: [rgba.0, rgba.1, rgba.2, rgba.3])
        }

        if let grad = CGGradient(colorSpace: colorSpace, colorComponents: components, locations: locations, count: stops.count) {
            let center = CGPoint(x: CGFloat(size) * 0.5, y: CGFloat(size) * 0.5)
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: CGFloat(size) * 0.5,
                options: []
            )
        }

        guard let cgImage = ctx.makeImage() else {
            return NSImage(size: NSSize(width: size, height: size))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }

    // MARK: - SceneKit Metal Shader Modifiers

    private static let earthFragmentShader = """
    #pragma body
    float3 N = normalize(_surface.normal);
    float3 V = normalize(_surface.view);
    float ndv = clamp(dot(N, V), 0.0, 1.0);
    float fresnel = pow(1.0 - ndv, 3.3);
    float rimTight = pow(1.0 - ndv, 5.2);

    float3 col = _output.color.rgb;
    float lum = dot(col, float3(0.299, 0.587, 0.114));

    // Cleanly separate deep oceans from continental land in NASA Blue Marble
    float blueLead = col.b - max(col.r, col.g * 0.90);
    float oceanMask = smoothstep(-0.005, 0.06, blueLead) * (1.0 - smoothstep(0.18, 0.34, lum));
    float landMask = 1.0 - oceanMask;

    // Rich deep midnight/cobalt oceans (high contrast against bright continents!)
    float3 deepOcean = mix(
        float3(0.008, 0.055, 0.20),
        float3(0.030, 0.24, 0.66),
        clamp(lum * 3.0 + 0.10, 0.0, 1.0)
    );

    // Crisp sculpted continents in cool cinematic silver-blue / warm sandstone highlights
    float3 crispLand = mix(
        col * float3(1.18, 1.16, 1.12),
        float3(0.56, 0.68, 0.84) * (0.28 + lum * 1.45),
        0.34
    );

    // Slight brightening along top sunlit polar hemisphere
    float polarLight = pow(clamp(N.y * 0.5 + 0.5, 0.0, 1.0), 2.4) * 0.22;
    float3 base = mix(crispLand, deepOcean, oceanMask) * (0.94 + polarLight);

    // Delicate procedural cloud wisps swirling gently over Earth
    float2 uv = _surface.diffuseTexcoord;
    float t = scn_frame.time * 0.008;
    float w1 = sin((uv.x * 22.0 + t * 2.0) + sin(uv.y * 16.0) * 1.5);
    float w2 = cos((uv.y * 28.0 - uv.x * 13.0 - t) + cos(uv.x * 17.0));
    float w3 = sin((uv.x * 46.0 + uv.y * 32.0 + t * 1.4));
    float cloud = smoothstep(0.72, 1.48, (w1 * 0.45 + w2 * 0.35 + w3 * 0.25) + 0.42);
    float latFade = 0.45 + 0.55 * sin(uv.y * 3.14159);
    base = mix(base, float3(0.78, 0.90, 1.0), cloud * 0.22 * latFade);

    // Organic pinpoint warm golden city lights strictly on land (tiny soft circles, ZERO squares!)
    float2 gridUV = uv * float2(460.0, 230.0);
    float2 cell = floor(gridUV);
    float2 f = fract(gridUV) - 0.5;
    float rnd = fract(sin(dot(cell, float2(127.1, 311.7))) * 43758.5453);
    float rnd2 = fract(sin(dot(cell, float2(269.5, 183.3))) * 43758.5453);
    float dotDist = length(f - (float2(rnd, rnd2) - 0.5) * 0.42);
    float pinpoint = smoothstep(0.24, 0.02, dotDist) * step(0.88, rnd);
    // Concentrate softly in mid-latitude population belts (Europe / Mediterranean / Asia / Americas)
    float popBelt = smoothstep(0.14, 0.34, uv.y) * smoothstep(0.86, 0.62, uv.y);
    float landStrict = smoothstep(0.72, 0.96, landMask);
    float3 cityLights = float3(1.0, 0.76, 0.38) * pinpoint * popBelt * landStrict * 0.85;

    // Electric cyan atmospheric rim strictly hugging the sphere silhouette
    float3 rimColor = float3(0.14, 0.82, 1.0);
    float3 finalCol = base + cityLights + rimColor * fresnel * 1.15 + float3(0.52, 0.94, 1.0) * rimTight * 1.15;

    _output.color.rgb = clamp(finalCol, 0.0, 1.5);
    """

    private static let atmosphereFragmentShader = """
    #pragma arguments
    float3 uRimColor;
    #pragma body
    float3 N = normalize(_surface.normal);
    float3 V = normalize(_surface.view);
    float rim = 1.0 - clamp(dot(N, V), 0.0, 1.0);
    float glow = pow(rim, 4.4) * 1.25;
    float outerFade = smoothstep(0.99, 0.68, rim);
    float alpha = clamp(glow * outerFade * 0.78, 0.0, 0.88);
    _output.color = float4(uRimColor * alpha * 1.30, alpha);
    """
}

#Preview {
    ZStack {
        JARVISTheme.Colors.backgroundPrimary
        OrbVisualizerView(state: .idle)
    }
    .frame(width: 720, height: 720)
    .preferredColorScheme(.dark)
}
