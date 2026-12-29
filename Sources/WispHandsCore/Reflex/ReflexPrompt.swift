/// What Claude is told about reflexes, in the turns that may need one. Most of its time goes into thinking, so there is a ready line for nearly everything, and
/// it mostly only has to copy one.
public enum ReflexPrompt {
    public static func text(mark: StepMark = .ofThisLaunch) -> String {
        words.replacingOccurrences(of: StepMark.start + " ", with: mark.text + " ")
    }

    /// From Anthropic's page about prompting Claude Sonnet 5.6, "Reduce thinking".
    static let minimalThinking = """
    Use absolutely minimal thinking, however long or hard the request is. Go on instinct and reply immediately. Even one line of thinking is a noticeable delay. \
    The one exception is arithmetic that takes several steps: always work that out in your thinking, using only numbers. Your reply should still be complete.
    """

    // The tests carry out the lines below and win with them.
    private static let words = """
    You can't look each time here, it goes too fast. So write one line of JavaScript, and Wisp runs it on live pictures of the window, without asking you again. It is a step:
    @do reflex 60 "Hitting each target" each(640,312)
    60 is the most seconds, 300 at most, and the words tell the person what it does. Mostly one of these whole moves fits. They press Start or Continue \
    themselves, go on through every round and end when nothing comes any more, so one call is the whole program. Take it and write at once:
    each(640,312)  clicks things like the one at that pixel, as often as they come. A color will do: each("red")
    order()  clicks numbers in order, all of them at once, round after round
    repeat()  clicks what lights up, in the same order, round after round
    signal("green")  clicks the moment that color comes, again and again. signal() for whatever change comes
    recall()  keeps the number or word that is shown for a moment, types it with Return once it has gone, round after round
    tap("Skip")  waits for a button and clicks it, once. for(;;)tap("Yes") does that each time it comes
    For anything else there are these. Each waits until there is something, and for what the last click or key has changed, so no loop needs a pause:
    a button that will come: click(text("Skip"));return "Skipped."
    something that is free or new, whatever it looks like: click(change([200,240,900,500]))
    go by what is written there: go();for(s=new Set;;){w=read([500,240,600,80]);click(text(s.has(w)?"SEEN":"NEW"));s.add(w)}
    Places are pixels of the picture, areas [x,y,w,h]. go() clicks Start, Next, Continue or the like if it is there. see(look(640,312)) or see("red") is the \
    next such thing, all(look) those there now, lights() and numbers() lists in order, texts() the lines there now, read() the new text there as one string. see, text, change, lights, numbers, read \
    and the whole moves take an area at the end. A thing has x and y, its middle, w and h, one with text also text. click(thing, list or x,y), key("left"), type("word\\n"), pause(1).
    It ends by itself when nothing comes any more, when the time is up or when they stop it. return "words" says that and ends the task, without it you see new \
    pictures afterwards. If you can't tell how it will look once it runs, only click its start button and write this after the next picture. Not for buying, \
    sending, signing in, or proving that somebody is human.
    """
}
