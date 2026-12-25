// Asks Apple Maps for walking paths between public places in Vancouver, for the made-up runs people can look around in.
// Usage: swift tools/sample-routes.swift App/SampleRoutes.json
import Foundation
import MapKit

let stops: [(name: String, places: [(Double, Double)])] = [
    ("English Bay", [(49.2864, -123.1433), (49.2937, -123.1517), (49.2972, -123.1405), (49.2931, -123.1330), (49.2864, -123.1433)]),
    ("Seawall", [(49.2864, -123.1433), (49.2996, -123.1573), (49.3093, -123.1540), (49.3138, -123.1420), (49.3010, -123.1170), (49.2946, -123.1360), (49.2864, -123.1433)]),
    ("False Creek", [(49.2756, -123.1330), (49.2715, -123.1200), (49.2735, -123.1040), (49.2755, -123.1200), (49.2820, -123.1390)]),
    ("Kitsilano", [(49.2864, -123.1433), (49.2770, -123.1370), (49.2765, -123.1480), (49.2737, -123.1560), (49.2723, -123.1700), (49.2737, -123.1560), (49.2770, -123.1370), (49.2864, -123.1433)]),
    ("Prospect Point", [(49.2931, -123.1330), (49.3010, -123.1420), (49.3138, -123.1420), (49.3085, -123.1500), (49.3000, -123.1530), (49.2931, -123.1330)]),
]
struct Out: Codable { var name: String; var path: [[Double]] }
var out: [Out] = []

@MainActor func run() async {
    for s in stops {
        var path: [[Double]] = []
        for (a, b) in zip(s.places, s.places.dropFirst()) {
            let r = MKDirections.Request()
            r.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: a.0, longitude: a.1)))
            r.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: b.0, longitude: b.1)))
            r.transportType = .walking
            do {
                guard let line = try await MKDirections(request: r).calculate().routes.first?.polyline else { continue }
                var c = [CLLocationCoordinate2D](repeating: .init(), count: line.pointCount)
                line.getCoordinates(&c, range: NSRange(location: 0, length: line.pointCount))
                path += c.map { [($0.latitude * 1e6).rounded() / 1e6, ($0.longitude * 1e6).rounded() / 1e6] }
            } catch { print(s.name, error.localizedDescription) }
        }
        var far = 0.0
        for (a, b) in zip(path, path.dropFirst()) { far += CLLocation(latitude: a[0], longitude: a[1]).distance(from: CLLocation(latitude: b[0], longitude: b[1])) }
        print(s.name, path.count, "points", Int(far), "m")
        out.append(Out(name: s.name, path: path))
    }
    try! JSONEncoder().encode(out).write(to: URL(filePath: CommandLine.arguments[1]))
    exit(0)
}
Task { await run() }
RunLoop.main.run()
