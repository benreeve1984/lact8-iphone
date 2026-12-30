import SwiftUI
import Charts

/// Lactate or heart-rate response against intensity, with thresholds marked.
/// Tap a point to read its values.
struct ResponseChart: View {
    enum Metric {
        case lactate, heartRate

        var title: String {
            switch self {
            case .lactate: return "Lactate curve"
            case .heartRate: return "Heart rate response"
            }
        }

        var color: Color {
            switch self {
            case .lactate: return Theme.lactate
            case .heartRate: return Theme.heart
            }
        }
    }

    let metric: Metric
    let points: [DataPoint]
    let unit: IntensityUnit
    var lt1: ThresholdPoint? = nil
    var lt2: ThresholdPoint? = nil
    var comparison: [DataPoint] = []
    var comparisonLabel: String? = nil
    var height: CGFloat = 230
    var showsHeader = true

    @State private var selectedID: UUID?

    private var selected: DataPoint? {
        points.first { $0.id == selectedID }
    }

    private func yValue(_ point: DataPoint) -> Double {
        metric == .lactate ? point.lactate : Double(point.heartRate)
    }

    private func yValue(_ point: ThresholdPoint) -> Double {
        metric == .lactate ? point.lactate : Double(point.heartRate)
    }

    private var xDomain: ClosedRange<Double> {
        let values = (points + comparison).map(\.intensity)
            + [lt1?.intensity, lt2?.intensity].compactMap { $0 }
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let padding = max((high - low) * 0.05, high == low ? 1 : 0)
        return (low - padding)...(high + padding)
    }

    private var yDomain: ClosedRange<Double> {
        let values = (points + comparison).map(yValue)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        switch metric {
        case .lactate:
            return 0...max(high * 1.12, 4)
        case .heartRate:
            let padding = max((high - low) * 0.1, 5)
            return (low - padding)...(high + padding)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsHeader {
                CardHeader(title: metric.title, subtitle: headerSubtitle)
            }

            chart
                .frame(height: height)

            legend
        }
    }

    private var headerSubtitle: String {
        if let selected {
            let value = metric == .lactate
                ? String(format: "%.1f mmol/L", selected.lactate)
                : "\(selected.heartRate) bpm"
            return "Step \(selected.stepNumber): \(unit.formatWithUnit(selected.intensity)) · \(value)"
        }
        return "Tap a point for its values"
    }

    private var chart: some View {
        Chart {
            ForEach(comparison) { point in
                LineMark(
                    x: .value(unit.columnTitle, point.intensity),
                    y: .value(metric.title, yValue(point)),
                    series: .value("Series", "Previous")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                .foregroundStyle(Color.secondary.opacity(0.7))
            }

            if metric == .lactate {
                ForEach(points) { point in
                    AreaMark(
                        x: .value(unit.columnTitle, point.intensity),
                        y: .value(metric.title, yValue(point)),
                        series: .value("Series", "Current")
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(colors: [metric.color.opacity(0.28), metric.color.opacity(0.02)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                }
            }

            if let lt1 {
                RuleMark(x: .value("LT1", lt1.intensity))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(Theme.lt1.opacity(0.8))
            }

            if let lt2 {
                RuleMark(x: .value("LT2", lt2.intensity))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(Theme.lt2.opacity(0.8))
            }

            ForEach(points) { point in
                LineMark(
                    x: .value(unit.columnTitle, point.intensity),
                    y: .value(metric.title, yValue(point)),
                    series: .value("Series", "Current")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                .foregroundStyle(metric.color)
            }

            ForEach(points) { point in
                PointMark(
                    x: .value(unit.columnTitle, point.intensity),
                    y: .value(metric.title, yValue(point))
                )
                .symbolSize(point.id == selectedID ? 150 : 50)
                .foregroundStyle(metric.color)
            }

            if let lt1 {
                PointMark(x: .value("LT1", lt1.intensity), y: .value(metric.title, yValue(lt1)))
                    .symbolSize(170)
                    .foregroundStyle(Theme.lt1)
                    .annotation(position: .top, spacing: 4) {
                        marker("LT1", color: Theme.lt1)
                    }
            }

            if let lt2 {
                PointMark(x: .value("LT2", lt2.intensity), y: .value(metric.title, yValue(lt2)))
                    .symbolSize(170)
                    .foregroundStyle(Theme.lt2)
                    .annotation(position: .top, spacing: 4) {
                        marker("LT2", color: Theme.lt2)
                    }
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let intensity = value.as(Double.self) {
                        Text(unit.format(intensity))
                    }
                }
            }
        }
        .chartXAxisLabel(unit.symbol.isEmpty ? unit.columnTitle : "\(unit.columnTitle) (\(unit.symbol))")
        .chartYAxisLabel(metric == .lactate ? "mmol/L" : "bpm")
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture().onEnded { tap in
                            select(at: tap.location, proxy: proxy, geometry: geometry)
                        }
                    )
            }
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue(accessibilitySummary)
    }

    private func marker(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color)
            .clipShape(Capsule())
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(metric == .lactate ? "Lactate" : "Heart rate", color: metric.color)
            if lt1 != nil { legendItem("LT1", color: Theme.lt1) }
            if lt2 != nil { legendItem("LT2", color: Theme.lt2) }
            if !comparison.isEmpty {
                HStack(spacing: 5) {
                    Rectangle()
                        .fill(Color.secondary)
                        .frame(width: 14, height: 2)
                    Text(comparisonLabel ?? "Previous")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func legendItem(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }

    private func select(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        let origin = geometry[proxy.plotAreaFrame].origin
        guard let intensity: Double = proxy.value(atX: location.x - origin.x) else { return }
        let nearest = points.min { abs($0.intensity - intensity) < abs($1.intensity - intensity) }
        withAnimation(.easeOut(duration: 0.15)) {
            selectedID = nearest?.id == selectedID ? nil : nearest?.id
        }
        HapticManager.selection()
    }

    private var accessibilitySummary: String {
        points.map { point in
            let value = metric == .lactate ? String(format: "%.1f millimoles per litre", point.lactate) : "\(point.heartRate) beats per minute"
            return "\(unit.formatWithUnit(point.intensity)), \(value)"
        }
        .joined(separator: "; ")
    }
}

/// Tiny lactate curve for list rows.
struct Sparkline: View {
    let points: [DataPoint]
    var color: Color = Theme.lactate

    var body: some View {
        GeometryReader { geometry in
            let xs = points.map(\.intensity)
            let ys = points.map(\.lactate)
            if points.count >= 2, let minX = xs.min(), let maxX = xs.max(), let maxY = ys.max(), maxX > minX, maxY > 0 {
                Path { path in
                    for (index, point) in points.enumerated() {
                        let x = (point.intensity - minX) / (maxX - minX) * geometry.size.width
                        let y = geometry.size.height - (point.lactate / maxY) * geometry.size.height
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
