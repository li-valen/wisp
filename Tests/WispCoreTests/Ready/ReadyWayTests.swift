import XCTest
@testable import WispCore

final class ReadyWayTests: XCTestCase {
    private func way(_ sentence: String) -> ReadyWay? { ReadyWay(for: sentence) }

    func testHowLongOrHowFarIsTheMap() {
        for (sentence, place) in [
            ("How long does it take to Springfield?", "Springfield"), ("how long does it take me to get to Springfield from where I'm at now", "Springfield"),
            ("How long to get to Springfield", "Springfield"), ("How long would it take to get to New Haven, Vermont", "New Haven, Vermont"),
            ("How far is Bergen from here?", "Bergen"), ("How far is it to the airport", "airport"), ("How far away is Bergen", "Bergen"), ("How long will the way to Bergen take", "Bergen"),
            ("Can you tell me how long it takes to get to Springfield", "Springfield"), ("Hey Wisp, how far is the train station please", "train station"),
            ("Directions to the science museum", "science museum"), ("Show me the way to the harbor", "harbor"), ("What's the fastest way to the airport", "airport"),
            ("How do I get to Tidewater Library", "Tidewater Library"), ("How do I get to the Natural History Museum", "Natural History Museum"), ("How far am I from Bergen", "Bergen"),
            ("How long does it take from here to Springfield", "Springfield"), ("how long does it take me from where I'm at right now to get to Springfield", "Springfield"), ("How far is it from my location to Bergen", "Bergen"),
            ("How long to Springfield if I leave now", "Springfield"),
        ] {
            XCTAssertEqual(way(sentence), ReadyWay(.route, place), sentence)
        }
    }

    func testTheWayToGetThereIsHeard() {
        for (sentence, mode) in [
            ("How long does it take to drive to Springfield", "driving"), ("How long is the walk to the harbor", "walking"), ("How do I get to the airport by train", "transit"),
            ("How long does it take to bike to Bergen", "bicycling"), ("How far is Bergen by car", "driving"), ("How long is the train ride to Porto", "transit"),
        ] { XCTAssertEqual(way(sentence)?.mode, mode, sentence) }
        XCTAssertEqual(way("How do I get to the airport by train")?.words, "airport")
        XCTAssertEqual(way("How long is the walk to the harbor")?.address(), "https://www.google.com/maps/dir/?api=1&destination=harbor&travelmode=walking")
    }

    func testTheWeatherNeedsNoPlace() {
        for (sentence, words) in [
            ("What's the weather?", "weather"), ("What's the weather going to be tomorrow", "weather tomorrow"), ("How's the weather looking", "weather"),
            ("What's the weather like in Bergen this weekend", "weather Bergen this weekend"), ("Will it rain", "weather"), ("Is it going to rain tonight?", "weather tonight"),
            ("Is it cold outside", "weather"), ("Do I need an umbrella tomorrow", "weather tomorrow"), ("Will it be sunny on Friday", "weather on Friday"),
            ("What's the forecast for tomorrow", "weather for tomorrow"), ("How cold is it outside", "weather"),
        ] { XCTAssertEqual(way(sentence), ReadyWay(.weather, words), sentence) }
    }

    func testWhatIsNearASearchAndAVideo() {
        for (sentence, expected) in [
            ("Any good Thai places near me", ReadyWay(.near, "good Thai places near me")), ("Where's the nearest pharmacy", ReadyWay(.near, "pharmacy near me")),
            ("Is there a pharmacy open near me right now", ReadyWay(.near, "pharmacy open now near me")), ("Find a bakery around here", ReadyWay(.near, "bakery near me")),
            ("Google the best ramen in Bergen", ReadyWay(.search, "the best ramen in Bergen")), ("Search the web for night trains", ReadyWay(.search, "night trains")),
            ("Look up night trains online", ReadyWay(.search, "night trains")),
            ("Show me a video about tying a tie", ReadyWay(.video, "tying a tie")), ("Search YouTube for tie knots", ReadyWay(.video, "tie knots")),
            ("Play whale songs on YouTube", ReadyWay(.video, "whale songs")),
        ] { XCTAssertEqual(way(sentence), expected, sentence) }
    }

