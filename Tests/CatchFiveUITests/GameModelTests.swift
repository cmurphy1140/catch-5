import CatchFive
@testable import CatchFiveUI
import CoreText
import Foundation
import SwiftUI
import Testing

@MainActor @Test func humanActionAdvancesComputersAndStopsForHuman() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.send(.bid(9))
    #expect(model.match.hand.nextSeat == 1)
    for _ in 0..<3 { model.stepComputer() }
    #expect(model.isHumanTurn)
    #expect(model.match.hand.phase == .choosingTrump)
    model.stepComputer()
    #expect(model.match.hand.phase == .choosingTrump)
    model.send(.chooseTrump(.hearts))
    #expect(model.match.hand.phase == .playing)
    model.send(.play(try #require(model.humanCards.first)))
    #expect(model.match.hand.currentTrick.count == 1)
}

@MainActor @Test func acceptedHumanMoveSavesAndInvalidMoveShowsError() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: deck, dealer: 3), saveURL: url)
    model.send(.bid(1))
    #expect(model.errorMessage != nil)
    #expect(model.match.hand.nextSeat == 0)
    model.send(.bid(2))
    #expect(model.errorMessage == nil)
    let restored = try MatchSave.read(from: url)
    #expect(restored.hand.auction.highestBid == 2)
    #expect(restored.hand.nextSeat == 1)
}

@MainActor @Test func modelDescribesAuctionCallsAndContract() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    #expect(model.latestCall(for: 0) == nil)
    #expect(model.contract == nil)
    model.send(.bid(nil))
    #expect(model.latestCall(for: 0) == "Pass")
    for _ in 0..<3 { model.stepComputer() }
    #expect(model.match.hand.phase == .choosingTrump)
    let bidder = try #require(model.match.hand.auction.winner)
    let bid = try #require(model.match.hand.auction.highestBid)
    #expect(model.latestCall(for: bidder) == "Bid \(bid)")
    #expect(model.contract == "\(model.seatNames[bidder]) bid \(bid)")
}

@MainActor @Test func hintMatchesTheComputerStrategyAndClearsAfterActing() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    #expect(model.hint == nil)
    model.showHint()
    let hint = try #require(model.hint)
    #expect(hint.action == ComputerPlayer.decide(try PlayerView(match: model.match, seat: 0)))
    #expect(!hint.reason.isEmpty)
    model.send(hint.action)
    #expect(model.hint == nil)
    model.showHint()
    #expect(model.hint == nil)   // not the human's turn
}

@MainActor @Test func explanationsNameTheSeatAndCompareTheHumanToTheStrategy() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.send(.bid(9))   // nobody can outbid nine, so the human names trump and leads
    for _ in 0..<3 { model.stepComputer() }
    model.send(.chooseTrump(.clubs))
    // Play the card the strategy would not choose, if there is one, then let the computers follow.
    let advice = try #require(ComputerPlayer.advise(PlayerView(match: model.match, seat: 0)))
    let other = model.humanCards.first { model.allows(.play($0)) && .play($0) != advice.action }
    model.send(.play(other ?? model.humanCards[0]))
    for _ in 0..<3 { model.stepComputer() }
    let trick = try #require(model.match.hand.completedTricks.last)
    #expect(model.explanation(for: trick.plays[1], inLastTrick: true) == nil)
    let you = try #require(model.explanation(for: trick.plays[0], inLastTrick: true))
    #expect(you.hasPrefix("You played the"))
    if other != nil { #expect(you.contains("strategy would have")) }
    model.explain(trick.plays[0], inLastTrick: true)
    #expect(model.explanation == you)
    model.explain(trick.plays[0], inLastTrick: true)
    #expect(model.explanation == nil)   // second tap dismisses
}

@MainActor @Test func humanCardsSortTrumpFirstThenBySuitAndRank() throws {
    var deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    deck.swapAt(0, 30)   // seat 0 holds a mixed hand
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    model.send(.chooseTrump(.clubs))
    let cards = model.humanCards
    #expect(Set(cards) == Set(model.match.hand.hands[0]))
    let trumps = cards.prefix { $0.suit == .clubs }
    #expect(!trumps.isEmpty && !cards.dropFirst(trumps.count).contains { $0.suit == .clubs })
    #expect(trumps.map(\.rank.rawValue) == trumps.map(\.rank.rawValue).sorted(by: >))
}

@Test func computersPlayAndCollectOnOneTunableBeat() {
    // One constant paces every computer play and every collected hand, whatever the saved pace (T11).
    #expect(Theme.Motion.botBeat == .seconds(2))
    for speed in Settings.PlaySpeed.allCases {
        let settings = Settings(playSpeed: speed)
        #expect(settings.delay(leadingTrick: true) == Theme.Motion.botBeat)
        #expect(settings.delay(leadingTrick: false) == Theme.Motion.botBeat)
        #expect(settings.trickHold == Theme.Motion.botBeat)
    }
}

@Test func familySeatNamesAreTheDefaults() {
    #expect(Settings.defaultSeatNames == ["Cheryl", "Marcus", "Meg", "Monica"])
    #expect(Settings().seatNames == ["Cheryl", "Marcus", "Meg", "Monica"])
}

@Test func settingsRoundTripThroughDiskAndTolerateMissingKeys() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    var settings = Settings()
    settings.playSpeed = .quick
    settings.seatNames[1] = "Mum"
    settings.haptics = false
    try SettingsStore.write(settings, to: url)
    #expect(try SettingsStore.read(from: url) == settings)
    try Data("{\"playSpeed\":\"relaxed\"}".utf8).write(to: url)
    let partial = try SettingsStore.read(from: url)
    #expect(partial.playSpeed == .relaxed && partial.seatNames == Settings.defaultSeatNames && partial.haptics)
}

@MainActor @Test func seatNamesFlowIntoContractAndExplanations() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.settings.seatNames = ["Connor", "Mum", "Dad", "Sis"]
    model.send(.bid(nil))
    for _ in 0..<3 { model.stepComputer() }
    let bidder = try #require(model.match.hand.auction.winner)
    #expect(model.contract?.hasPrefix(["Connor", "Mum", "Dad", "Sis"][bidder]) == true)
}

@MainActor @Test func illegalPlayExplainsFollowSuitInPlainWords() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 0))   // West leads after the auction
    for _ in 0..<3 { model.stepComputer() }
    model.send(.bid(9))
    model.send(.chooseTrump(.hearts))
    #expect(model.match.hand.nextSeat == 0)
    model.send(.play(Card(.clubs, .two)))   // not held
    #expect(model.errorMessage?.contains("not in your hand") == true)
    #expect(GameModel.message(for: HandError.mustFollowSuit).contains("follow suit"))
    #expect(GameModel.message(for: HandError.mustLeadTrump).contains("lead a trump"))
    #expect(GameModel.message(for: RuleError.invalidBid).contains("bid"))
}

@MainActor @Test func trumpChoiceReportsDiscards() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    let nonTrumps = model.humanCards.filter { $0.suit != .hearts }.count
    model.send(.chooseTrump(.hearts))
    // Every seat announces its count, the way a real table does; six each afterwards, so a seat that
    // threw n kept 6 - n trumps. The human's own number is what it always was.
    let announcement = try #require(model.notice)
    #expect(announcement.hasPrefix("Discarded: "))
    #expect(announcement.contains(nonTrumps == 0 ? "You none" : "You \(nonTrumps)"))
    for seat in 1..<4 {
        let count = model.match.hand.discardCounts[seat]
        #expect(announcement.contains(count == 0 ? "\(model.seatNames[seat]) none" : "\(model.seatNames[seat]) \(count)"))
    }
    model.send(.play(model.humanCards[0]))
    #expect(model.notice == nil)
}

@MainActor @Test func easySettingDrivesComputersButNotHintsAndLabelsExplanations() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.settings.difficulty = .easy
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    model.send(.chooseTrump(.clubs))
    model.showHint()
    let hint = try #require(model.hint)
    #expect(hint.action == ComputerPlayer.decide(try PlayerView(match: model.match, seat: 0)))   // Standard, not Easy
    model.send(hint.action)
    let before = model.match
    model.stepComputer()
    let played = try #require(model.match.hand.currentTrick.last)
    #expect(.play(played.card) == EasyPlayer.decide(try PlayerView(match: before, seat: 1)))
    #expect(model.explanation(for: played, inLastTrick: false) == nil)
    while model.match.hand.phase == .playing {
        if model.isHumanTurn { model.send(.play(try #require(model.match.hand.legalMoves(seat: 0).first))) }
        else { model.stepComputer() }
    }
    let text = try #require(model.explanation(for: played, inLastTrick: false, trickIndex: 0))
    #expect(text.hasPrefix("\(Settings.defaultSeatNames[1]) (easy) played the \(played.card.name)"))
    #expect(text.contains("Standard"))
}

@Test func rulesSheetContainsEveryHouseRuleParagraph() throws {
    // The rules document is the source of truth; the sheet must quote every rule paragraph verbatim.
    let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/catch-five-rules.md")
    let text = try String(contentsOf: docs, encoding: .utf8)
    let rules = text.components(separatedBy: "## Pending")[0]
    let paragraphs = rules.split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
    #expect(paragraphs.count >= 8)
    for paragraph in paragraphs { #expect(RulesText.allText.contains(paragraph), "missing: \(paragraph.prefix(40))") }
    #expect(RulesText.sections.flatMap(\.paragraphs).count == paragraphs.count)
}

@MainActor @Test func firstLaunchShowsRulesOnce() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: deck, dealer: 3), settingsURL: url)
    #expect(model.needsRulesIntroduction)
    model.markRulesSeen()
    #expect(!model.needsRulesIntroduction)
    let reloaded = GameModel(match: try Match(deck: deck, dealer: 3), settings: try SettingsStore.read(from: url))
    #expect(!reloaded.needsRulesIntroduction)
}

@MainActor @Test func undoneMatchSavesAndReloads() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: deck, dealer: 3), saveURL: url)
    #expect(!model.canUndo)
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    #expect(model.match.hand.phase == .choosingTrump && model.canUndo)
    let revision = model.revision
    model.undo()
    #expect(model.match.hand.phase == .bidding && model.match.hand.nextSeat == 0 && model.match.actionCount == 0)
    #expect(model.revision == revision + 1)
    #expect(try MatchSave.read(from: url).actionCount == 0)
    #expect(!model.canUndo)
}

@MainActor private func finishMatch(_ model: GameModel) throws {
    for _ in 0..<20000 {
        if model.match.winner != nil { return }
        if model.match.hand.phase == .finished { model.nextHand(); continue }
        if model.isHumanTurn {
            model.showHint()
            model.send(try #require(model.hint).action)
        } else {
            model.stepComputer()
        }
    }
}

@MainActor @Test func finishedMatchIsRecordedExactlyOnce() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), historyURL: url)
    let stamp = Date(timeIntervalSince1970: 1_800_000_000)
    model.now = { stamp }
    try finishMatch(model)
    #expect(model.records.count == 1)
    let record = try #require(model.records.first)
    #expect(record.date == stamp && record.scores == model.match.scores && record.hands == model.match.history.count)
    #expect(record.humanPlays == record.humanPlaysAgreed && record.humanPlays == record.hands * 6)
    #expect(model.handReview()?.tricks.count == 6)
    model.showHint()   // a no-op after the match; must not record again
    #expect(try MatchHistoryStore.read(from: url) == model.records)
    let restored = GameModel(match: model.match, records: try MatchHistoryStore.read(from: url), historyURL: url)
    restored.newGame()
    #expect(restored.records.count == 1)
    try finishMatch(restored)
    #expect(restored.records.count == 2)
}

