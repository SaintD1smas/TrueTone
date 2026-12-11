import Foundation

/// Turns an ambient reading into per-channel RGB gains for the display, the way
/// True Tone does: a *partial* shift of the display white point from its native
/// D65 toward the colour of the room, stronger in bright light, gentle and
/// time-smoothed so the screen never visibly jumps.
///
/// One place it leaves True Tone behind: in a dark room, where the sensor has no
/// usable colour to offer, it goes to the warmest white it allows rather than
/// back to native. A glance at a 6500 K screen in the dark is what hurts.
struct WhitePointModel {

    // Tunables. Apple's True Tone is subtle: it moves the white point only a
    // fraction of the way toward the ambient colour, and reaches full strength
    // only in bright (outdoor-ish) light. These defaults mirror that; "Strength"
    // scales it further down.
    var nativeCCT: Double = 6500          // display native white (D65)
    var maxAdapt: Double = 0.45          // at most ~45 % of the way toward ambient
    var intensity: Double = 1.0          // 0…1 from the menu slider
    var baseFrac: Double = 0.10          // minimal pull in dim light
    var floorCCT: Double = 4300          // clamp target — never go orange
    var ceilCCT: Double = 6900
    var luxLow: Double = 5                // below this: only baseFrac
    var luxHigh: Double = 800             // full lux term only in bright light
    var darkLux: Double = 4               // at or below: the room is dark
    var dimLux: Double = 40               // dark-room warmth has faded out by here
    var tau: Double = 6.0                 // smoothing time constant, seconds
    var deadbandMired: Double = 1.5       // ignore sub-threshold wobble
    var trimK: Double = 0                 // manual bias on the final target (Kelvin)

    /// Smoothed state, in mired (10^6 / Kelvin). nil until first update.
    private(set) var currentMired: Double?

    /// The CCT the screen is currently being driven to (for the readout).
    var displayCCT: Double { currentMired.map { 1_000_000 / $0 } ?? nativeCCT }

    // MARK: update

    /// Advance the model by `dt` seconds toward the target implied by the reading.
    mutating func update(lux: Double, ambientCCT: Double, dt: Double) {
        let target = targetMired(lux: lux, ambientCCT: ambientCCT)
        let native = 1_000_000 / nativeCCT
        // Deadband is ~63 K at D65. That's fine for ignoring sensor wobble on
        // the way *toward* a room colour, but it parked Strength=0 / "too dark"
        // ~60 K warm of native and left a faint tint on the Mi.
        if abs(target - native) < 1e-9 {
            currentMired = native
            return
        }
        guard let cur = currentMired else { currentMired = target; return }

        if abs(target - cur) < deadbandMired { return }
        let alpha = 1 - exp(-dt / max(tau, 0.1))
        currentMired = cur + alpha * (target - cur)
    }

    /// Jump straight to native (used when the feature is switched off).
    mutating func resetToNative() { currentMired = 1_000_000 / nativeCCT }

    /// The panel we're driving. Its real primaries matter: computing gains with a
    /// hardcoded sRGB matrix on a wide-gamut display overshoots the warm shift.
    var panel: PanelProfile = .sRGB

    /// Per-channel gains (each ≤ 1.0) to apply on top of an identity gamma ramp.
    func rgbGains() -> (r: Double, g: Double, b: Double) {
        Self.gains(fromCCT: displayCCT, nativeCCT: nativeCCT, panel: panel)
    }

    // MARK: adaptation curve

    /// Below a few lux the sensor's colour reading is meaningless — it reports a
    /// few hundred Kelvin. Callers use this to avoid presenting that as fact.
    func isReadingUsable(lux: Double, ambientCCT: Double) -> Bool {
        lux >= 4 && ambientCCT >= 2500
    }

