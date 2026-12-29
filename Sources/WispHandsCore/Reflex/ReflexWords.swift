import WispCore

/// Whether what the person asks for may go too fast to look each time, or is about something that will happen. Only then Claude hears of reflexes, and only then a
/// program of its may run. Too often costs some 600 tokens and nothing else, so it says yes easily, but not for a map or a forecast that Wisp opens by itself.
/// Nor for "how do I skip this?": whoever asks that wants to be shown.
public enum ReflexWords {
    /// - Parameter words: The person's own, without anything that Wisp puts in front of them.
    public static func mayNeed(_ words: String) -> Bool { anywhere.matches(AskedWords.plain(words)) && ReadyWay(for: words) == nil && !GuideWords.mayBeGuide(words) }

    /// Without accents, as `AskedWords` has them.
    private static let anywhere = WordPattern("\\b(?:\(english)|\(german)|\(french)|\(spanish))\\b|\(chinese)")

    private static let english = """
    play|playing|games?|levels?|rounds?|quiz|quizz?es|scores?|high ?scores?|beat|reaction|reflex(?:es)?|benchmark|aim trainer|(?:typing|speed|reaction|aim|memory) tests?|test(?: \\w+){0,3} for me|\
    fast|faster|fastest|quick|quicker|quickly|rapidly|as soon as|the (?:moment|second|instant|minute)(?! of)|when(?:ever)? (?:it|the|there|a|an|my|one|something|theres|its)|once (?:it|the|its|theres)|\
    (?:each|every|any) ?time|until|till|keep (?:\\w+ )?\\w+ing|keep an eye|wait (?:for|until|till)|watch (?:for|this|the|it|out)|monitor|tell me when|let me know|notify me|\
    skip|first (?:free|open|available)|gets? free|frees? up|opens? up|pop|catch|hit|tap|whack|dodge|repeat|\
    (?:click|press|type|pop|hit|tap|close|do|answer|solve) (?:on )?(?:all|every|each|them|these|those)|in order|one after (?:the other|another)|again and again|over and over
    """
    private static let german = """
    spiel(?:e|en|st)?|runden?|punkte|schnell(?:er|stens)?|so schnell|sobald|sofort wenn|immer wenn|jedes ?mal|jedesmal|wenn (?:es|der|die|das|ein|eine|er|sie)|bis|warte|\
    sag (?:mir )?bescheid|pass auf|behalte|uberspring(?:e|en)?|reaktionstest|alle|der reihe nach|nacheinander|wiederhole
    """
    private static let french = """
    joue(?:r|z)?|jeux?|partie|niveaux?|vite|rapidement|des que|chaque fois|a chaque fois|quand (?:il|elle|le|la|les|un|une|ca)|jusqua|jusqu a|attends|surveille|previens moi|dis moi quand|passe(?:r)? (?:l|la|le)|\
    clique(?:r)? (?:sur )?(?:tous|toutes|chaque)|dans l ?ordre|repete
    """
    private static let spanish = """
    juega|jugar|juego|partida|nivel(?:es)?|rapido|rapidamente|en cuanto|cada vez|cuando (?:el|la|los|las|un|una|se|sea|este|aparezca)|hasta|espera|vigila|avisame|dime cuando|salta(?:r)?|omite|\
    haz clic en (?:todos|todas|cada)|en orden|repite
    """
    private static let chinese = "玩|游戏|遊戲|关卡|快|一(?:有|出现|变)|每次|每当|直到|等(?:到|待|它|他)|一.{1,6}就|变(?:绿|红|成)|当.*时|告诉我|提醒我|跳过|按顺序|重复"
}