@Test func statisticsAggregateAcrossRecords() {
    let won = MatchRecord(date: .init(), scores: [26, 10], winner: 0, hands: 6, difficulty: .standard, humanBids: 2, humanBidsMade: 2, humanPlays: 36, humanPlaysAgreed: 27)
    let lost = MatchRecord(date: .init(), scores: [12, 25], winner: 1, hands: 5, difficulty: .easy, humanBids: 2, humanBidsMade: 1, humanPlays: 30, humanPlaysAgreed: 15)
    let stats = Statistics([won, lost])
    #expect(stats.matches == 2 && stats.wins == 1)
    #expect(stats.averageMargin == 1.5)
    #expect(stats.contractRate == 0.75)
    #expect(stats.agreementRate.map { abs($0 - 42.0 / 66.0) < 0.0001 } == true)
    #expect(Statistics([]).contractRate == nil && Statistics([]).averageMargin == 0)
}

@MainActor @Test func corruptHistoryDoesNotBlockPlay() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("not json".utf8).write(to: url)
    #expect(throws: (any Error).self) { try MatchHistoryStore.read(from: url) }
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), records: MatchHistoryStore.readSettingAsideCorruption(at: url), historyURL: url)
    #expect(model.records.isEmpty)
    model.showHint()
    model.send(try #require(model.hint).action)
    #expect(model.errorMessage == nil)
}

@MainActor @Test func spokenDescriptionOfPlayNamesSeatAndCard() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.settings.seatNames[1] = "Mum"
    #expect(model.spokenDescription(of: Play(seat: 1, card: Card(.hearts, .ten))) == "Mum played the ten of hearts")
    #expect(model.spokenDescription(of: Play(seat: 0, card: Card(.spades, .ace))) == "Cheryl played the ace of spades")
    #expect(model.spokenDescription(of: Play(seat: 1, card: Card(.hearts, .ten)), winner: 1) == "Mum played the ten of hearts and took the hand")
}

@MainActor @Test func accessibilityValueReflectsLegality() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 0))   // West leads after the auction
    for _ in 0..<3 { model.stepComputer() }
    model.send(.bid(9))
    #expect(model.accessibilityValue(for: model.humanCards[0]) == "waiting for the auction to finish")
    model.send(.chooseTrump(.clubs))
    #expect(model.isHumanTurn)
    let legal = Set(model.match.hand.legalMoves(seat: 0))
    for card in model.humanCards {
        #expect(model.accessibilityValue(for: card) == (legal.contains(card) ? "playable" : "not legal now"))
    }
    model.send(.play(try #require(legal.first)))
    #expect(model.accessibilityValue(for: model.humanCards[0]) == "waiting for your turn")
}

@Test func matchRecordDecodesOlderFilesAndRejectsBadScores() throws {
    let older = Data("[{\"date\":\"2026-09-04T20:00:00Z\",\"scores\":[26,10],\"winner\":0,\"hands\":6}]".utf8)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try older.write(to: url)
    let records = try MatchHistoryStore.read(from: url)
    #expect(records.count == 1)
    #expect(records[0].scores == [26, 10] && records[0].humanBids == 0 && records[0].difficulty == .standard)
    try Data("[{\"date\":\"2026-09-04T20:00:00Z\",\"scores\":[26],\"winner\":0,\"hands\":6}]".utf8).write(to: url)
    #expect(throws: (any Error).self) { try MatchHistoryStore.read(from: url) }
}

@MainActor @Test func corruptHistoryIsSetAsideByLoadDefault() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: directory.appendingPathComponent("history.json"))
    let model = GameModel.loadDefault(in: directory)
    #expect(model.records.isEmpty)
    #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("history-corrupt.json").path))
    #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("history.json").path))
    // The drawn dealer may put a computer first; play stays usable either way.
    while !model.isHumanTurn { model.stepComputer() }
    model.showHint()
    model.send(try #require(model.hint).action)
    #expect(model.errorMessage == nil)
}

@MainActor @Test func reviewRowsShareExplanationWordingAndLabelEasySeats() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.settings.difficulty = .easy
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    model.send(.chooseTrump(.clubs))
    while model.match.hand.phase == .playing {
        if model.isHumanTurn { model.showHint(); model.send(try #require(model.hint).action) } else { model.stepComputer() }
    }
    let review = try #require(model.handReview())
    let west = try #require(review.tricks[0].plays.first { $0.play.seat == 1 })
    let text = model.describe(west)
    #expect(text.hasPrefix("\(Settings.defaultSeatNames[1]) (easy) played the \(west.play.card.name)"))
    #expect(text == model.explanation(for: west.play, inLastTrick: false, trickIndex: 0))
    #expect(!text.contains("::") && !text.contains("Play the"))
    #expect(model.finalPerformance == nil)
}

@Test func fannedHandCardsKeepAThumbSizedStrip() {
    // Six overlapped cards must fit the narrowest supported phone and each expose 44pt (docs/redesign-plan.md). The wide
    // cards (D97) are only dealt on screens at least `wideScreenWidth` across, so they are held to that width. The
    // larger cards no longer fit at their loosest overlap, so the check is on the fan `HandLayout` actually deals:
    // still one row, tightened to the screen, every strip a thumb wide.
    for (width, screen) in [(Theme.Card.handWidth, 375.0), (Theme.Card.handWidthWide, Theme.Card.wideScreenWidth)] {
        #expect(Theme.Card.touchStrip(width: width) >= Theme.Card.minimumTouchStrip)
        guard case .fan(let strip) = HandLayout.arrange(count: 6, cardWidth: width, available: screen - 32) else {
            Issue.record("six \(width) pt cards fell to two rows on a \(screen) pt screen"); continue
        }
        #expect(strip >= Theme.Card.minimumTouchStrip)
        #expect(width + 5 * strip <= screen - 32 + 0.001)
    }
    #expect(abs(Theme.Card.radius(width: 60) - 3.6) < 0.0001)
}

@MainActor @Test func lastHumanActionDescribesThePlayAndClearsOnUndo() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    #expect(model.lastHumanAction == nil)
    model.send(.bid(9))
    #expect(model.lastHumanAction == .bid(9))
    #expect(model.describe(.bid(9)) == "Bid 9" && model.describe(.bid(nil)) == "Passed")
    for _ in 0..<3 { model.stepComputer() }
    #expect(model.lastHumanAction == .bid(9))   // computer replies do not overwrite it
    model.send(.chooseTrump(.hearts))
    #expect(model.describe(try #require(model.lastHumanAction)) == "♥ named trump")
    let card = model.humanCards[0]
    model.send(.play(card))
    #expect(model.describe(.play(card)) == "\(card.label)\(card.suit.glyph) played")
    model.undo()
    #expect(model.lastHumanAction == nil)
    #expect(!model.humanCards.contains(Card(.clubs, .two)))
    model.send(.play(Card(.clubs, .two)))   // not held, so rejected: a failed send leaves it nil
    #expect(model.errorMessage != nil && model.lastHumanAction == nil)
}

@Test func schedulerHoldsAFinishedTrickOnceThenTreatsTheNextPlayAsALead() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    var match = try Match(deck: deck, dealer: 3)
    // During the auction there is nothing to hold and nothing to lead.
    #expect(TableScheduler.plan(hand: match.hand, collapsedTricks: 0) == (false, true, false))
    try match.bid(seat: 0, amount: 9)
    for seat in 1...3 { try match.bid(seat: seat, amount: nil) }
    try match.chooseTrump(seat: 0, suit: .clubs)
    #expect(TableScheduler.plan(hand: match.hand, collapsedTricks: 0) == (false, true, true))   // first lead waits for the deal
    try match.play(seat: 0, card: try #require(match.hand.legalMoves(seat: 0).first))
    #expect(TableScheduler.plan(hand: match.hand, collapsedTricks: 0) == (false, false, false))  // a follow
    for _ in 0..<3 {
        let seat = try #require(match.hand.nextSeat)
        try match.play(seat: seat, card: try #require(match.hand.legalMoves(seat: seat).first))
    }
    #expect(match.hand.completedTricks.count == 1)
    #expect(TableScheduler.plan(hand: match.hand, collapsedTricks: 0) == (true, false, false))   // hold, then a lead follows the hold
    #expect(TableScheduler.plan(hand: match.hand, collapsedTricks: 1) == (false, true, false))   // already collapsed: plain lead
}

@MainActor @Test func noticeSurvivesComputerRepliesUntilTheHumanActs() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 0))   // West bids first
    for _ in 0..<3 { model.stepComputer() }
    model.send(.bid(9))
    model.send(.chooseTrump(.hearts))
    let notice = try #require(model.notice)
    #expect(notice.hasPrefix("Discarded: ") && notice.contains("You "))
    #expect(model.describe(.nineAndOut) == "Bid 9 and out")
    // Play a card: the notice belongs to the previous action and clears.
    model.send(.play(try #require(model.humanCards.first)))
    #expect(model.notice == nil)
}

@Test func castHasThreeDistinctNamesAndPortraits() {
    #expect(Cast.opponents.count == 3)
    #expect(Set(Cast.opponents.map(\.name)).count == 3)
    #expect(Set(Cast.opponents.map(\.portrait)).count == 3)
    #expect(Cast.opponents.map(\.name) == ["Hazel", "Otto", "Rue"])
    #expect(Cast.playerChoices.count == 4)
    #expect(Set(Cast.playerChoices).count == 4)
    #expect(Cast.defaultPlayerPortrait == Cast.playerChoices[0])
    #expect(Cast.seatWords == ["You", "West", "Partner", "East"])
}

@Test func castDressesAsScholarsAndOldFacesStillDecode() throws {
    // Every face at the table and in the pickers wears at least one scholarly part (D92).
    let scholarly: (Portrait) -> Bool = { face in
        face.feature == .spectacles || face.hat == .mortarboard || [.tweed, .oxford, .burgundy].contains(face.shirt)
    }
    #expect(Cast.opponents.allSatisfy { scholarly($0.portrait) })
    #expect(Cast.playerChoices.allSatisfy(scholarly))
    // Each computer player keeps the skin, hair and feature that make them recognisable.
    #expect(Cast.opponents.map(\.portrait.skin) == [.light, .tan, .brown])
    #expect(Cast.opponents.map(\.portrait.hair) == [.bob, .short, .curly])
    // A settings file saved before the scholars, carrying the old parts, still loads with its face intact.
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let old = "{\"playerName\":\"Mum\",\"playerPortrait\":{\"skin\":\"brown\",\"hair\":\"bald\",\"hairColor\":\"black\","
        + "\"feature\":\"glasses\",\"hat\":\"flower\",\"shirt\":\"mustard\"}}"
    try Data(old.utf8).write(to: url)
    let read = try SettingsStore.read(from: url)
    #expect(read.playerPortrait == Portrait(skin: .brown, hair: .bald, hairColor: .black, feature: .glasses, hat: .flower, shirt: .mustard))
}

@Test func settingsRoundTripKeepsPlayerNameAndPortrait() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    var settings = Settings()
    #expect(!settings.hasSignedIn)
    settings.playerName = "Connor"
    settings.playerPortrait = Cast.playerChoices[2]
    try SettingsStore.write(settings, to: url)
    let read = try SettingsStore.read(from: url)
    #expect(read == settings)
    #expect(read.hasSignedIn && read.playerName == "Connor" && read.playerPortrait == Cast.playerChoices[2])
}

