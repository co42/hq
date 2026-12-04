/// What a task's hold picker sets: Block…'s reason, Blocked By… or After….
enum HoldKind: Identifiable {
    case block, blockedBy, after
    var id: Self { self }
}
