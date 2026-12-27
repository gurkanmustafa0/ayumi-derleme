import Foundation




public struct FatChartScale: Equatable, Sendable {

    public let weight: ClosedRange<Double>

    public let fat: ClosedRange<Double>



    public init?(weights: [Double], fatPercents: [Double]) {
        let w = weights.filter(\.isFinite), f = fatPercents.filter(\.isFinite)
        guard let fLow = f.min(), let fHigh = f.max() else { return nil }
        let wLow = w.min() ?? 0, wHigh = w.max() ?? 0
        weight = Self.padded(w.isEmpty ? 0...2 : wLow...wHigh)
        fat = Self.padded(fLow...fHigh)
    }

    static func padded(_ r: ClosedRange<Double>) -> ClosedRange<Double> {
        let low = r.lowerBound - 1, high = r.upperBound + 1
        return high - low >= 2 ? low...high : low...(low + 2)
    }


    public func plotted(_ percent: Double) -> Double {
        weight.lowerBound + (percent - fat.lowerBound) / (fat.upperBound - fat.lowerBound)
            * (weight.upperBound - weight.lowerBound)
    }


    public func percent(at plotted: Double) -> Double {
        fat.lowerBound + (plotted - weight.lowerBound) / (weight.upperBound - weight.lowerBound)
            * (fat.upperBound - fat.lowerBound)
    }




    public func percentTicks(maxCount: Int = 5) -> [Double] {
        let span = fat.upperBound - fat.lowerBound
        let step = [1.0, 2, 5, 10, 20].first { span / $0 < Double(max(maxCount, 2)) } ?? 20
        var v = (fat.lowerBound / step).rounded(.up) * step
        var out: [Double] = []
        while v <= fat.upperBound + 1e-9 {
            out.append(v)
            v += step
        }
        return out
    }


    public func ticks(maxCount: Int = 5) -> [Double] {
        percentTicks(maxCount: maxCount).map(plotted)
    }
}