@Test func settingsWithoutPlayerFieldsLoadsSignedOut() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("{\"playSpeed\":\"relaxed\"}".utf8).write(to: url)
    let settings = try SettingsStore.read(from: url)
    #expect(settings.playerName == nil && !settings.hasSignedIn)
    #expect(settings.playerPortrait == Cast.defaultPlayerPortrait)
    #expect(settings.seatNames == ["Cheryl", "Marcus", "Meg", "Monica"])
}

@Test func oldSettingsFileMigratesDefaultSeatNamesToCast() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("{\"seatNames\":[\"You\",\"West\",\"Mum\",\"East\"]}".utf8).write(to: url)
    let settings = try SettingsStore.read(from: url)
    #expect(settings.seatNames == ["You", "Marcus", "Mum", "Monica"])
}

@MainActor @Test func matchInProgressIsFalseForFreshAndFinishedMatches() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(!model.matchInProgress)
    model.send(.bid(nil))
    #expect(model.matchInProgress)
    try finishMatch(model)
    #expect(model.match.winner != nil)
    #expect(!model.matchInProgress)
    model.newGame()
    #expect(!model.matchInProgress)
}

@MainActor @Test func signInTrimsNameAndSetsSeatZero() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(!model.settings.hasSignedIn)
    model.signIn(name: "  Mum ", portrait: Cast.playerChoices[3], difficulty: .easy)
    #expect(model.settings.playerName == "Mum")
    #expect(model.seatNames[0] == "Mum")
    #expect(model.settings.playerPortrait == Cast.playerChoices[3])
    #expect(model.settings.difficulty == .easy)
    #expect(model.settings.hasSignedIn)
}

@MainActor @Test func seatSummaryIncludesSeatWord() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(model.seatSummary(for: 1).hasPrefix("Marcus, West, "))
    #expect(model.seatSummary(for: 3).hasSuffix("dealer"))
    #expect(model.seatSummary(for: 0).hasPrefix("Cheryl, "))
    #expect(model.seatSummary(for: 0).hasSuffix("to act"))
}

@Test func textBoostRaisesTheDefaultTwoStepsAndStopsAtTheLargest() {
    #expect(Theme.textBoostSteps == 2)
    #expect(DynamicTypeSize.large.boosted(by: Theme.textBoostSteps) == .xxLarge)
    #expect(DynamicTypeSize.accessibility5.boosted(by: Theme.textBoostSteps) == .accessibility5)
    #expect(DynamicTypeSize.xSmall.boosted(by: -3) == .xSmall)
    // Cards still stop at XXXL, so a user two steps below it is the last to see them grow.
    #expect(DynamicTypeSize.xLarge.boosted(by: Theme.textBoostSteps) == Theme.Card.maximumTypeSize)
}

@Test func dealtCardsStartAtTheDealersDeckAndTheBandFrowns() {
    // Every refill card starts on the deck beside the dealer (T12), wherever that dealer sits, and lands
    // on its own place in the fan: the flight is the deck's centre less the card's resting centre.
    let fan = CGRect(x: 16, y: 600, width: 360, height: 110)
    let strip = 48.0, width = 58.0
    let west = CGPoint(x: 70, y: 250), north = CGPoint(x: 196, y: 90), mine = CGPoint(x: 150, y: 740)
    for deck in [west, north, mine] {
        for slot in 0..<6 {
            let centre = HandFanView.cardCentre(slot: slot, count: 6, strip: strip, cardWidth: width, in: fan)
            let origin = HandFanView.dealOrigin(slot: slot, count: 6, strip: strip, cardWidth: width, in: fan, deck: deck)
            #expect(abs(centre.x + origin.width - deck.x) < 0.001 && abs(centre.y + origin.height - deck.y) < 0.001)
        }
    }
    // The cards spread one strip apart around the fan's middle and rest on its bottom edge.
    let first = HandFanView.cardCentre(slot: 0, count: 6, strip: strip, cardWidth: width, in: fan)
    let last = HandFanView.cardCentre(slot: 5, count: 6, strip: strip, cardWidth: width, in: fan)
    #expect(abs((first.x + last.x) / 2 - fan.midX) < 0.001 && abs(last.x - first.x - 5 * strip) < 0.001)
    #expect(abs(first.y - (fan.maxY - width * Theme.Card.ratio / 2)) < 0.001)
    // A dealer on the left deals in from the left and above; your own deck, under the fan, deals up into it.
    #expect(HandFanView.dealOrigin(slot: 0, count: 6, strip: strip, cardWidth: width, in: fan, deck: west).width < 0)
    #expect(HandFanView.dealOrigin(slot: 5, count: 6, strip: strip, cardWidth: width, in: fan, deck: north).height < 0)
    #expect(HandFanView.dealOrigin(slot: 2, count: 6, strip: strip, cardWidth: width, in: fan, deck: mine).height > 0)
    // The frown's middle sits `dip` above its corners.
    let band = HeaderBandShape(dip: 20).path(in: CGRect(x: 0, y: 0, width: 300, height: 100)).boundingRect
    #expect(band.maxY == 100 && band.minY == 0)
    #expect(Theme.Motion.dealHold > .zero)
}

@MainActor @Test func rootOpensOnLoginUntilSignedInThenOnTheTable() {
    #expect(RootView.initialScreen(for: Settings(), matchInProgress: false) == .login)
    #expect(RootView.initialScreen(for: Settings(hasSeenRules: true, playerName: "Connor"), matchInProgress: false) == .menu)
}

@MainActor @Test func aGuestBuildOpensOnHerLetterThenTheHomePage() {
    // The letter is the first screen until it has been opened (D194); screenshot stages skip it, except `letter`.
    #expect(RootView.opensOnLetter(stage: nil, hasNote: true, seen: false))
    #expect(!RootView.opensOnLetter(stage: nil, hasNote: true, seen: true))
    #expect(!RootView.opensOnLetter(stage: nil, hasNote: false, seen: false))
    #expect(!RootView.opensOnLetter(stage: "home", hasNote: true, seen: false))
    #expect(RootView.opensOnLetter(stage: "letter", hasNote: true, seen: true))
    #expect(!RootView.opensOnLetter(stage: "letter", hasNote: false, seen: false))
    // Behind the letter is the home page, even on a phone with no player yet or one that just left the table.
    #expect(RootView.initialScreen(for: Settings(), matchInProgress: false, opensOnLetter: true) == .menu)
    #expect(RootView.initialScreen(for: Settings(playerName: "Emma"), matchInProgress: false, opensOnLetter: true) == .menu)
    #expect(RootView.initialScreen(for: Settings(hasSeenRules: true, playerName: "Emma"), matchInProgress: true,
                                   leftTableAgo: 60, opensOnLetter: true) == .menu)
}

@MainActor @Test func herDogOpensEveryOrdinaryLaunch() {
    // After her letter the first time (D195), then right at the start of every launch after it (D196).
    #expect(RootView.dogRunsAtLaunch(stage: nil, opensOnLetter: true, resumesTable: false))
    #expect(RootView.dogRunsAtLaunch(stage: nil, opensOnLetter: false, resumesTable: false))
    #expect(RootView.dogRunsAtLaunch(stage: "letter", opensOnLetter: true, resumesTable: false))
    // Coming straight back to the table (D144) goes without her, and so do the screenshot stages.
    #expect(!RootView.dogRunsAtLaunch(stage: nil, opensOnLetter: false, resumesTable: true))
    #expect(!RootView.dogRunsAtLaunch(stage: "home", opensOnLetter: false, resumesTable: false))
    #expect(!RootView.dogRunsAtLaunch(stage: "loading", opensOnLetter: false, resumesTable: false))
    #expect(!RootView.dogRunsAtLaunch(stage: "table", opensOnLetter: false, resumesTable: true))
}

@MainActor @Test func rootNeverSignedInAlwaysGoesToLoginEvenWithAMatchInProgress() {
    #expect(RootView.initialScreen(for: Settings(), matchInProgress: true) == .login)
}

@MainActor @Test func rootOpensOnTheMenuEvenWithAMatchInProgress() {
    // The dealt opening lifts onto the front page; the match waits behind Back to the table (D141).
    let settings = Settings(hasSeenRules: true, playerName: "Connor")
    #expect(RootView.initialScreen(for: settings, matchInProgress: true) == .menu)
    #expect(RootView.initialScreen(for: settings, matchInProgress: false) == .menu)
}

@MainActor @Test func aShortAbsenceFromTheTableComesBackToTheTable() throws {
    // The phone may close the app in the background; a launch soon after leaving the table returns to it (D144).
    let settings = Settings(hasSeenRules: true, playerName: "Connor")
    #expect(RootView.initialScreen(for: settings, matchInProgress: true, leftTableAgo: 60) == .table)
    #expect(RootView.initialScreen(for: settings, matchInProgress: true, leftTableAgo: RootView.resumeWindow + 1) == .menu)
    #expect(RootView.initialScreen(for: settings, matchInProgress: false, leftTableAgo: 60) == .menu)   // nothing to come back to
    #expect(RootView.initialScreen(for: settings, matchInProgress: true, leftTableAgo: -5) == .menu)    // a clock set back
    #expect(RootView.initialScreen(for: Settings(), matchInProgress: true, leftTableAgo: 60) == .login)
    // The note is written from the table and wiped from anywhere else.
    let defaults = try #require(UserDefaults(suiteName: "resume-\(UUID().uuidString)"))
    let left = Date(timeIntervalSince1970: 1_000)
    #expect(RootView.leftTableAgo(defaults: defaults) == nil)
    RootView.noteLeaving(onTable: true, defaults: defaults, now: left)
    #expect(RootView.leftTableAgo(defaults: defaults, now: left.addingTimeInterval(90)) == 90)
    RootView.noteLeaving(onTable: false, defaults: defaults, now: left)
    #expect(RootView.leftTableAgo(defaults: defaults) == nil)
}

@MainActor @Test func rootResumesPassAndPlayWithTheCurtainDown() throws {
    // A restored pass-and-play match waits behind the menu, and nobody's hand is showing: the curtain
    // is down for whoever is next, exactly as a fresh restore leaves `revealedSeat`.
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = GameModel.loadDefault(in: directory)
    model.newGame(mode: .passAndPlay)
    model.dismissDealerDraw()
    model.ready()
    model.send(.bid(nil))
    var settings = model.settings
    settings.setPlayerName("Connor")
    settings.hasSeenRules = true
    model.settings = settings
    let restored = GameModel.loadDefault(in: directory)
    #expect(restored.revealedSeat == nil)
    #expect(restored.matchInProgress)
    #expect(RootView.initialScreen(for: restored.settings, matchInProgress: restored.matchInProgress) == .menu)
}

