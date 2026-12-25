import Foundation

public struct GasPlanEvaluation: Hashable, Sendable {
    public let plan: GasPlan
    public let maxDepth: Depth
    public let minimumGas: MinimumGasResult
    public let gasRules: GasRulesResult
}

/// Evaluates a Gas plan in its pinned unit system, preserving its Planning SCR
/// (including any Override) and writing the computed results back onto the
/// returned plan value.
public enum GasPlanCalculator {
    public static func apply(to plan: GasPlan, maxDepth: Depth? = nil) -> GasPlanEvaluation {
        let depth: Depth
        if let maxDepth {
            depth = maxDepth
        } else if let deepest = plan.segments.map(\.maxDepth.millimetres).max() {
            depth = Depth(millimetres: deepest)
        } else {
            depth = Depth(millimetres: 0)
        }

        let minimumGas = MinimumGasCalculator.calculate(
            maxDepth: depth,
            cylinderSet: plan.cylinderSet,
            planningSCR: plan.planningSCR,
            unitSystem: plan.unitSystem
        )
        let gasRules = GasRulesCalculator.evaluate(
            cylinderSet: plan.cylinderSet,
            minimumGas: minimumGas,
            selectedRule: plan.gasRule
        )

        var updated = plan
        updated.minimumGas = minimumGas.minimumGas
        updated.usableGas = gasRules.usableGas
        updated.turnPressures = gasRules.turnPressures

        return GasPlanEvaluation(
            plan: updated,
            maxDepth: depth,
            minimumGas: minimumGas,
            gasRules: gasRules
        )
    }
}