    private func targetMired(lux: Double, ambientCCT: Double) -> Double {
        let strength = min(max(intensity, 0), 1)
        let mNative = 1_000_000 / nativeCCT

        // What the room's own colour asks for, when the sensor can be believed.
        // When it cannot, there is nothing to adapt *to*: stay native here and
        // let the dark term below decide.
        var m = mNative
        if isReadingUsable(lux: lux, ambientCCT: ambientCCT) {
            let ambient = min(max(ambientCCT, 3500), 10_000)
            let luxT = smoothstep(lux, luxLow, luxHigh)
            let frac = strength * (baseFrac + (1 - baseFrac) * luxT) * maxAdapt
            m += frac * (1_000_000 / ambient - mNative)
        }

        // Dark rooms get the other end of the scale. Below `darkLux` the colour
        // reading is noise, but the eye still knows the room is dark, and native
        // white is the harshest thing in it — so aim for the floor instead. The
        // term fades out over `darkLux`…`dimLux` so a lamp switching on moves the
        // white point smoothly rather than flipping between two targets.
        let mDark = mNative + strength * (1_000_000 / floorCCT - mNative)
        m += (1 - smoothstep(lux, darkLux, dimLux)) * (mDark - m)

        // auto clamp, then the manual trim (which may push a bit past it)
        var k = min(max(1_000_000 / m, floorCCT), ceilCCT)
        k = min(max(k + trimK, 3500), 7500)
        return 1_000_000 / k
    }

    private func smoothstep(_ x: Double, _ a: Double, _ b: Double) -> Double {
        guard b > a else { return x >= b ? 1 : 0 }
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: colour math  (CCT → xy → linear sRGB → normalised gains)

    static func gains(fromCCT cct: Double, nativeCCT: Double,
                      panel: PanelProfile = .sRGB) -> (r: Double, g: Double, b: Double) {
        let want = panelWhite(cct: cct, panel: panel)
        let have = panelWhite(cct: nativeCCT, panel: panel)
        // ratio that maps the native white onto the wanted white
        var r = want.0 / have.0
        var g = want.1 / have.1
        var b = want.2 / have.2
        let m = max(r, max(g, b))
        r /= m; g /= m; b /= m
        return (clamp01(r), clamp01(g), clamp01(b))
    }

    /// Linear RGB (in the panel's own primaries) of a black-body white at `cct`, Y = 1.
    private static func panelWhite(cct: Double, panel: PanelProfile) -> (Double, Double, Double) {
        let (x, y) = chromaticity(cct: cct)
        let xyz = [x / y, 1.0, (1 - x - y) / y]
        let m = panel.xyzToRGB
        let rgb = (0..<3).map { i in (0..<3).map { j in m[i][j] * xyz[j] }.reduce(0, +) }
        return (max(rgb[0], 0), max(rgb[1], 0), max(rgb[2], 0))
    }

    /// Kim et al. CCT → CIE 1931 xy (valid ~1667–25000 K).
    private static func chromaticity(cct: Double) -> (Double, Double) {
        let T = min(max(cct, 1667), 25_000)
        let t = 1000.0 / T, t2 = t * t, t3 = t2 * t
        let x: Double
        if T <= 4000 {
            x = -0.2661239 * t3 - 0.2343589 * t2 + 0.8776956 * t + 0.179910
        } else {
            x = -3.0258469 * t3 + 2.1070379 * t2 + 0.2226347 * t + 0.240390
        }
        let x2 = x * x, x3 = x2 * x
        let y: Double
        if T <= 2222 {
            y = -1.1063814 * x3 - 1.34811020 * x2 + 2.18555832 * x - 0.20219683
        } else if T <= 4000 {
            y = -0.9549476 * x3 - 1.37418593 * x2 + 2.09137015 * x - 0.16748867
        } else {
            y =  3.0817580 * x3 - 5.87338670 * x2 + 3.75112997 * x - 0.37001483
        }
        return (x, y)
    }

    private static func clamp01(_ v: Double) -> Double { min(max(v, 0), 1) }
}
