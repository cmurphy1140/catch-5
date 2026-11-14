@testable import CatchFiveUI
import Testing

@Test func theOpeningTableNamesTheClassAndAsksMike() {
    #expect(HomeMotion.classLine == "Mrs. G's third period class")
    #expect(HomeMotion.askTitle == "Ask Mike a Question")
    #expect(HomeMotion.bookLine == "You need a read")
}

@Test func theQuestionBarSitsUnderPlayAndAboveTheFive() {
    // An iPhone SE's table edge and an iPhone 16 Pro Max's: the order holds on both.
    for edge in [112.0, 160.0] {
        let playBottom = HomeMotion.playCentre(edge: edge) + HomeMotion.playHeight / 2
        let askTop = HomeMotion.askCentre(edge: edge) - HomeMotion.askHeight / 2
        let askBottom = HomeMotion.askCentre(edge: edge) + HomeMotion.askHeight / 2
        #expect(askTop - playBottom == 12)
        #expect(HomeMotion.heroTop(edge: edge) > askBottom)
    }
    #expect(HomeMotion.askHeight >= 44)
}

@Test func theFiveLeansWithThePhoneButOnlySoFar() {
    let level = HomeMotion.lean(roll: 0, pitch: 45)
    #expect(level.x == 0 && level.y == 0 && level.glareX == 0.5 && level.glareY == 0.5)
    let far = HomeMotion.lean(roll: 90, pitch: -90)
    #expect(far.y == 5 && far.x == 5 && far.glareX == 0.9 && abs(far.glareY - 0.1) < 0.0001)
    #expect(HomeMotion.seats.count == 5 && HomeMotion.seats.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
}