    /// A wrong page is harmless, and all the same nobody wants it.
    func testEverythingThatCouldMeanSomethingElseIsForClaude() {
        for sentence in [
            "How long does it take to cook rice", "How long does it take to get to the next level", "How far is the deadline", "How far is the moon", "How do I get to the settings",
            "How do I get to System Settings", "How do I get to my downloads", "How long does it take me to get home", "How do I get home", "How far is it", "How long is the walk",
            "How long does it take", "How long to get to the end of this article", "What's the best way to learn piano", "What's the way to do this", "How do I get there",
            "How far is my next meeting", "How long is this video", "How long to get to work", "What's the fastest way to sort a list",
            "How far is Bergen and what's the weather there", "How far is Bergen? And is it raining there?",
            "Is it cold", "Is it nice", "Will it work", "What will it cost", "Should I take the job", "Do I need a visa", "What's the weather widget for", "Is it hot in here",
            "Google it", "Google this", "Google Maps", "Search for Anna", "Look up the word", "Search for running shoes on this site", "Find Anna's email", "Show me the video", "Where's the share button",
            "How far is London from Paris", "How far is Bergen from Oslo", "how far is the airport from the station", "How do I get to Springfield from Bergen", "How do I get to Bookmarks", "How do I get to Developer Mode", "How do I get to Incognito Mode",
            "How do I get to History", "How do I get to Applications", "How do I get to Extensions", "How do I get to Preferences", "How far away is Thanksgiving", "How far is Halloween",
            "Is there a typo around here", "Is there a mistake around here", "Is there a match near here",
            "Show me this video on YouTube", "Is there a file near here", "What's near the top", "Do they have tahini at the shop near me", "Who painted the Mona Lisa", "",
        ] { XCTAssertNil(way(sentence), "\(sentence) \(String(describing: way(sentence)))") }
    }

    /// It would stand in the browser's history and with Google before Claude has thought about it.
    func testARemarkThatEndsLikeASearchStaysHere() {
        for sentence in [
            "I think someone is following me around here", "I was robbed by someone near me", "I feel unsafe around here", "I'm pregnant and scared, any clinic near me", "I live near here", "Someone screamed nearby",
            "Nobody I know lives near me", "My ex was seen near here",
        ] { XCTAssertNil(way(sentence), sentence) }
        XCTAssertEqual(way("Cheap vegan food near me"), ReadyWay(.near, "Cheap vegan food near me"))
    }

    /// "How far is Bergen from here" can go on with "... by plane". What was said first is no longer enough then, and nothing was lost.
    func testASentenceThatGoesOnIsAnotherOne() {
        XCTAssertNotNil(way("How far is Bergen"))
        XCTAssertNil(way("How far is Bergen and"))
        XCTAssertNil(way("How long does it take to get to"))
        XCTAssertNil(way("How long does it take to get to the"))
    }

    // MARK: - Addresses

    func testTheAddressHoldsTheirWordsAndNothingElse() {
        XCTAssertEqual(ReadyWay(.route, "New Haven, Vermont").address(), "https://www.google.com/maps/dir/?api=1&destination=New+Haven%2C+Vermont")
        XCTAssertEqual(ReadyWay(.search, "a&b=c#d/é").address(), "https://www.google.com/search?q=a%26b%3Dc%23d%2F%C3%A9")
        for service in ReadyWay.Service.allCases { XCTAssertNotNil(ReadyWay(service, "x y").address().flatMap(URL.init), service.rawValue) }
    }

    func testAnotherServiceIsASetting() {
        let way = ReadyWay(.route, "the harbor", mode: "walking")
        XCTAssertEqual(way.address { $0 == .route ? "https://maps.example/?to={}" : nil }, "https://maps.example/?to=the+harbor")
        XCTAssertNil(way.address { _ in "off" })
        XCTAssertEqual(way.address { _ in "nonsense" }, way.address(), "Without a place for the words it is none")
        XCTAssertEqual(ReadyWay.Service.route.setting, "way.route")
    }

    func testClaudeIsToldTheVeryAddress() {
        let way = ReadyWay(.route, "Bergen"), note = way.note("https://maps.example/")
        XCTAssertTrue(note.contains("behind their window: https://maps.example/\n"))
        XCTAssertTrue(note.contains("choose their location"))
        XCTAssertFalse(ReadyWay(.weather, "weather").note("x").contains("choose their location"))
    }
}
