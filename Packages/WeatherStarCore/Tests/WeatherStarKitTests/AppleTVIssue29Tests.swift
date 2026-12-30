import Foundation
import Testing
@testable import WeatherStarKit
@testable import WeatherStarUI

@Suite("Apple TV issue 29")
@MainActor
struct AppleTVIssue29Tests {
    @Test("Five-minute polls align just after the hour and do not drift with fetch duration")
    func observationCadence() {
        let hour = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ObservationRefresh.delay(after: hour.addingTimeInterval(-30), interval: 300) == 90)
        #expect(ObservationRefresh.delay(after: hour, interval: 300) == 60)
        #expect(ObservationRefresh.delay(after: hour.addingTimeInterval(60), interval: 300) == 300)
        #expect(ObservationRefresh.delay(after: hour.addingTimeInterval(142), interval: 300) == 218)
        #expect(ObservationRefresh.delay(after: hour.addingTimeInterval(142), interval: 600) == 518)
    }

    @Test("A Special Weather Statement keeps the message and instructions in hazards and ticker")
    func statementText() throws {
        let feature = try JSONDecoder().decode(AlertFeature.self, from: Data("""
        {"id":"austin-sps","properties":{
          "event":"Special Weather Statement",
          "headline":"Issued by NWS Austin-San Antonio TX",
          "description":"Patchy fog will develop\\nacross the Hill Country.\\n\\nVisibility may fall below one mile.",
          "instruction":"Slow down and use low-beam headlights.",
          "severity":"Moderate"
        }}
        """.utf8))
        let hazard = HazardItem(alert: feature)
        #expect(hazard.detail.contains("Patchy fog will develop across the Hill Country."))
        #expect(hazard.detail.contains("Slow down and use low-beam headlights."))
        #expect(hazard.tickerText.contains("VISIBILITY MAY FALL BELOW ONE MILE."))
        #expect(!hazard.tickerText.contains("\n"))
        #expect(WeatherBulletin(alert: feature) == nil)
    }

    @Test("Blank alert text falls back to the affected area")
    func emptyStatement() throws {
        let feature = try JSONDecoder().decode(AlertFeature.self, from: Data("""
        {"id":"empty","properties":{"event":"Special Weather Statement",
        "headline":" ","description":null,"instruction":"\\n","areaDesc":"Travis County"}}
        """.utf8))
        #expect(HazardItem(alert: feature).detail == "Travis County")
    }

    @Test("A long statement can scroll all the way to its instructions")
    func longStatementScrolls() {
        let hazard = HazardItem(id: "long", event: "Special Weather Statement",
                                detail: String(repeating: "Fog may reduce visibility across the area. ", count: 80)
                                    + "Use low-beam headlights.")
        for width in [CGFloat(640), 854] {
            let height = HazardsDisplay.contentHeight(for: [hazard], contentWidth: width)
            let (timing, scroll) = DisplayTiming.scrolling(contentHeight: height, viewportHeight: 367)
            #expect(height > 367)
            #expect(timing.totalDuration > DisplayTiming.standard.totalDuration)
            #expect(abs(scroll.offset(forBaseCount: Int.max) - Double(height - 367)) < 0.001)
        }
    }

    @Test("Long alert ticker strips preserve the complete text without oversized textures")
    func tickerStrips() {
        let text = String(repeating: "Fog may reduce visibility across the area. ", count: 80)
        let lines = ScrollTicker.hazardLines(text)
        #expect(lines.count > 1)
        #expect(lines.joined(separator: " ") == text.trimmingCharacters(in: .whitespaces))
        for line in lines {
            #expect(StarFont.regular.textWidth(line, size: 32) <= 1600)
        }
    }

    @Test("Austin labels include smaller towns to the north and west")
    func austinLabels() {
        let center = SavedLocation(name: "Austin, TX", latitude: 30.2672, longitude: -97.7431)
        #expect(RadarLabelLayout.towns.contains { $0.name == "Burnet" })
        #expect(RadarLabelLayout.towns.contains { $0.name == "Georgetown" })
        #expect(RadarLabelLayout.towns.contains { $0.name == "Llano" })
        for width in [CGFloat(640), 854] {
            let labels = RadarLabelLayout.place(center: center, visibleWidth: width)
            #expect(labels.first?.name == "Austin")
            #expect(labels.count > 5)
            #expect(labels.contains { !$0.isHome && $0.point.y < RadarDisplay.Layout.height / 2 })
            #expect(labels.contains { !$0.isHome && $0.point.x < width / 2 })
            for (index, label) in labels.enumerated() {
                for other in labels.dropFirst(index + 1) {
                    #expect(!label.textFrame.intersects(other.textFrame))
                }
            }
        }
    }

    @Test("The bundled county overlay contains boundaries around Austin")
    func austinCounties() throws {
        let map = try #require(VectorMap.bundled)
        let counties = try #require(map.layers[.counties])
        let austinArea = CGRect(x: -98.3, y: 29.8, width: 1.1, height: 1.1)
        #expect(counties.contains { $0.bounds.insetBy(dx: -0.01, dy: -0.01).intersects(austinArea) })
    }
}

private final class ObservationProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        // Fail instead of returning a fixture if the client regresses to cached observations.
        guard request.cachePolicy == .reloadIgnoringLocalCacheData,
              request.value(forHTTPHeaderField: "Cache-Control") == "no-cache",
              request.url?.path == "/stations/KAUS/observations",
              URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.contains(URLQueryItem(name: "limit", value: "2")) == true
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Cache-Control": "max-age=3600"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
        client?.urlProtocol(self, didLoad: Data(#"{"features":[]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("Fresh observation requests")
struct ObservationRequestTests {
    @Test("Both observation consumers can bypass a long-lived station response cache")
    func freshRequests() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ObservationProtocol.self]
        let client = NWSClient(configuration: configuration)
        for _ in 0..<2 {
            let result = try await client.observations(
                stationURL: "https://api.weather.gov/stations/KAUS", limit: 2, retries: 0
            )
            #expect(result.features.isEmpty)
        }
    }
}
