/// The names Ani's bones and face shapes go by in the app: the PMX's own
/// English names with the spaces dropped, letters, digits and '_' only
/// (tools/pmx.py ident: 上半身2 is UpperBody2, 左腕捩1 is ArmTwist1_L,
/// P1-Skirt_0_0 is P1_Skirt_0_0). The model, the clips and rig.json are
/// written with them. Every name the code asks for is in `required`, checked
/// against the skeleton at start.

/// Her left or right.
enum Side: CaseIterable {
    case left, right

    /// The suffix of the side's bone names.
    var suffix: String { self == .left ? "_L" : "_R" }
    /// +1 for her left (the model's +x), -1 for her right.
    var sign: Float { self == .left ? 1 : -1 }
}

enum Bone {
    static let center = "Center"
    static let waist = "Waist"
    static let lowerBody = "LowerBody"
    static let upperBody = "UpperBody"
    static let upperBody2 = "UpperBody2"
    static let neck = "Neck"
    static let head = "Head"

    static func shoulder(_ s: Side) -> String { "Shoulder" + s.suffix }
    static func arm(_ s: Side) -> String { "Arm" + s.suffix }
    static func elbow(_ s: Side) -> String { "Elbow" + s.suffix }
    static func wrist(_ s: Side) -> String { "Wrist" + s.suffix }
    /// The arm's and the wrist's twist bones; 1-3 take a share of the plain one.
    static func armTwist(_ s: Side, _ n: Int? = nil) -> String { "ArmTwist\(n.map(String.init) ?? "")" + s.suffix }
    static func wristTwist(_ s: Side, _ n: Int? = nil) -> String { "WristTwist\(n.map(String.init) ?? "")" + s.suffix }
    static func middle1(_ s: Side) -> String { "Middle1" + s.suffix }
    static func middle3Tip(_ s: Side) -> String { "Middle3Tip" + s.suffix }

    /// The waist's cancel for a leg: the legs hang on it, and it undoes the waist's turn.
    static func waistCancel(_ s: Side) -> String { "WaistCancel" + s.suffix }
    static func leg(_ s: Side) -> String { "Leg" + s.suffix }
    static func knee(_ s: Side) -> String { "Knee" + s.suffix }
    static func ankle(_ s: Side) -> String { "Ankle" + s.suffix }
    static func legIK(_ s: Side) -> String { "LegIK" + s.suffix }
    static func toe(_ s: Side) -> String { "ToeEX" + s.suffix }
    static func buttock(_ s: Side) -> String { "Buttock" + s.suffix }
    /// The skin hangs on the D copies of the leg chain: Leg_L is copied to LegD_L.
    static func skinned(_ plain: String) -> String {
        guard let cut = plain.lastIndex(of: "_") else { return plain + "D" }
        return plain[..<cut] + "D" + plain[cut...]
    }
    static func legD(_ s: Side) -> String { skinned(leg(s)) }
    static func kneeD(_ s: Side) -> String { skinned(knee(s)) }
    static func ankleD(_ s: Side) -> String { skinned(ankle(s)) }

    /// The leg chain of both sides, plain bone first, its skinned copy second.
    static let legChain: [(plain: String, skinned: String)] = Side.allCases.flatMap { s in
        [leg(s), knee(s), ankle(s)].map { ($0, skinned($0)) }
    }

    /// Every bone the code asks for.
    static let required: [String] = [center, waist, lowerBody, upperBody, upperBody2, neck, head]
        + Side.allCases.flatMap { s in
            [shoulder(s), arm(s), elbow(s), wrist(s), armTwist(s), wristTwist(s), middle1(s), middle3Tip(s),
             waistCancel(s), leg(s), knee(s), ankle(s), legD(s), kneeD(s), ankleD(s), legIK(s), toe(s), buttock(s)]
                + (1...3).flatMap { [armTwist(s, $0), wristTwist(s, $0)] }
        }
}

/// Face shapes: the PMX's own and the ARKit ones it carries.
enum Shape {
    static let blink = "Blink"
    static let smileLeft = "mouthSmileLeft"
    static let smileRight = "mouthSmileRight"
    /// The vowels the lips take while she speaks.
    static let vowels = ["A", "I", "U", "E", "O"]
    static let required = [blink, smileLeft, smileRight] + vowels
}