@Test func tablePauseHoldsWhileAnyCoverRemains() {
    var pause = TablePause()
    #expect(!pause.isPaused)
    pause.welcomeShown = true
    #expect(pause.isPaused)
    // A sheet opened over the welcome card: closing the sheet alone must not resume play.
    pause.sheetShown = true
    pause.sheetShown = false
    #expect(pause.isPaused)
    pause.welcomeShown = false
    #expect(!pause.isPaused)
    pause.sceneActive = false
    #expect(pause.isPaused)
    pause.sceneActive = true
    pause.dialogShown = true
    #expect(pause.isPaused)
    pause.dialogShown = false
    pause.inspectingTrick = true
    #expect(pause.isPaused)
    pause.inspectingTrick = false
    pause.drawShown = true
    #expect(pause.isPaused)
}

@MainActor @Test func saveFailureKeepsTheAcceptedMoveAndRetryWritesTheSameState() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    // The directory does not exist yet, so the first save fails.
    let url = directory.appendingPathComponent("game.json")
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), saveURL: url)
    model.send(.bid(nil))
    #expect(model.match.actionCount == 1)
    #expect(model.lastHumanAction == .bid(nil))
    #expect(model.errorMessage == nil)
    #expect(model.saveError != nil)
    #expect(model.revision == 1)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    model.retrySave()
    #expect(model.saveError == nil)
    #expect(model.match.actionCount == 1)
    #expect(try MatchSave.read(from: url).actionCount == 1)
}

@Test func handLayoutFansOnlyWhenEveryStripIsThumbSized() {
    // Six 64 pt cards on the iPhone 16 (393 − 32 padding − 16 inset): a fan with the full overlap.
    #expect(HandLayout.arrange(count: 6, cardWidth: 64, available: 345) == .fan(strip: Theme.Card.touchStrip(width: 64)))
    // Cards grown by Dynamic Type still fan while every strip stays at 44 or more.
    #expect(HandLayout.arrange(count: 6, cardWidth: 120, available: 345) == .fan(strip: 45))
    // Any wider and the fan would hide part of a thumb target: two rows of three instead.
    let rows = HandLayout.arrange(count: 6, cardWidth: 130, available: 345)
    #expect(rows == .rows(perRow: 3, strip: 107.5))
    // Rows keep the invariant too, and never overlap more than the fan would.
    if case let .rows(perRow, strip) = rows { #expect(strip >= Theme.Card.minimumTouchStrip && perRow == 3) }
    // Fewer cards fan at any size; a single card needs no strip at all.
    #expect(HandLayout.arrange(count: 3, cardWidth: 100, available: 345) == .fan(strip: Theme.Card.touchStrip(width: 100)))
    #expect(HandLayout.arrange(count: 1, cardWidth: 100, available: 200) == .fan(strip: Theme.Card.touchStrip(width: 100)))
    // Height follows the arrangement so the hand never clips.
    #expect(HandLayout.height(of: .fan(strip: 56), cardWidth: 64) == 64 * Theme.Card.ratio + 16 + Theme.Card.fanDrop)
    #expect(HandLayout.height(of: .rows(perRow: 3, strip: 84), cardWidth: 100) == 2 * 100 * Theme.Card.ratio + 8 + 16)
}

@Test func seatRowLeavesRoomForThePileOnEveryVerifiedWidth() {
    // The pile's footprint: a card nudged toward either side seat, plus breathing room.
    let pile = TableLayout.pileReservation
    #expect(pile > Theme.Card.pileWidth + 2 * Theme.Table.sideNudge)
    // iPhone 16 (393 − 32) and SE (375 − 32): the tiles give way before the pile can touch them.
    for available in [361.0, 343.0] {
        let tile = TableLayout.sideSeatWidth(available: available)
        #expect(tile <= Theme.Table.seatTileWidth)
        #expect(tile >= TableLayout.minimumSeatWidth)
        #expect(2 * tile + TableLayout.pileReservation(scale: TableLayout.pileScale(available: available, preferred: 1.35)) + 2 * TableLayout.seatGap <= available + 0.01)
    }
    // Plenty of room: the tile keeps its full width.
    #expect(TableLayout.sideSeatWidth(available: 600) == Theme.Table.seatTileWidth)
}

@Test func beginnerModeIsOnByDefaultAndForOlderSettingsFiles() throws {
    // Guidance is the app's original behaviour, so a settings file from before the switch keeps it (spec R14).
    #expect(Settings().beginnerMode)
    let older = try JSONDecoder().decode(Settings.self, from: Data(#"{"playerName":"Connor"}"#.utf8))
    #expect(older.beginnerMode)
    var normal = Settings(); normal.beginnerMode = false
    let round = try JSONDecoder().decode(Settings.self, from: try JSONEncoder().encode(normal))
    #expect(!round.beginnerMode)
}

@MainActor @Test func seatTilesHoldTheLargerFaceAndItsHaloOnEveryVerifiedWidth() {
    // Faces grew to at least 1.6× their first size (spec R2). At rest, face and halo fit inside the tile the
    // pile row hands a side seat on the verified widths (iPhone 16 Pro and 16, less the table's inset); at
    // full breath the halo may use the gap beside the tile, never the pile's reservation (N48).
    #expect(Theme.Table.portraitSize >= 36 * 1.6)
    let halo = Theme.Table.portraitSize + 2 * Theme.Table.activeRingGap
    for available in [370.0, 361.0] {
        let tile = TableLayout.sideSeatWidth(available: available)
        #expect(tile >= halo)
        #expect(halo * Theme.Table.activePulseScale <= tile + 2 * TableLayout.seatGap)
        // A big moment's face (N36) keeps the same bound, so it never reaches a card on the pile.
        #expect(Theme.Table.portraitSize * Theme.Table.bigMomentScale <= tile + 2 * TableLayout.seatGap)
    }
}

@MainActor @Test func tableFacesAreAFifthSmallerAndTheirHeadsPopOutOfTheirDiscs() {
    // About a fifth smaller than the 86 pt faces of N48, so the table breathes (D93).
    #expect(Theme.Table.portraitSize >= 86 * 0.75 && Theme.Table.portraitSize <= 86 * 0.85)
    // The head rises over the disc's top edge (N49), by a tenth of the face or so.
    #expect(PortraitView.popOverflow(top: PortraitView.headTop) >= 0.08)
    // The seat keeps room above the disc for the tallest hat, so nothing reaches into the header.
    #expect(Theme.Table.portraitHeadroom >= PortraitView.popOverflow(top: PortraitView.tallestTop))
}

@MainActor @Test func validationMessagesExplainRefusalsWithoutChangingTheMatch() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    // Your bid: a legal bid has no message; passing is legal too.
    #expect(model.validationMessage(for: .bid(2)) == nil)
    #expect(model.validationMessage(for: .bid(nil)) == nil)
    model.send(.bid(nil))
    let count = model.match.actionCount
    // Hazel is bidding now: anything you try waits for her, and nothing is recorded.
    #expect(model.validationMessage(for: .bid(3)) == "Wait for Marcus.")
    model.refuse(.bid(3))
    #expect(model.refusal == "Wait for Marcus.")
    #expect(model.match.actionCount == count)
    // Play until it is your turn to follow a computer's lead.
    var followed = false
    for _ in 0..<40 where !followed {
        if model.isHumanTurn {
            switch model.match.hand.phase {
            case .choosingTrump: model.send(.chooseTrump(model.humanCards[0].suit))
            case .playing:
                if let led = model.match.hand.currentTrick.first?.card.suit,
                   model.humanCards.contains(where: { $0.suit == led }),
                   let offSuit = model.humanCards.first(where: { $0.suit != led }) {
                    let before = model.match.actionCount
                    #expect(model.validationMessage(for: .play(offSuit)) == "Follow \(led.rawValue); you still have \(led.rawValue).")
                    #expect(model.match.actionCount == before)
                    followed = true
                } else {
                    model.send(.play(try #require(model.match.hand.legalMoves(seat: 0).first)))
                }
            default: model.send(.bid(nil))
            }
        } else {
            model.stepComputer()
        }
    }
    #expect(followed, "the fixed deck should make you follow suit at least once")
    // An accepted action clears the standing refusal.
    #expect(model.refusal == nil)
    #expect(model.validationMessage(for: .play(Card(.clubs, .two))) == nil || model.validationMessage(for: .play(Card(.clubs, .two))) == "That card is not in your hand.")
}

@MainActor @Test func dealerGetsBidContextAndNineAndOutStaysEngineChecked() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    // Dealer 3: you bid first and are not the dealer, so no context line.
    let early = GameModel(match: try Match(deck: deck, dealer: 3))
    #expect(early.auctionContext == nil)
    // Dealer 0: the three computers bid before you; the line explains matching or the forced 2.
    let model = GameModel(match: try Match(deck: deck, dealer: 0))
    #expect(model.auctionContext == nil)   // not your turn yet
    for _ in 0..<3 { model.stepComputer() }
    #expect(model.isHumanTurn)
    let context = try #require(model.auctionContext)
    if let high = model.match.hand.auction.highestBid {
        #expect(context == "As dealer you may match the high bid of \(high).")
    } else {
        #expect(context == "Everyone passed, so as dealer you must bid at least 2.")
    }
    // Confirming 9 and out still goes through the engine: after a pass it is refused, and nothing changes.
    model.send(.bid(nil))
    let count = model.match.actionCount
    #expect(!model.allows(.nineAndOut))
    model.send(.nineAndOut)
    #expect(model.match.actionCount == count)
    #expect(model.auctionContext == nil)
}

@MainActor @Test func aDealerFacingNineAndOutIsToldToPassAndCannotMatch() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    var match = try Match(deck: deck, dealer: 0)
    try match.apply(.nineAndOut, seat: 1)
    try match.apply(.bid(nil), seat: 2)
    try match.apply(.bid(nil), seat: 3)
    let model = GameModel(match: match)
    #expect(model.isHumanTurn)
    #expect(model.auctionContext == "A 9 and out stands, and the dealer may not match it: pass.")
    #expect(!model.allows(.nineAndOut))
    #expect(model.allows(.bid(nil)))
}

@Test func handOutcomeLeadsWithTheContractAndTheArithmetic() {
    let names = ["Connor", "Hazel", "Otto", "Rue"]
    // Made: you bid 4 and took 6, so 2 becomes 8; the defenders took 3, so 5 becomes 8.
    let made = HandOutcome(bidderTeam: 0, bid: 4, isNineAndOut: false, points: [6, 3], gameValues: [30, 20],
                           gameTeam: 0, fiveTeam: 0, jackTeam: 1, before: [2, 5], after: [8, 8], names: names)
    #expect(made.headline == "Bid made")
    #expect(made.bidderLine == "Connor + Otto bid 4 · captured 6 · score 2 → 8")
    #expect(made.defenderLine == "Hazel + Rue captured 3 · score 5 → 8")
    // Game is named on every hand, won or tied, because that is the rule this table argues about.
    #expect(made.notes == ["Game 30–20: Connor + Otto took the point."])
    // Set: they bid 5 and took 3, so they lose the 5; you add your 6 as defenders.
    let set = HandOutcome(bidderTeam: 1, bid: 5, isNineAndOut: false, points: [6, 3], gameValues: [30, 20],
                          gameTeam: 0, fiveTeam: 0, jackTeam: 0, before: [4, 10], after: [10, 5], names: names)
    #expect(set.headline == "Bid not made")
    #expect(set.bidderLine == "Hazel + Rue bid 5 · captured 3 · score 10 → 5")
    #expect(set.defenderLine == "Connor + Otto captured 6 · score 4 → 10")
    #expect(set.notes == ["Game 30–20: Connor + Otto took the point."])
}

@Test func handOutcomeExplainsTheEdgeCases() {
    let names = ["Connor", "Hazel", "Otto", "Rue"]
    // A Game tie, the Five and Jack out of play, and both teams crossing 25 on the same hand.
    let tie = HandOutcome(bidderTeam: 0, bid: 3, isNineAndOut: false, points: [3, 1], gameValues: [14, 14],
                          gameTeam: 0, fiveTeam: nil, jackTeam: nil, before: [23, 24], after: [26, 25], names: names)
    #expect(tie.notes == [
        "Game tied 14–14: the tie goes to the bidding team, Connor + Otto.",
        "The trump Five was not dealt, so its 5 points were out of play.",
        "The trump Jack was not dealt, so its point was out of play.",
        "Both teams reached 25: the bidding team wins the match.",
    ])
    // Nine and out, made and failed: the scores do not move, the match simply ends.
    let won = HandOutcome(bidderTeam: 1, bid: 9, isNineAndOut: true, points: [0, 9], gameValues: [0, 40],
                          gameTeam: 1, fiveTeam: 1, jackTeam: 1, before: [10, 12], after: [10, 12], names: names)
    #expect(won.headline == "9 and out made")
    #expect(won.bidderLine == "Hazel + Rue bid 9 and out · captured all 9 · match won")
    #expect(won.defenderLine == "Connor + Otto captured 0 · scores unchanged")
    let lost = HandOutcome(bidderTeam: 0, bid: 9, isNineAndOut: true, points: [8, 1], gameValues: [40, 4],
                           gameTeam: 0, fiveTeam: 0, jackTeam: 0, before: [10, 12], after: [10, 12], names: names)
    #expect(lost.headline == "9 and out failed")
    #expect(lost.bidderLine == "Connor + Otto bid 9 and out · captured 8 of 9 · match lost")
}

