import Foundation

extension Muscle {
    public var name: String {
        switch self {
        case .chest: "Chest"
        case .shoulders: "Shoulders"
        case .triceps: "Triceps"
        case .biceps: "Biceps"
        case .forearms: "Forearms"
        case .upperBack: "Upper back"
        case .lats: "Lats"
        case .lowerBack: "Lower back"
        case .abs: "Abs"
        case .glutes: "Glutes"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .calves: "Calves"
        case .hips: "Hips"
        }
    }
}

extension Exercise {
    private static func a(_ id: String, _ name: String, _ kind: Kind, _ gear: Gear, _ move: Move, _ main: [Muscle], _ helpers: [Muscle] = []) -> (Exercise, Move) { (Exercise(id: id, name: name, kind: kind, gear: gear, main: main, helpers: helpers), move) }

    /// What the app knows about from the start. You can add your own.
    public static let known: [Exercise] = table.map(\.0)
    static let moves: [ID: Move] = Dictionary(uniqueKeysWithValues: table.map { ($0.0.id, $0.1) })
    static let byID: [ID: Exercise] = Dictionary(uniqueKeysWithValues: known.map { ($0.id, $0) })

    private static let table: [(Exercise, Move)] = [
        // Legs: knees
        a("squat", "Back Squat", .weight, .barbell, .squat, [.quads, .glutes], [.hamstrings, .lowerBack, .abs]),
        a("front-squat", "Front Squat", .weight, .barbell, .frontSquat, [.quads], [.glutes, .upperBack, .abs]),
        a("goblet-squat", "Goblet Squat", .weight, .dumbbell, .gobletSquat, [.quads, .glutes], [.abs]),
        a("smith-squat", "Smith Machine Squat", .weight, .smith, .squat, [.quads, .glutes], [.hamstrings]),
        a("box-squat", "Box Squat", .weight, .barbell, .squat, [.glutes, .quads], [.hamstrings, .lowerBack]),
        a("pause-squat", "Pause Squat", .weight, .barbell, .squat, [.quads, .glutes], [.lowerBack, .abs]),
        a("safety-bar-squat", "Safety Bar Squat", .weight, .barbell, .squat, [.quads, .glutes], [.upperBack, .abs]),
        a("zercher-squat", "Zercher Squat", .weight, .barbell, .gobletSquat, [.quads, .glutes], [.abs, .upperBack, .biceps]),
        a("bodyweight-squat", "Bodyweight Squat", .bodyweight, .none, .gobletSquat, [.quads, .glutes], [.hamstrings]),
        a("sissy-squat", "Sissy Squat", .bodyweight, .none, .sissySquat, [.quads], [.abs]),
        a("leg-press", "Leg Press", .weight, .machine, .legPress, [.quads], [.glutes, .hamstrings]),
        a("single-leg-press", "Single-Leg Press", .weight, .machine, .legPress, [.quads, .glutes], [.hamstrings]),
        a("hack-squat", "Hack Squat", .weight, .machine, .hackSquat, [.quads], [.glutes]),
        a("pendulum-squat", "Pendulum Squat", .weight, .machine, .hackSquat, [.quads], [.glutes]),
        a("belt-squat", "Belt Squat", .weight, .machine, .gobletSquat, [.quads, .glutes], [.hips]),
        a("split-squat", "Bulgarian Split Squat", .eachHand, .dumbbell, .splitSquat, [.quads, .glutes], [.hamstrings, .hips]),
        a("barbell-split-squat", "Barbell Split Squat", .weight, .barbell, .barLunge, [.quads, .glutes], [.hamstrings, .hips]),
        a("lunge", "Walking Lunge", .eachHand, .dumbbell, .lunge, [.quads, .glutes], [.hamstrings, .hips]),
        a("reverse-lunge", "Reverse Lunge", .eachHand, .dumbbell, .lunge, [.glutes, .quads], [.hamstrings, .hips]),
        a("barbell-lunge", "Barbell Lunge", .weight, .barbell, .barLunge, [.quads, .glutes], [.hamstrings, .hips]),
        a("bodyweight-lunge", "Bodyweight Lunge", .bodyweight, .none, .lunge, [.quads, .glutes], [.hamstrings, .hips]),
        a("lateral-lunge", "Side Lunge", .eachHand, .dumbbell, .sideLunge, [.quads, .glutes], [.hips]),
        a("step-up", "Step-Up", .eachHand, .dumbbell, .stepUp, [.quads, .glutes], [.hips]),
        a("pistol-squat", "Pistol Squat", .bodyweight, .none, .pistol, [.quads, .glutes], [.hips, .abs]),
        a("leg-extension", "Leg Extension", .weight, .machine, .legExtension, [.quads]),
        a("wall-sit", "Wall Sit", .time, .none, .wallSit, [.quads], [.glutes]),
        a("box-jump", "Box Jump", .bodyweight, .none, .jump, [.quads, .glutes], [.calves, .hamstrings]),
        a("jump-squat", "Jump Squat", .bodyweight, .none, .jump, [.quads, .glutes], [.calves]),
        a("sled-push", "Sled Push", .distance, .sled, .sled, [.quads, .glutes], [.calves, .abs]),
        // Legs: hips
        a("deadlift", "Deadlift", .weight, .barbell, .deadlift, [.glutes, .hamstrings, .lowerBack], [.upperBack, .lats, .quads, .forearms]),
        a("sumo-deadlift", "Sumo Deadlift", .weight, .barbell, .deadlift, [.glutes, .quads, .hips], [.hamstrings, .lowerBack, .upperBack, .forearms]),
        a("trap-bar-deadlift", "Trap Bar Deadlift", .weight, .trapBar, .trapDeadlift, [.glutes, .quads, .hamstrings], [.lowerBack, .upperBack, .forearms]),
        a("romanian-deadlift", "Romanian Deadlift", .weight, .barbell, .hinge, [.hamstrings, .glutes], [.lowerBack, .forearms]),
        a("dumbbell-rdl", "Dumbbell Romanian Deadlift", .eachHand, .dumbbell, .dumbbellHinge, [.hamstrings, .glutes], [.lowerBack, .forearms]),
        a("stiff-leg-deadlift", "Stiff-Leg Deadlift", .weight, .barbell, .hinge, [.hamstrings], [.glutes, .lowerBack]),
        a("single-leg-rdl", "Single-Leg Deadlift", .eachHand, .dumbbell, .singleHinge, [.hamstrings, .glutes], [.hips, .lowerBack]),
        a("deficit-deadlift", "Deficit Deadlift", .weight, .barbell, .deadlift, [.glutes, .hamstrings, .quads], [.lowerBack, .upperBack, .forearms]),
        a("rack-pull", "Rack Pull", .weight, .barbell, .deadlift, [.lowerBack, .glutes], [.upperBack, .forearms, .hamstrings]),
        a("good-morning", "Good Morning", .weight, .barbell, .goodMorning, [.hamstrings, .lowerBack], [.glutes]),
        a("hip-thrust", "Hip Thrust", .weight, .barbell, .hipThrust, [.glutes], [.hamstrings]),
        a("machine-hip-thrust", "Machine Hip Thrust", .weight, .machine, .hipThrust, [.glutes], [.hamstrings]),
        a("glute-bridge", "Glute Bridge", .bodyweight, .none, .gluteBridge, [.glutes], [.hamstrings, .abs]),
        a("single-leg-bridge", "Single-Leg Glute Bridge", .bodyweight, .none, .gluteBridge, [.glutes], [.hamstrings, .abs]),
        a("cable-kickback", "Cable Glute Kickback", .weight, .cable, .kickback, [.glutes], [.hamstrings]),
        a("pull-through", "Cable Pull-Through", .weight, .cable, .pullThrough, [.glutes, .hamstrings], [.lowerBack]),
        a("kettlebell-swing", "Kettlebell Swing", .weight, .kettlebell, .swing, [.glutes, .hamstrings], [.lowerBack, .shoulders]),
        a("leg-curl", "Lying Leg Curl", .weight, .machine, .lyingCurl, [.hamstrings], [.calves]),
        a("seated-leg-curl", "Seated Leg Curl", .weight, .machine, .seatedCurl, [.hamstrings], [.calves]),
        a("nordic-curl", "Nordic Curl", .bodyweight, .none, .nordic, [.hamstrings], [.glutes]),
        a("ball-leg-curl", "Swiss Ball Leg Curl", .bodyweight, .none, .gluteBridge, [.hamstrings], [.glutes, .abs]),
        a("glute-ham-raise", "Glute-Ham Raise", .bodyweight, .bench, .nordic, [.hamstrings, .glutes], [.lowerBack]),
        a("back-extension", "Back Extension", .bodyweight, .bench, .backExtension, [.lowerBack], [.glutes, .hamstrings]),
        a("reverse-hyper", "Reverse Hyperextension", .weight, .machine, .kickback, [.glutes, .lowerBack], [.hamstrings]),
        a("hip-abduction", "Hip Abduction", .weight, .machine, .abduction, [.hips], [.glutes]),
        a("hip-adduction", "Hip Adduction", .weight, .machine, .adduction, [.hips]),
        a("band-walk", "Banded Side Walk", .bodyweight, .band, .abduction, [.hips], [.glutes]),
        a("copenhagen-plank", "Copenhagen Plank", .time, .bench, .sidePlank, [.hips], [.abs]),
        // Calves
        a("calf-raise", "Standing Calf Raise", .weight, .machine, .calfRaise, [.calves]),
        a("single-leg-calf-raise", "Single-Leg Calf Raise", .bodyweight, .none, .calfRaise, [.calves]),
        a("dumbbell-calf-raise", "Dumbbell Calf Raise", .eachHand, .dumbbell, .calfRaise, [.calves]),
        a("seated-calf-raise", "Seated Calf Raise", .weight, .machine, .seatedCalf, [.calves]),
        a("leg-press-calf", "Leg Press Calf Raise", .weight, .machine, .legPress, [.calves]),
        a("tibialis-raise", "Tibialis Raise", .bodyweight, .none, .calfRaise, [.calves]),
        // Chest
        a("bench-press", "Bench Press", .weight, .barbell, .benchPress, [.chest], [.triceps, .shoulders]),
        a("incline-bench", "Incline Bench Press", .weight, .barbell, .inclinePress, [.chest, .shoulders], [.triceps]),
        a("decline-bench", "Decline Bench Press", .weight, .barbell, .benchPress, [.chest], [.triceps, .shoulders]),
        a("paused-bench", "Paused Bench Press", .weight, .barbell, .benchPress, [.chest], [.triceps, .shoulders]),
        a("smith-bench", "Smith Machine Bench Press", .weight, .smith, .benchPress, [.chest], [.triceps, .shoulders]),
        a("smith-incline", "Smith Machine Incline Press", .weight, .smith, .inclinePress, [.chest, .shoulders], [.triceps]),
        a("dumbbell-bench", "Dumbbell Bench Press", .eachHand, .dumbbell, .dumbbellPress, [.chest], [.triceps, .shoulders]),
        a("incline-dumbbell", "Incline Dumbbell Press", .eachHand, .dumbbell, .inclineDumbbell, [.chest, .shoulders], [.triceps]),
        a("floor-press", "Floor Press", .weight, .barbell, .floorPress, [.chest, .triceps], [.shoulders]),
        a("chest-press", "Chest Press Machine", .weight, .machine, .machinePress, [.chest], [.triceps, .shoulders]),
        a("incline-machine-press", "Incline Press Machine", .weight, .machine, .machinePress, [.chest, .shoulders], [.triceps]),
        a("pec-deck", "Pec Deck", .weight, .machine, .pecDeck, [.chest], [.shoulders]),
        a("cable-fly", "Cable Fly", .eachHand, .cable, .cableFly, [.chest], [.shoulders]),
        a("low-cable-fly", "Low-to-High Cable Fly", .eachHand, .cable, .cableFly, [.chest, .shoulders]),
        a("dumbbell-fly", "Dumbbell Fly", .eachHand, .dumbbell, .fly, [.chest], [.shoulders]),
        a("incline-fly", "Incline Dumbbell Fly", .eachHand, .dumbbell, .fly, [.chest, .shoulders]),
        a("push-up", "Push-Up", .bodyweight, .none, .pushUp, [.chest], [.triceps, .shoulders, .abs]),
        a("incline-push-up", "Incline Push-Up", .bodyweight, .bench, .pushUp, [.chest], [.triceps, .shoulders]),
        a("decline-push-up", "Decline Push-Up", .bodyweight, .bench, .pushUp, [.chest, .shoulders], [.triceps, .abs]),
        a("diamond-push-up", "Diamond Push-Up", .bodyweight, .none, .pushUp, [.triceps, .chest], [.shoulders]),
        a("dip", "Dip", .bodyweight, .bars, .dip, [.chest, .triceps], [.shoulders]),
        a("assisted-dip", "Assisted Dip", .assisted, .machine, .dip, [.chest, .triceps], [.shoulders]),
        a("svend-press", "Plate Press-Out", .weight, .plate, .frontRaise, [.chest], [.shoulders]),
        // Shoulders
        a("overhead-press", "Overhead Press", .weight, .barbell, .overheadPress, [.shoulders], [.triceps, .abs]),
        a("seated-barbell-press", "Seated Barbell Press", .weight, .barbell, .seatedPress, [.shoulders], [.triceps]),
        a("push-press", "Push Press", .weight, .barbell, .overheadPress, [.shoulders, .triceps], [.quads, .glutes]),
        a("dumbbell-shoulder", "Dumbbell Shoulder Press", .eachHand, .dumbbell, .seatedDumbbell, [.shoulders], [.triceps]),
        a("arnold-press", "Arnold Press", .eachHand, .dumbbell, .seatedDumbbell, [.shoulders], [.triceps]),
        a("shoulder-press-machine", "Shoulder Press Machine", .weight, .machine, .seatedPress, [.shoulders], [.triceps]),
        a("smith-shoulder-press", "Smith Machine Shoulder Press", .weight, .smith, .seatedPress, [.shoulders], [.triceps]),
        a("landmine-press", "Landmine Press", .weight, .barbell, .landmine, [.shoulders, .chest], [.triceps, .abs]),
        a("kettlebell-press", "Kettlebell Press", .weight, .kettlebell, .overheadPress, [.shoulders], [.triceps, .abs]),
        a("pike-push-up", "Pike Push-Up", .bodyweight, .none, .pushUp, [.shoulders], [.triceps]),
        a("handstand-push-up", "Handstand Push-Up", .bodyweight, .none, .handstand, [.shoulders, .triceps], [.abs]),
        a("lateral-raise", "Lateral Raise", .eachHand, .dumbbell, .lateralRaise, [.shoulders]),
        a("cable-lateral-raise", "Cable Lateral Raise", .weight, .cable, .lateralRaise, [.shoulders]),
        a("machine-lateral-raise", "Lateral Raise Machine", .weight, .machine, .lateralRaise, [.shoulders]),
        a("front-raise", "Front Raise", .eachHand, .dumbbell, .frontRaise, [.shoulders], [.chest]),
        a("rear-delt-fly", "Rear Delt Fly", .eachHand, .dumbbell, .rearFly, [.shoulders], [.upperBack]),
        a("reverse-pec-deck", "Reverse Pec Deck", .weight, .machine, .reversePecDeck, [.shoulders, .upperBack]),
        a("cable-rear-delt", "Cable Rear Delt Fly", .weight, .cable, .facePull, [.shoulders], [.upperBack]),
        a("face-pull", "Face Pull", .weight, .cable, .facePull, [.upperBack, .shoulders], [.biceps]),
        a("band-pull-apart", "Band Pull-Apart", .bodyweight, .band, .reversePecDeck, [.upperBack, .shoulders]),
        a("upright-row", "Upright Row", .weight, .barbell, .uprightRow, [.shoulders, .upperBack], [.biceps]),
        a("external-rotation", "External Rotation", .weight, .cable, .externalRotation, [.shoulders]),
        // Back
        a("pull-up", "Pull-Up", .bodyweight, .pullUpBar, .pullUp, [.lats], [.biceps, .upperBack, .forearms]),
        a("chin-up", "Chin-Up", .bodyweight, .pullUpBar, .pullUp, [.lats, .biceps], [.upperBack, .forearms]),
        a("neutral-pull-up", "Neutral-Grip Pull-Up", .bodyweight, .pullUpBar, .pullUp, [.lats], [.biceps, .upperBack, .forearms]),
        a("assisted-pull-up", "Assisted Pull-Up", .assisted, .machine, .pullUp, [.lats], [.biceps, .upperBack]),
        a("muscle-up", "Muscle-Up", .bodyweight, .pullUpBar, .pullUp, [.lats, .chest], [.triceps, .biceps, .abs]),
        a("lat-pulldown", "Lat Pulldown", .weight, .cable, .pulldown, [.lats], [.biceps, .upperBack]),
        a("close-pulldown", "Close-Grip Pulldown", .weight, .cable, .pulldown, [.lats], [.biceps, .upperBack]),
        a("single-arm-pulldown", "Single-Arm Pulldown", .weight, .cable, .pulldown, [.lats], [.biceps]),
        a("straight-arm-pulldown", "Straight-Arm Pulldown", .weight, .cable, .straightArm, [.lats], [.triceps, .abs]),
        a("pullover", "Dumbbell Pullover", .weight, .dumbbell, .pullover, [.lats, .chest], [.triceps]),
        a("barbell-row", "Barbell Row", .weight, .barbell, .bentRow, [.upperBack, .lats], [.biceps, .lowerBack, .forearms]),
        a("pendlay-row", "Pendlay Row", .weight, .barbell, .bentRow, [.upperBack, .lats], [.biceps, .lowerBack]),
        a("dumbbell-row", "Dumbbell Row", .weight, .dumbbell, .oneArmRow, [.lats, .upperBack], [.biceps, .forearms]),
        a("chest-supported-row", "Chest-Supported Row", .eachHand, .dumbbell, .chestRow, [.upperBack, .lats], [.biceps]),
        a("t-bar-row", "T-Bar Row", .weight, .barbell, .bentRow, [.upperBack, .lats], [.biceps, .lowerBack]),
        a("machine-row", "Row Machine", .weight, .machine, .seatedRow, [.upperBack, .lats], [.biceps]),
        a("cable-row", "Seated Cable Row", .weight, .cable, .seatedRow, [.upperBack, .lats], [.biceps]),
        a("single-arm-cable-row", "Single-Arm Cable Row", .weight, .cable, .seatedRow, [.lats, .upperBack], [.biceps]),
        a("inverted-row", "Inverted Row", .bodyweight, .barbell, .invertedRow, [.upperBack, .lats], [.biceps, .abs]),
        a("meadows-row", "Meadows Row", .weight, .barbell, .oneArmRow, [.lats, .upperBack], [.biceps]),
        a("shrug", "Barbell Shrug", .weight, .barbell, .shrug, [.upperBack], [.forearms]),
        a("dumbbell-shrug", "Dumbbell Shrug", .eachHand, .dumbbell, .dumbbellShrug, [.upperBack], [.forearms]),
        // Arms
        a("barbell-curl", "Barbell Curl", .weight, .barbell, .curl, [.biceps], [.forearms]),
        a("ez-curl", "EZ-Bar Curl", .weight, .ezBar, .curl, [.biceps], [.forearms]),
        a("dumbbell-curl", "Dumbbell Curl", .eachHand, .dumbbell, .dumbbellCurl, [.biceps], [.forearms]),
        a("hammer-curl", "Hammer Curl", .eachHand, .dumbbell, .dumbbellCurl, [.biceps, .forearms]),
        a("incline-curl", "Incline Dumbbell Curl", .eachHand, .dumbbell, .inclineCurl, [.biceps], [.forearms]),
        a("preacher-curl", "Preacher Curl", .weight, .ezBar, .preacher, [.biceps], [.forearms]),
        a("machine-curl", "Curl Machine", .weight, .machine, .preacher, [.biceps], [.forearms]),
        a("concentration-curl", "Concentration Curl", .weight, .dumbbell, .preacher, [.biceps]),
        a("cable-curl", "Cable Curl", .weight, .cable, .cableCurl, [.biceps], [.forearms]),
        a("bayesian-curl", "Behind-the-Back Cable Curl", .weight, .cable, .cableCurl, [.biceps]),
        a("rope-hammer-curl", "Rope Hammer Curl", .weight, .cable, .cableCurl, [.biceps, .forearms]),
        a("reverse-curl", "Reverse Curl", .weight, .ezBar, .curl, [.forearms, .biceps]),
        a("wrist-curl", "Wrist Curl", .weight, .barbell, .wristCurl, [.forearms]),
        a("reverse-wrist-curl", "Reverse Wrist Curl", .weight, .barbell, .wristCurl, [.forearms]),
        a("triceps-pushdown", "Triceps Pushdown", .weight, .cable, .pushdown, [.triceps]),
        a("rope-pushdown", "Rope Pushdown", .weight, .cable, .pushdown, [.triceps]),
        a("skull-crusher", "Skull Crusher", .weight, .ezBar, .skullCrusher, [.triceps]),
        a("overhead-extension", "Overhead Triceps Extension", .weight, .dumbbell, .overheadExtension, [.triceps]),
        a("cable-overhead-extension", "Cable Overhead Extension", .weight, .cable, .overheadExtension, [.triceps]),
        a("triceps-kickback", "Triceps Kickback", .eachHand, .dumbbell, .armKickback, [.triceps]),
        a("close-grip-bench", "Close-Grip Bench Press", .weight, .barbell, .benchPress, [.triceps, .chest], [.shoulders]),
        a("bench-dip", "Bench Dip", .bodyweight, .bench, .benchDip, [.triceps], [.chest, .shoulders]),
        a("triceps-machine", "Triceps Press Machine", .weight, .machine, .dip, [.triceps], [.chest]),
        // Core
        a("plank", "Plank", .time, .none, .plank, [.abs], [.lowerBack]),
        a("side-plank", "Side Plank", .time, .none, .sidePlank, [.abs], [.hips]),
        a("hollow-hold", "Hollow Hold", .time, .none, .hollow, [.abs], [.hips]),
        a("dead-hang", "Dead Hang", .time, .pullUpBar, .hang, [.forearms], [.lats]),
        a("l-sit", "L-Sit", .time, .bars, .hangingRaise, [.abs], [.hips, .quads]),
        a("hanging-leg-raise", "Hanging Leg Raise", .bodyweight, .pullUpBar, .hangingRaise, [.abs], [.hips, .forearms]),
        a("hanging-knee-raise", "Hanging Knee Raise", .bodyweight, .pullUpBar, .hangingRaise, [.abs], [.hips]),
        a("captains-chair", "Captain’s Chair Knee Raise", .bodyweight, .bars, .hangingRaise, [.abs], [.hips]),
        a("lying-leg-raise", "Lying Leg Raise", .bodyweight, .none, .legRaise, [.abs], [.hips]),
        a("crunch", "Crunch", .bodyweight, .none, .crunch, [.abs]),
        a("sit-up", "Sit-Up", .bodyweight, .none, .crunch, [.abs], [.hips]),
        a("decline-crunch", "Decline Crunch", .bodyweight, .bench, .crunch, [.abs], [.hips]),
        a("bicycle-crunch", "Bicycle Crunch", .bodyweight, .none, .deadBug, [.abs], [.hips]),
        a("crunch-machine", "Crunch Machine", .weight, .machine, .crunch, [.abs]),
        a("cable-crunch", "Cable Crunch", .weight, .cable, .cableCrunch, [.abs]),
        a("ab-wheel", "Ab Wheel", .bodyweight, .other, .abWheel, [.abs], [.lats, .lowerBack]),
        a("dead-bug", "Dead Bug", .bodyweight, .none, .deadBug, [.abs], [.hips]),
        a("bird-dog", "Bird Dog", .bodyweight, .none, .birdDog, [.lowerBack, .abs], [.glutes]),
        a("russian-twist", "Russian Twist", .weight, .plate, .twist, [.abs]),
        a("wood-chop", "Cable Wood Chop", .weight, .cable, .twist, [.abs], [.shoulders]),
        a("pallof-press", "Pallof Press", .weight, .cable, .pallof, [.abs]),
        a("mountain-climber", "Mountain Climber", .bodyweight, .none, .mountainClimber, [.abs], [.hips, .shoulders]),
        a("v-up", "V-Up", .bodyweight, .none, .legRaise, [.abs], [.hips]),
        // Whole body
        a("farmer-carry", "Farmer’s Carry", .time, .dumbbell, .carry, [.forearms], [.upperBack, .abs, .glutes]),
        a("suitcase-carry", "Suitcase Carry", .distance, .kettlebell, .carry, [.abs, .forearms], [.hips]),
        a("power-clean", "Power Clean", .weight, .barbell, .clean, [.glutes, .quads, .upperBack], [.hamstrings, .shoulders, .calves]),
        a("hang-clean", "Hang Clean", .weight, .barbell, .clean, [.glutes, .upperBack], [.hamstrings, .shoulders]),
        a("clean-and-jerk", "Clean and Jerk", .weight, .barbell, .clean, [.glutes, .quads, .shoulders], [.upperBack, .triceps, .hamstrings]),
        a("snatch", "Snatch", .weight, .barbell, .clean, [.glutes, .upperBack, .shoulders], [.quads, .hamstrings]),
        a("thruster", "Thruster", .weight, .barbell, .thruster, [.quads, .shoulders], [.glutes, .triceps]),
        a("turkish-get-up", "Turkish Get-Up", .weight, .kettlebell, .overheadPress, [.shoulders, .abs], [.glutes, .hips]),
        a("burpee", "Burpee", .bodyweight, .none, .pushUp, [.chest, .quads], [.shoulders, .abs]),
        a("medicine-ball-slam", "Ball Slam", .bodyweight, .other, .swing, [.abs, .lats], [.shoulders]),
        a("battle-ropes", "Battle Ropes", .time, .other, .swing, [.shoulders, .abs], [.forearms]),
        a("sled-pull", "Sled Pull", .distance, .sled, .sled, [.hamstrings, .upperBack], [.glutes, .biceps]),
    ]
}

extension Routine {
    /// Three to start from, made for people who also run.
    public static let starters: [Routine] = [
        Routine(name: "Legs", items: [.init("squat", sets: 4, reps: 5...8, rest: 180), .init("romanian-deadlift", reps: 6...10, rest: 150), .init("split-squat", reps: 8...12), .init("calf-raise", reps: 10...15, rest: 75), .init("plank", reps: 1...1, rest: 60)]),
        Routine(name: "Upper Body", items: [.init("bench-press", sets: 4, reps: 5...8, rest: 180), .init("barbell-row", sets: 4, reps: 6...10, rest: 150), .init("overhead-press", reps: 6...10, rest: 150), .init("lat-pulldown", reps: 8...12), .init("lateral-raise", reps: 12...15, rest: 60), .init("dumbbell-curl", reps: 10...12, rest: 75)]),
        Routine(name: "Full Body", items: [.init("trap-bar-deadlift", reps: 5...8, rest: 180), .init("dumbbell-bench", reps: 8...12), .init("lunge", reps: 8...12), .init("cable-row", reps: 8...12), .init("side-plank", reps: 1...1, rest: 45)]),
    ]
}
