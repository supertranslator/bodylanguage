import Foundation

/// Small robust-statistics helpers. Medians and MAD are used instead of mean
/// and standard deviation so that the very deviations we are looking for do
/// not inflate the baseline they are measured against.
enum Stats {
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    /// Median absolute deviation, scaled so it is comparable to a standard
    /// deviation for normally distributed data.
    static func scaledMAD(_ values: [Double], around center: Double) -> Double {
        (median(values.map { abs($0 - center) }) ?? 0) * 1.4826
    }

    /// Median-of-three temporal filter. Removes single-frame landmark jitter
    /// while keeping any change that lasts two frames or longer. Missing
    /// values stay missing and are not used to fill their neighbours.
    static func medianOfThree(_ series: [Double?]) -> [Double?] {
        guard series.count >= 3 else { return series }
        var out = series
        for i in 1..<(series.count - 1) {
            guard let a = series[i - 1], let b = series[i], let c = series[i + 1] else { continue }
            out[i] = max(min(a, b), min(max(a, b), c))
        }
        return out
    }
}