@MainActor @Test func lastHandOutcomeIsBuiltFromTheMatchHistory() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(model.lastHandOutcome == nil)
    try finishMatch(model)
    let outcome = try #require(model.lastHandOutcome)
    let last = try #require(model.match.history.last)
    #expect(outcome.headline == (last.contractMade ? (last.isNineAndOut ? "9 and out made" : "Bid made")
                                    : (last.isNineAndOut ? "9 and out failed" : "Bid not made")))
    let before = model.match.history.count > 1 ? model.match.history[model.match.history.count - 2].scores : [0, 0]
    #expect(outcome.bidderLine.contains("score \(before[last.bidder % 2]) → \(last.scores[last.bidder % 2])") || last.isNineAndOut)
}

@Test func oneFeedbackCuePerActionWithTheOutcomeThatMattersMost() {
    // A single tap can play a card, take a trick, end the hand and win the match at once; only one cue plays.
    #expect(TableFeedback.cue(action: .play, trickWinner: nil, handEnded: false, matchWinner: nil) == .play)
    #expect(TableFeedback.cue(action: .call, trickWinner: nil, handEnded: false, matchWinner: nil) == .call)
    #expect(TableFeedback.cue(action: .play, trickWinner: 0, handEnded: false, matchWinner: nil) == .trickWon)
    #expect(TableFeedback.cue(action: nil, trickWinner: 1, handEnded: false, matchWinner: nil) == .trickLost)
    #expect(TableFeedback.cue(action: .play, trickWinner: 2, handEnded: true, matchWinner: nil) == .handEnded)
    #expect(TableFeedback.cue(action: .play, trickWinner: 0, handEnded: true, matchWinner: 0) == .matchWon)
    #expect(TableFeedback.cue(action: .play, trickWinner: 1, handEnded: true, matchWinner: 1) == .matchLost)
    #expect(TableFeedback.cue(action: nil, trickWinner: nil, handEnded: false, matchWinner: nil) == nil)
}

@MainActor @Test func restoringALongReplayIsFastEnoughToNeedNoLoadingState() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    try finishMatch(model)
    // A finished match is at least two full hands of bids, trump and plays; the deck is shuffled, so the
    // exact length varies and a short match must not fail the timing check it exists for.
    #expect(model.match.actionCount >= 58)
    try MatchSave.write(model.match, to: url)
    let clock = ContinuousClock()
    let elapsed = try clock.measure { _ = try MatchSave.read(from: url) }
    // A whole match replays through the rules well inside the 300 ms the roadmap sets for showing a spinner.
    #expect(elapsed < .milliseconds(300), "restore took \(elapsed)")
}

@MainActor @Test func corruptGameIsSetAsideAndTheFreshGameSaysSo() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let game = directory.appendingPathComponent("game.json")
    try Data("not a game".utf8).write(to: game)
    let model = GameModel.loadDefault(in: directory)
    #expect(model.match.actionCount == 0)
    #expect(model.errorMessage?.contains("kept as game-corrupt.json") == true)
    #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("game-corrupt.json").path))
    #expect(try String(contentsOf: directory.appendingPathComponent("game-corrupt.json"), encoding: .utf8) == "not a game")
    #expect(!FileManager.default.fileExists(atPath: game.path))
}

@MainActor @Test func resumeContextDescribesTheSavedMatch() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(model.resumeContext == nil)   // nothing has happened yet
    model.send(.bid(nil))
    #expect(model.resumeContext == "Hand 1 · Your team 0, their team 0 · bidding")
    try finishMatch(model)
    #expect(model.resumeContext == nil)   // a finished match is not something to resume
}

@MainActor @Test func trumpPreviewCountsWhatEachSuitKeepsAndDraws() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    #expect(model.trumpPreview(for: .hearts) == nil)   // only while you are choosing trump
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    #expect(model.match.hand.phase == .choosingTrump && model.isHumanTurn)
    for suit in Suit.allCases {
        let held = model.humanCards.filter { $0.suit == suit }.count
        #expect(model.trumpPreview(for: suit) == "keep \(held) · draw \(6 - held)")
    }
    // The previews are honest: choosing a suit discards exactly what the preview said.
    let suit = try #require(Suit.allCases.max { a, b in model.humanCards.filter { $0.suit == a }.count < model.humanCards.filter { $0.suit == b }.count })
    let kept = model.humanCards.filter { $0.suit == suit }.count
    model.send(.chooseTrump(suit))
    #expect(try #require(model.notice).contains(kept == 6 ? "You none" : "You \(6 - kept)"))
}

@Test func rootRoutesSignedInPlayersWhoSkippedTheIntroBackToIt() {
    var settings = Settings(playerName: "Connor")
    #expect(RootView.initialScreen(for: settings, matchInProgress: false) == .intro)   // signed in, never saw the intro or rules
    settings.hasSeenRules = true
    #expect(RootView.initialScreen(for: settings, matchInProgress: false) == .menu)
    #expect(RootView.initialScreen(for: Settings(), matchInProgress: false) == .login)
}

@Test func signingInKeepsAMatchAnExistingInstallLeftInProgress() {
    // An older install with a saved match reaches the main menu, not a silent new deal.
    #expect(RootView.destinationAfterSignIn(matchInProgress: true, hasSeenRules: true) == .menu)
    #expect(RootView.destinationAfterSignIn(matchInProgress: true, hasSeenRules: false) == .menu)
    #expect(RootView.destinationAfterSignIn(matchInProgress: false, hasSeenRules: false) == .intro)
    #expect(RootView.destinationAfterSignIn(matchInProgress: false, hasSeenRules: true) == .table)
}

