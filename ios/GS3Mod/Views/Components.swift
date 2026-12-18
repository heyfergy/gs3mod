import SwiftUI
import Charts
import GS3Core

extension Double {
    var celsius: String { String(format: "%.1f °C", self) }
    var grams: String { String(format: "%.1f g", self) }
    var seconds: String { String(format: "%.1f s", self) }
    var bar: String { String(format: "%.1f bar", self) }
}

/// A big number with a caption under it.
struct Readout: View {
    let value: String
    let caption: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Weight and pressure over the course of a shot.
struct ShotChart: View {
    let samples: [ShotSample]
    var targetWeight: Double?
    var predictedStop: Double?

    var body: some View {
        Chart {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
                LineMark(x: .value("Time", s.time), y: .value("Value", s.weight),
                         series: .value("Series", "Weight (g)"))
                    .foregroundStyle(by: .value("Series", "Weight (g)"))
                LineMark(x: .value("Time", s.time), y: .value("Value", s.pressure * 4),
                         series: .value("Series", "Pressure (bar)"))
                    .foregroundStyle(by: .value("Series", "Pressure (bar)"))
                LineMark(x: .value("Time", s.time), y: .value("Value", s.flow * 10),
                         series: .value("Series", "Flow (g/s)"))
                    .foregroundStyle(by: .value("Series", "Flow (g/s)"))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let targetWeight {
                RuleMark(y: .value("Target", targetWeight))
                    .foregroundStyle(.brown.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target \(targetWeight.grams)").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            if let predictedStop {
                RuleMark(x: .value("Predicted stop", predictedStop))
                    .foregroundStyle(.orange.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
        }
        .chartForegroundStyleScale([
            "Weight (g)": Color.brown,
            "Pressure (bar)": Color.blue,
            "Flow (g/s)": Color.green,
        ])
        .chartXScale(domain: 0...max(30, (samples.last?.time ?? 0) + 2))
        .chartYScale(domain: 0...max(50, (targetWeight ?? 0) + 10))
        .chartXAxisLabel("seconds")
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v)) g") } }
            }
            AxisMarks(position: .trailing, values: [0, 12, 24, 36, 48]) { value in
                AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v / 4)) bar") } }
            }
        }
    }
}
