import Testing
@testable import FindshotCore

struct DescriberTests {
    @Test func screenshotToolIsNotTheApp() {
        #expect(Describer.usableApp("CleanShot") == nil)
        #expect(Describer.usableApp("cleanshot x") == nil)
        #expect(Describer.usableApp("Unknown") == nil)
        #expect(Describer.usableApp("") == nil)
        #expect(Describer.usableApp("Safari") == "Safari")
    }
}