@Test func settingsToleratesValuesItDoesNotRecogniseAndMigratesOnlyPreCastFiles() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    // A portrait case from a newer build must not sign the player out.
    try Data(#"{"playerName":"Connor","playerPortrait":{"skin":"violet","hair":"bob","hairColor":"silver","feature":"none","hat":"none","shirt":"plum"},"playSpeed":"warp","difficulty":"brutal"}"#.utf8).write(to: url)
    let tolerant = try SettingsStore.read(from: url)
    #expect(tolerant.playerName == "Connor" && tolerant.hasSignedIn)
    #expect(tolerant.playerPortrait == Cast.defaultPlayerPortrait && tolerant.playSpeed == .relaxed && tolerant.difficulty == .standard)
    // A file written after sign-in keeps a deliberately typed "West"; only pre-cast files migrate.
    try Data(#"{"playerName":"Connor","seatNames":["Connor","West","Otto","Rue"]}"#.utf8).write(to: url)
    #expect(try SettingsStore.read(from: url).seatNames == ["Connor", "West", "Otto", "Rue"])
    try Data(#"{"seatNames":["You","West","Partner","East"]}"#.utf8).write(to: url)
    #expect(try SettingsStore.read(from: url).seatNames == ["You", "Marcus", "Meg", "Monica"])
    // One place writes the player's name, with one trim rule.
    var settings = Settings()
    settings.setPlayerName("  Mum ")
    #expect(settings.playerName == "Mum" && settings.seatNames[0] == "Mum")
    settings.setPlayerName("   ")
    #expect(settings.playerName == "Mum" && settings.seatNames[0] == "Mum")
}

@MainActor @Test func corruptSettingsAreSetAsideAndReported() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data("{not json".utf8).write(to: directory.appendingPathComponent("settings.json"))
    let model = GameModel.loadDefault(in: directory)
    #expect(!model.settings.hasSignedIn)
    #expect(model.errorMessage?.contains("settings-corrupt.json") == true)
    #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("settings-corrupt.json").path))
}

@MainActor @Test func feedbackSnapshotOfARestoredMatchProducesNoCue() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    try finishMatch(model)
    model.newGame()
    // Play into the second hand so history and tricks are non-zero, as a restored match would be.
    for _ in 0..<60 where model.match.hand.completedTricks.count < 2 {
        if model.isHumanTurn {
            switch model.match.hand.phase {
            case .bidding: model.send(.bid(model.allows(.bid(3)) ? 3 : nil))
            case .choosingTrump: model.send(.chooseTrump(model.humanCards[0].suit))
            case .playing: model.send(.play(try #require(model.match.hand.legalMoves(seat: 0).first)))
            default: break
            }
        } else { model.stepComputer() }
    }
    let restored = TableFeedback.Snapshot(model)
    #expect(TableFeedback.cue(from: restored, to: TableFeedback.Snapshot(model)) == nil)
    // The next human play is a play, not a phantom hand end.
    while !model.isHumanTurn || model.match.hand.phase != .playing { model.stepComputer() }
    let before = TableFeedback.Snapshot(model)
    model.send(.play(try #require(model.match.hand.legalMoves(seat: 0).first)))
    let cue = TableFeedback.cue(from: before, to: TableFeedback.Snapshot(model))
    #expect(cue == .play || cue == .trickWon || cue == .trickLost)
}

@Test func seatMoodsFollowPublicEventsOnly() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    var match = try Match(deck: deck, dealer: 3)
    // Fresh hand: seat 0 is to bid, so seat 0 thinks and the others are neutral.
    #expect(SeatMood.expression(for: 0, in: match) == .thinking)
    #expect(SeatMood.expression(for: 1, in: match) == .neutral)
    try match.bid(seat: 0, amount: 9)
    #expect(SeatMood.expression(for: 1, in: match) == .thinking)
    for seat in 1...3 { try match.bid(seat: seat, amount: nil) }
    // Hearts, so the first trick carries no five of trump: that trick gets the bigger faces (N36).
    try match.chooseTrump(seat: 0, suit: .hearts)
    // Play one trick out; the winning team is pleased and the other rueful until the next lead.
    for _ in 0..<4 {
        let seat = try #require(match.hand.nextSeat)
        try match.play(seat: seat, card: try #require(match.hand.legalMoves(seat: seat).first))
    }
    let winner = try #require(match.hand.completedTricks.last?.winner)
    for seat in 0..<4 where seat != match.hand.nextSeat {
        #expect(SeatMood.expression(for: seat, in: match) == (seat % 2 == winner % 2 ? .pleased : .rueful))
    }
    #expect(SeatMood.expression(for: try #require(match.hand.nextSeat), in: match) == .thinking)
    // Once the next trick starts, the reaction is over.
    let leader = try #require(match.hand.nextSeat)
    try match.play(seat: leader, card: try #require(match.hand.legalMoves(seat: leader).first))
    for seat in 0..<4 where seat != match.hand.nextSeat { #expect(SeatMood.expression(for: seat, in: match) == .neutral) }
    // The verdict on a finished match is the loudest expression of all.
    #expect(SeatMood.expression(for: 1, in: match, matchWinner: 1) == .triumphant)
    #expect(SeatMood.expression(for: 2, in: match, matchWinner: 1) == .dismayed)
}

@Test func tossedCardsLandDifferentlyButStayPut() {
    // The same card in the same trick of the same hand always lands the same way, so a re-render never nudges it.
    let ace = Card(.spades, .ace), five = Card(.hearts, .five)
    let pose = CardToss.pose(for: ace, hand: 3, trick: 2)
    #expect(pose == CardToss.pose(for: ace, hand: 3, trick: 2))
    // Different cards, or the same card in another hand, land differently.
    #expect(pose != CardToss.pose(for: five, hand: 3, trick: 2))
    #expect(pose != CardToss.pose(for: ace, hand: 4, trick: 2))
    // Every pose stays within a hand's-throw of the seat's spot and never turns a card past readable.
    for hand in 1...12 {
        for trick in 0...5 {
            for suit in Suit.allCases {
                for rank in Rank.allCases {
                    let p = CardToss.pose(for: Card(suit, rank), hand: hand, trick: trick)
                    #expect(abs(p.rotation) <= Theme.Table.tossRotationDegrees)
                    #expect(abs(p.offset.width) <= Theme.Table.tossDrift && abs(p.offset.height) <= Theme.Table.tossDrift)
                }
            }
        }
    }
    // The spread is real: over a hand's worth of cards the rotations are not all on one side.
    let rotations = Rank.allCases.map { CardToss.pose(for: Card(.clubs, $0), hand: 1, trick: 0).rotation }
    #expect(rotations.contains { $0 > 2 } && rotations.contains { $0 < -2 })
}

@MainActor @Test func statusSaysWhichSuitYouMustFollow() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    #expect(model.suitToFollow == nil)   // nothing led yet
    model.send(.bid(nil))
    for _ in 0..<40 where model.suitToFollow == nil {
        if model.isHumanTurn {
            switch model.match.hand.phase {
            case .choosingTrump: model.send(.chooseTrump(model.humanCards[0].suit))
            case .playing: model.send(.play(try #require(model.match.hand.legalMoves(seat: 0).first)))
            default: model.send(.bid(nil))
            }
        } else { model.stepComputer() }
    }
    let led = try #require(model.suitToFollow)
    #expect(model.match.hand.currentTrick.first?.card.suit == led)
    #expect(model.humanCards.contains { $0.suit == led })
    // Only your own turn, and only while you hold the led suit.
    #expect(model.isHumanTurn)
    #expect(model.match.hand.legalMoves(seat: 0).allSatisfy { $0.suit == led })
}

@Test func discardsFlyToThePileOnTheLeft() {
    // Discards head for the top-left corner of the table, every one to the same height.
    for index in 0..<6 {
        let discard = HandFanView.discardTarget(index: index, count: 6, width: 360)
        #expect(discard.height < 0 && discard.height == HandFanView.discardTarget(index: 0, count: 6, width: 360).height)
    }
    // The leftmost card barely moves sideways; the rightmost crosses most of the table.
    #expect(HandFanView.discardTarget(index: 0, count: 6, width: 360).width > -40)
    #expect(HandFanView.discardTarget(index: 5, count: 6, width: 360).width < -300)
}

@Test func dealerDrawPicksTheHighestCardWithSuitsBreakingTies() {
    // Seats 0 to 3 draw the first four cards; the highest rank deals, and equal ranks go by suit.
    let draw = DealerDraw.draw(from: [Card(.hearts, .nine), Card(.spades, .king), Card(.clubs, .king), Card(.diamonds, .two)] + [])
    #expect(draw.cards.count == 4 && draw.dealer == 1)   // king of spades beats king of clubs
    #expect(DealerDraw.draw(from: [Card(.clubs, .ace), Card(.spades, .king), Card(.hearts, .queen), Card(.diamonds, .jack)]).dealer == 0)
    #expect(DealerDraw.draw(from: [Card(.clubs, .five), Card(.diamonds, .five), Card(.hearts, .five), Card(.spades, .five)]).dealer == 3)
    #expect(DealerDraw.ranking(Card(.spades, .two)) > DealerDraw.ranking(Card(.clubs, .two)))
    #expect(DealerDraw.ranking(Card(.clubs, .three)) > DealerDraw.ranking(Card(.spades, .two)))
}

@MainActor @Test func newGameDrawsForDealerAndTheMatchUsesIt() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(model.dealerDraw == nil)
    model.newGame()
    let draw = try #require(model.dealerDraw)
    #expect(model.match.hand.auction.dealer == draw.dealer)
    #expect(Set(draw.cards).count == 4)
    // The draw is a picture of how the deal was decided; the first action puts it away.
    #expect(model.match.actionCount == 0)
    model.dismissDealerDraw()
    #expect(model.dealerDraw == nil)
    model.newGame()
    let seat = try #require(model.match.hand.nextSeat)
    if seat == 0 { model.send(.bid(nil)) } else { model.stepComputer() }
    #expect(model.dealerDraw == nil)
}

@Test func theRulesSayHowTheFirstDealerIsChosen() {
    #expect(RulesText.sections[0].paragraphs.count == 2)
    #expect(RulesText.sections[0].paragraphs[1].contains("highest deals"))
}

@Test func rulesFiguresMatchTheEngine() throws {
    // The scoring tiles add up to the nine points a hand can hold, and the Game ledger quotes the engine's values.
    #expect(RulesFigures.pointTiles.map(\.points).reduce(0, +) == 9)
    #expect(RulesFigures.pointTiles.map(\.name) == ["High", "Low", "Jack", "Five", "Game"])
    for entry in RulesFigures.gameValues { #expect(entry.value == entry.rank.gameValue) }
    #expect(RulesFigures.gameValues.map(\.rank) == [.ten, .ace, .king, .queen, .jack])
    // The two example tricks are judged by the real rule, not drawn by hand.
    #expect(try trickWinner(RulesFigures.followedTrick, trump: RulesFigures.trump) == RulesFigures.followedWinner)
    #expect(try trickWinner(RulesFigures.trumpedTrick, trump: RulesFigures.trump) == RulesFigures.trumpedWinner)
    #expect(RulesFigures.followedWinner != RulesFigures.trumpedWinner)
    // The ladder and the target quote the engine's named house numbers, not literals of their own.
    #expect(RulesFigures.bidLadder == Array(HouseRules.bidRange))
    #expect(RulesFigures.matchTarget == HouseRules.matchTarget)
    #expect(RulesFigures.nineAndOutPoints == HouseRules.handPoints)
    // The captions are built from the drawn cards, so they can never disagree with the figure.
    #expect(RulesFigures.caption(trumped: false).contains("king of hearts"))
    #expect(RulesFigures.caption(trumped: false).contains("two of clubs"))
    #expect(RulesFigures.caption(trumped: true).contains("four of spades"))
}

@Test func rulesChaptersMatchTheRuleSectionsByTitle() {
    // Every rule section has a chapter of the same title, in order; the last chapter is the screen notes.
    let chapters = RulesView.Chapter.allCases
    #expect(chapters.dropLast().map(\.title) == RulesText.sections.map(\.title))
    for chapter in chapters.dropLast() {
        #expect(chapter.paragraphs == RulesText.sections.first { $0.title == chapter.title }?.paragraphs)
    }
    #expect(chapters.last?.paragraphs == RulesText.readingTheTable)
    #expect(Set(chapters.map(\.numeral)).count == chapters.count)
}

@Test func houseRuleNumbersAreTheOnesTheEngineEnforces() throws {
    // settle() and the auction use the named constants; a change there must show here.
    #expect(HouseRules.matchTarget == 25 && HouseRules.bidRange == 2...9 && HouseRules.handPoints == 9)
    let reached = try settle(scores: [HouseRules.matchTarget - 1, 0], points: [HouseRules.bidRange.lowerBound, 0], bidder: 0, bid: .points(HouseRules.bidRange.lowerBound))
    #expect(reached.winner == 0)
    #expect(throws: RuleError.invalidBid) { try settle(scores: [0, 0], points: [1, 0], bidder: 0, bid: .points(HouseRules.bidRange.upperBound + 1)) }
}

@Test func ruleTrialsAreJudgedByTheEngine() throws {
    // Follow suit: hearts led, you hold hearts, spades are trump.
    var follow = RuleTrial.make(.followSuit)
    let hand = follow.offeredCards
    #expect(hand.count == 6 && hand.filter { $0.suit == .hearts }.count == 2 && hand.filter { $0.suit == .spades }.count == 2)
    #expect(follow.match.hand.currentTrick.first?.card.suit == .hearts && follow.match.hand.trump == .spades)
    let offSuit = try #require(hand.first { $0.suit == .clubs })
    let trump = try #require(hand.first { $0.suit == .spades })
    let heart = try #require(hand.first { $0.suit == .hearts })
    #expect(follow.attempt(.play(offSuit)) == .refused("Follow hearts; you still have hearts."))
    #expect(follow.attempt(.play(trump)) == .refused("Follow hearts; you still have hearts."))
    guard case let .accepted(text) = follow.attempt(.play(heart)) else { Issue.record("a heart is legal"); return }
    #expect(text.contains("the hand with the"))
    // Refusals never moved the position; an acceptance plays the trick out; reset brings it back.
    #expect(follow.match.hand.completedTricks.count == 1)
    follow.reset()
    #expect(follow.match.hand.completedTricks.isEmpty && follow.match.hand.currentTrick.count == 3)

    // The dealer may match: Hazel bid 3, you are dealer.
    var dealer = RuleTrial.make(.dealerMatch)
    #expect(dealer.match.hand.auction.highestBid == 3 && dealer.match.hand.nextSeat == 0)
    #expect(dealer.offeredActions == [.bid(nil), .bid(2), .bid(3), .bid(4)])
    if case .refused = dealer.attempt(.bid(2)) {} else { Issue.record("2 cannot beat 3") }
    guard case let .accepted(matched) = dealer.attempt(.bid(3)) else { Issue.record("the dealer may match"); return }
    #expect(matched.contains("match"))
    dealer.reset()
    guard case let .accepted(passed) = dealer.attempt(.bid(nil)) else { Issue.record("passing is legal"); return }
    #expect(passed.contains("Marcus"))

    // 9 and out below zero: a failed 9 last hand left you at -9.
    var nine = RuleTrial.make(.nineAndOutBelowZero)
    #expect(nine.match.scores[0] < 0 && nine.match.hand.nextSeat == 0)
    #expect(nine.attempt(.nineAndOut) == .refused(GameModel.message(for: RuleError.forbiddenNineAndOut)))
    if case .accepted = nine.attempt(.bid(2)) {} else { Issue.record("a normal bid is still allowed") }
}

@MainActor @Test func ruleTrialsLeaveTheOngoingMatchAndItsSaveAlone() throws {
    // A practice position is its own Match: entering, playing, resetting and leaving it must not touch
    // the live game, its replay log on disk, its scores or its history.
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), saveURL: url)
    model.send(.bid(nil))
    let before = (model.match.actionCount, model.match.scores, model.match.history.count, model.revision, try Data(contentsOf: url))
    for kind in RuleTrial.Kind.allCases {
        var trial = RuleTrial.make(kind)
        for card in trial.offeredCards { trial.attempt(.play(card)) }
        for action in trial.offeredActions { trial.attempt(action) }
        trial.reset()
    }
    #expect(model.match.actionCount == before.0 && model.match.scores == before.1 && model.match.history.count == before.2)
    #expect(model.revision == before.3)
    #expect(try Data(contentsOf: url) == before.4)
}

@Test func hintSplitsIntoARecommendationAndItsReason() {
    let parts = TableSurface.hintParts("Play the six of clubs: partner's queen of clubs holds the trick, so the most valuable card goes to it.")
    #expect(parts.recommendation == "Play the six of clubs")
    #expect(parts.detail == "Partner's queen of clubs holds the trick, so the most valuable card goes to it.")
    #expect(TableSurface.hintParts("Pass").recommendation == "Pass" && TableSurface.hintParts("Pass").detail.isEmpty)
}

@Test func deckThicknessFollowsTheStockWithoutShowingANumber() {
    #expect(DeckView.thickness(0) == 1 && DeckView.thickness(6) == 1)
    #expect(DeckView.thickness(7) == 2 && DeckView.thickness(18) == 3)
    #expect(DeckView.thickness(28) == 5 && DeckView.thickness(52) == 5)
}

@Test func trumpChoicesAlternateRedAndBlack() {
    let order = TableSurface.trumpOrder
    #expect(Set(order) == Set(Suit.allCases) && order.count == 4)
    for pair in zip(order, order.dropFirst()) { #expect(pair.0.isRed != pair.1.isRed) }
}

// MARK: Pass and play

/// Plays a whole pass-and-play match through the curtain: every turn is a Ready tap and then the hint's
/// action from the seat now holding the phone. Asking the computer to step must never move anything.
@MainActor @Test func passAndPlayNeverGeneratesAComputerMove() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), mode: .passAndPlay)
    var turns = 0
    while model.match.winner == nil, turns < 2_000 {
        guard let seat = model.match.hand.nextSeat else { model.nextHand(); continue }
        let before = model.match.actionCount
        model.stepComputer()
        #expect(model.match.actionCount == before, "a computer moved for seat \(seat)")
        // The same player keeps the phone when they act twice running (winning the bid then naming trump,
        // taking a trick then leading); otherwise the curtain is up and nothing of theirs shows yet.
        if model.revealedSeat != seat {
            #expect(model.curtainSeat == seat && !model.isHumanTurn && model.humanCards.isEmpty)
            model.ready()
        }
        #expect(model.isHumanTurn && model.curtainSeat == nil)
        let view = try PlayerView(match: model.match, seat: seat)
        model.send(try #require(ComputerPlayer.decide(view, difficulty: .standard)))
        #expect(model.match.actionCount == before + 1)
        turns += 1
    }
    #expect(model.match.winner != nil)
}

@MainActor @Test func passAndPlayShowsOnlyTheSeatThatPressedReady() throws {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3), mode: .passAndPlay)
    #expect(model.curtainSeat == 0 && model.humanCards.isEmpty)
    model.ready()
    #expect(Set(model.humanCards) == Set(model.match.hand.hands[0]))
    model.send(.bid(nil))
    // The phone passes: seat 0's cards are gone before seat 1 says Ready.
    #expect(model.curtainSeat == 1 && model.humanCards.isEmpty && !model.isHumanTurn)
    model.ready()
    #expect(Set(model.humanCards) == Set(model.match.hand.hands[1]))
    #expect(model.allows(.bid(nil)) && !model.canUndo)
}

@MainActor @Test func passAndPlayModeIsSavedWithTheGame() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = GameModel.loadDefault(in: directory)
    model.newGame(mode: .passAndPlay)
    model.dismissDealerDraw()
    model.ready()
    model.send(.bid(nil))
    let restored = GameModel.loadDefault(in: directory)
    #expect(restored.mode == .passAndPlay && restored.match.actionCount == 1)
    #expect(restored.curtainSeat == restored.match.hand.nextSeat && restored.humanCards.isEmpty)
    restored.newGame(mode: .solo)
    #expect(GameModel.loadDefault(in: directory).mode == .solo)
}

@MainActor @Test func playedCardsAreLargerAndEachShowsAnIndex() {
    // The pile is the heart of the table (T10). Since D112 the trick lies as cards do on a real table: the two side
    // cards clear each other, the partner's card and yours clear each other, and where a side card crosses the top
    // or bottom one it leaves that card's outer third, the one that carries a rank and suit, in the open.
    #expect(Theme.Card.pileWidth > 62)
    let width = Theme.Card.pileWidth, height = width * Theme.Card.ratio
    let margin = 2 * Theme.Table.tossDrift
    let own = TableSurface.pileOffset(for: 0), left = TableSurface.pileOffset(for: 1)
    let partner = TableSurface.pileOffset(for: 2), right = TableSurface.pileOffset(for: 3)
    #expect(right.width - left.width >= width + margin, "the side cards overlap")
    #expect(own.height - partner.height >= height, "the partner's card and yours overlap")
    for (card, name) in [(partner, "partner's"), (own, "your")] {
        // A side card is centred on the pile, so it reaches half a card toward this one; what lies beyond is clear.
        #expect(abs(card.height) >= height / 3, "the \(name) card shows less than a third")
    }
}

@Test func biddingHandSitsOnOneEvenBaseline() {
    // B01: in the auction the hand lies flat in one row, evenly spaced, never wider than the space it has.
    #expect(HandLayout.baselineStrip(count: 6, cardWidth: 58, available: 500) == 58 + HandLayout.baselineGap)
    let tight = HandLayout.baselineStrip(count: 6, cardWidth: 58, available: 345)
    #expect(5 * tight + 58 <= 345 && tight > 0)
}

@Test func discardNoticeSitsAboveYourTurnInPlay() {
    // The hand's fan leaves no room for another row, so in play the notice ("Discarded: …") takes no row of
    // its own: it floats above "Your turn", in the empty space the pile leaves, and reserves no height.
    #expect(TableSurface.lowerRows(inAuction: false) == [.controls, .status])
    #expect(TableSurface.commentaryFloats(inAuction: false))
    #expect(TableSurface.commentaryMinHeight(inAuction: false, humanTurn: true) == 0)
    #expect(TableSurface.commentaryMinHeight(inAuction: false, humanTurn: false) == 0)
    // The auction keeps its order: status, then the bid controls, then "You: call" under them.
    #expect(TableSurface.lowerRows(inAuction: true) == [.status, .controls, .commentary])
    #expect(!TableSurface.commentaryFloats(inAuction: true))
    #expect(TableSurface.commentaryMinHeight(inAuction: true, humanTurn: false) == 36)
}

@MainActor @Test func signingInAsAFamilyNameKeepsTheSeats() throws {
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    model.signIn(name: "Meg", portrait: Cast.playerChoices[0], difficulty: .standard)
    #expect(model.settings.playerName == "Meg")
    #expect(model.seatNames == ["Cheryl", "Marcus", "Meg", "Monica"])
    // A name nobody else has becomes the phone holder's seat in solo play; pass and play keeps the family.
    var settings = Settings()
    settings.setPlayerName("Mum")
    #expect(settings.seatNames == ["Mum", "Marcus", "Meg", "Monica"])
    let passed = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), mode: .passAndPlay, settings: settings)
    #expect(passed.seatNames == Settings.defaultSeatNames)
    // Typing on into a family name puts seat 0 back rather than leaving the half-typed name there.
    settings.setPlayerName("Me")
    settings.setPlayerName("Meg")
    #expect(settings.seatNames == Settings.defaultSeatNames)
}

@Test func oldCastSeatNamesBecomeTheFamilyOnLoad() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(#"{"playerName":"Connor","seatNames":["Connor","Hazel","Otto","Rue"]}"#.utf8).write(to: url)
    #expect(try SettingsStore.read(from: url).seatNames == ["Connor", "Marcus", "Meg", "Monica"])
    try Data(#"{"playerName":"Mum","seatNames":["Mum","Rue","Hazel","Otto"]}"#.utf8).write(to: url)
    #expect(try SettingsStore.read(from: url).seatNames == ["Mum", "Marcus", "Meg", "Monica"])
    // Names the player typed stay.
    try Data(#"{"playerName":"Mum","seatNames":["Mum","Hazel","Dad","Rue"]}"#.utf8).write(to: url)
    #expect(try SettingsStore.read(from: url).seatNames == ["Mum", "Hazel", "Dad", "Rue"])
}

@MainActor @Test func passAndPlayTurnsTheTableToThePhoneHolder() throws {
    // Solo: you are always at the bottom, West on the left, your partner across, East on the right.
    let solo = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect((0..<4).map(solo.seat(at:)) == [0, 1, 2, 3])
    // Pass and play: whoever holds the phone sits at the bottom, and play goes round to their left, so the
    // next seat sits on the left, their partner across and the seat before them on the right.
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), mode: .passAndPlay)
    var seen = Set<Int>()
    for _ in 0..<12 {
        let seat = try #require(model.match.hand.nextSeat)
        // The table is already turned for the next holder while the curtain is up.
        #expect(model.curtainSeat == nil || model.seat(at: 0) == seat)
        model.ready()
        #expect((0..<4).map(model.seat(at:)) == (0..<4).map { (seat + $0) % 4 })
        #expect((0..<4).allSatisfy { model.place(of: model.seat(at: $0)) == $0 })
        #expect(model.seatSummary(for: (seat + 2) % 4).contains("Partner"))
        seen.insert(seat)
        let view = try PlayerView(match: model.match, seat: seat)
        model.send(try #require(ComputerPlayer.decide(view, difficulty: .standard)))
    }
    #expect(seen == [0, 1, 2, 3])
}

@MainActor @Test func passAndPlayMatchesStayOutOfStatistics() throws {
    // Statistics are the phone owner's solo record: a pass-and-play match leaves them and the history file alone.
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), mode: .passAndPlay, historyURL: url)
    for _ in 0..<2_000 where model.match.winner == nil {
        guard model.match.hand.nextSeat != nil else { model.nextHand(); continue }
        model.ready()
        let view = try PlayerView(match: model.match, seat: try #require(model.viewerSeat))
        model.send(try #require(ComputerPlayer.decide(view, difficulty: .standard)))
    }
    #expect(model.match.winner != nil)
    #expect(model.records.isEmpty && model.finalPerformance == nil && model.statistics == Statistics([]))
    #expect(!FileManager.default.fileExists(atPath: url.path))
    // A pass-and-play match restored after it was won stays out too.
    #expect(GameModel(match: model.match, mode: .passAndPlay).finalPerformance == nil)
    // The next solo match counts as before.
    model.newGame(mode: .solo)
    try finishMatch(model)
    #expect(model.records.count == 1 && model.finalPerformance != nil)
}

@MainActor @Test func passAndPlayNamesTeamsInsteadOfYou() throws {
    // Solo speaks to you; pass and play has no single "you", so the score bar leads with the phone holder's
    // team, and the menu line and the match's winner are named.
    let solo = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3))
    #expect(solo.ourTeam == 0 && solo.teamNames(1) == "Marcus + Monica")
    let model = GameModel(match: try Match(deck: GameModel.deck(), dealer: 3), mode: .passAndPlay)
    model.ready()
    model.send(.bid(nil))
    #expect(model.ourTeam == 1)   // seat 1 is about to take the phone
    model.ready()
    #expect(model.ourTeam == 1)
    let context = try #require(model.resumeContext)
    #expect(!context.contains("Your team") && context.contains("Cheryl + Meg 0") && context.contains("Marcus + Monica 0"))
    solo.send(.bid(nil))
    #expect(try #require(solo.resumeContext).contains("Your team 0, their team 0"))
    #expect(model.winnerHeadline(0) == "Cheryl + Meg win the match" && model.winnerHeadline(1) == "Marcus + Monica win the match")
    #expect(solo.winnerHeadline(0) == "Your team wins the match" && solo.winnerHeadline(1) == "Marcus + Monica win the match")
    // The draw for dealer names seat 0 too.
    let draw = DealerDraw(cards: [Card(.spades, .ace), Card(.clubs, .two), Card(.clubs, .three), Card(.clubs, .four)], dealer: 0)
    #expect(draw.sentence(names: Settings.defaultSeatNames) == "You draw the ace of spades and deal.")
    #expect(draw.sentence(names: Settings.defaultSeatNames, you: false) == "Cheryl draws the ace of spades and deals.")
}

/// Bids 9 from seat 0, lets the computers pass and names hearts, so trump is set and play has begun.
@MainActor private func modelWithTrumpNamed() throws -> GameModel {
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    let model = GameModel(match: try Match(deck: deck, dealer: 3))
    model.send(.bid(9))
    for _ in 0..<3 { model.stepComputer() }
    model.send(.chooseTrump(.hearts))
    #expect(model.match.hand.trump == .hearts)
    return model
}

@MainActor @Test func trumpTallyAddsCapsAtThirteenTakesBackToZeroAndResetsNextHand() throws {
    let model = try modelWithTrumpNamed()
    #expect(model.trumpTally == 0)
    model.tallyTrump()
    model.tallyTrump()
    #expect(model.trumpTally == 2)
    for _ in 0..<20 { model.tallyTrump() }
    #expect(model.trumpTally == GameModel.trumpTallyCap && GameModel.trumpTallyCap == 13)
    model.untallyTrump()
    #expect(model.trumpTally == 12)
    for _ in 0..<20 { model.untallyTrump() }
    #expect(model.trumpTally == 0)
    // Strokes group in fives, the fifth crossing the four before it.
    #expect(TallyMarks.groups(0).isEmpty && TallyMarks.groups(4) == [4] && TallyMarks.groups(13) == [5, 5, 3])
    // The tally is the player's, not the game's: nothing in the match or its save changes.
    let actions = model.match.actionCount
    model.tallyTrump()
    #expect(model.match.actionCount == actions)
    try playOutHand(model)
    model.nextHand()
    #expect(model.trumpTally == 0)
}

@MainActor @Test func outOfTrumpBadgeTogglesAndResetsNextHand() throws {
    let model = try modelWithTrumpNamed()
    #expect(model.outOfTrump.isEmpty)
    model.toggleOutOfTrump(1)
    model.toggleOutOfTrump(2)
    #expect(model.outOfTrump == [1, 2])
    model.toggleOutOfTrump(1)
    #expect(model.outOfTrump == [2])
    try playOutHand(model)
    model.nextHand()
    #expect(model.outOfTrump.isEmpty)
    // Before trump is named there is nothing to be out of.
    model.toggleOutOfTrump(3)
    #expect(model.outOfTrump.isEmpty)
}

@Test func contractPlaqueShowsTheBidLargeAndNineAndOutAsNine() {
    let normal = ContractPlaque.Contract(bid: 5, isNineAndOut: false, bidder: "Cheryl", portrait: Settings().playerPortrait)
    #expect(normal.number == "5" && normal.qualifier == nil && normal.spoken == "Cheryl bid 5")
    let nine = ContractPlaque.Contract(bid: 9, isNineAndOut: true, bidder: "Otto", portrait: Settings().playerPortrait)
    #expect(nine.number == "9" && nine.qualifier == "and out" && nine.spoken == "Otto bid 9 and out")
}

@MainActor @Test func tableCornersSitOnLightTanWithDarkBrownInkAndSuitColouredTrump() {
    // The score pad's paper keeps the very light tan (D76), about RGB 0.91, 0.84, 0.70; the bid corner has no
    // fill at all (D94): its words are carved into the wood.
    let tan = Theme.Table.cornerFill.resolve(in: EnvironmentValues())
    #expect(abs(Double(tan.red) - 0.91) < 0.01 && abs(Double(tan.green) - 0.84) < 0.01 && abs(Double(tan.blue) - 0.70) < 0.01)
    #expect(ContractPlaque.numberInk == Carving.ink)
    // The trump glyph keeps its suit's colour.
    #expect(ContractPlaque.glyphColor(.hearts) == .suitRed && ContractPlaque.glyphColor(.diamonds) == .suitRed)
    #expect(ContractPlaque.glyphColor(.spades) == .black && ContractPlaque.glyphColor(.clubs) == .black)
}

@MainActor private func playOutHand(_ model: GameModel) throws {
    for _ in 0..<200 where model.match.hand.phase != .finished {
        if model.isHumanTurn {
            model.showHint()
            model.send(try #require(model.hint).action)
        } else {
            model.stepComputer()
        }
    }
    #expect(model.match.hand.phase == .finished)
}

/// Plays seeded Standard matches until a hand is dealt with team 1 down 10 or more and seat 1 about to bid.
private func matchWithTeamOneDownTen() throws -> Match {
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
    }
    let deck = Suit.allCases.flatMap { suit in Rank.allCases.map { Card(suit, $0) } }
    for seed in 1...200 {
        var random = Seeded(state: UInt64(seed))
        var match = try Match(deck: deck.shuffled(using: &random), dealer: 0)
        while match.winner == nil {
            if match.hand.phase == .finished {
                try match.startNextHand(deck: deck.shuffled(using: &random))
                if match.scores[0] - match.scores[1] >= 10, match.hand.nextSeat == 1 { return match }
                continue
            }
            let seat = try #require(match.hand.nextSeat)
            try match.apply(try #require(ComputerPlayer.decide(PlayerView(match: match, seat: seat))), seat: seat)
        }
    }
    throw MatchError.matchFinished
}

@MainActor @Test func aComputerTeamDownTenSaysItIsBiddingBolderOncePerHand() throws {
    let match = try matchWithTeamOneDownTen()
    let down = match.scores[0] - match.scores[1]
    let model = GameModel(match: match)
    #expect(model.boldNote(for: 1) == "Marcus and Monica are down \(down), bidding bolder.")
    #expect(model.boldNote(for: 0) == nil)   // the leading team, and a person
    #expect(model.boldNote(for: 2) == nil)
    model.stepComputer()
    #expect(model.boldNote == "Marcus and Monica are down \(down), bidding bolder.")
    model.clearBoldNote()
    model.stepComputer()   // seat 2, the leading side: nothing to say
    #expect(model.boldNote == nil)
    model.stepComputer()   // seat 3, same team as seat 1: already said this hand
    #expect(model.boldNote == nil)

    // Easy computers keep the frozen strategy, so they never bid bolder and the table never says so.
    let easy = GameModel(match: match, settings: { var s = Settings(); s.difficulty = .easy; return s }())
    #expect(easy.boldNote(for: 1) == nil)
    easy.stepComputer()
    #expect(easy.boldNote == nil)
}

@MainActor @Test func theBoldNoteNamesYouWhenYourPartnerIsTheComputerBiddingBolder() throws {
    let match = try matchWithTeamOneDownTen()
    // The same score seen from the other side: in solo you sit at seat 0 beside Connor at seat 2.
    let flipped = try PlayerView(match: match, seat: 0)
    #expect(!ComputerPlayer.isTrailingBadly(flipped))
    #expect(GameModel.boldNoteText(team: [0, 2], deficit: 11, names: Settings.defaultSeatNames, solo: true)
                == "You and Meg are down 11; Meg is bidding bolder.")
    #expect(GameModel.boldNoteText(team: [1, 3], deficit: 12, names: Settings.defaultSeatNames, solo: true)
                == "Marcus and Monica are down 12, bidding bolder.")
}

@Test func reviewBarSaysItIsTheLastTrick() {
    // Reopening the pile shows the last trick of the hand in play, not a finished hand (N42).
    #expect(TableSurface.reviewLabel == "Reviewing last trick")
}

@MainActor @Test func tableCornersMatchAndNearlyFillTheTopRowBesideThePartner() throws {
    // Two corners of one width either side of the partner's tile fill nearly all of the top row on the
    // verified widths (N51), and still fit it on the SE.
    for available in [370.0, 361.0] {
        let row = 2 * TableLayout.cornerWidth(available: available) + Theme.Table.seatTileWidth
        #expect(row <= available && row >= available * 0.95)
    }
    #expect(2 * TableLayout.cornerWidth(available: 343) + Theme.Table.seatTileWidth <= 343)
    // Big number (N52); the suit inside the bid box (N63) sits on one line with the word Trump since D95.
    #expect(Theme.Table.plaqueNumberSize >= 52 && Theme.Table.bidBoxSuitSize >= 40)
    #expect(Theme.Table.trumpLineSuitSize > Theme.Table.trumpWordSize)
    // The bid corner carries the bidder's own face (N52).
    let face = try #require(Cast.opponent(at: 1)?.portrait)
    let contract = ContractPlaque.Contract(bid: 4, isNineAndOut: false, bidder: "Marcus", portrait: face)
    #expect(contract.portrait == face)
}
