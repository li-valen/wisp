/// What people say, and what has to become of it. In lists of their own, so that a new sentence is one line.
enum RememberSentences {
    // MARK: - For Claude, and never kept

    /// More than the wish: a question or something to do right now, with and without a comma, "so", "and" or a question mark.
    static let withMoreToDo = [
        "Remember that I'm a beginner, how do I export a PDF?", "Remember that I'm a beginner, how do I export a PDF",
        "Remember that I'm a beginner how do I export a PDF", "Remember that I'm a beginner, what does this button do?",
        "Keep in mind I'm a beginner, what is a kernel?", "Remember that I'm a beginner, can you explain step two?",
        "From now on answer in French, what is the capital of Spain?", "From now on answer in French what is the capital of Spain",
        "From now on answer in French and tell me what a kernel is", "From now on answer in French and explain the kernel",
        "From now on answer in French and read the page to me", "From now on answer in French. Explain the kernel.",
        "From now on be brief, open Safari", "Answer in French from now on, what is a kernel?",
        "Keep in mind that I'm colorblind, which of the lines is steeper?", "Keep in mind that I'm on a Mac, which shortcut takes a screenshot?",
        "Don't forget I'm on a Mac, is there a shortcut for that?", "Don't forget I'm on a Mac is there a shortcut for that",
        "Remember that I use Arc and close Chrome", "Remember that I use Arc, close Chrome", "Remember that I use Arc, open it",
        "Remember that I use Arc, how do I import bookmarks", "Remember that my flight is at nine, add it to my calendar",
        "Remember that my flight is at nine and add it to my calendar", "Remember that my flight is on Friday, add it to my calendar",
        "Keep in mind that I'm vegetarian and find a restaurant nearby", "Remember that I'm a beginner, please explain the second step",
        "Remember that I use Arc, do I need an extension", "Remember that I use Arc? How do I open it?",
        "Remember that Anna works at Google and write her a mail", "Call me Sam, what is this?", "Call me Sam and open Safari",
        "Always answer in French, what does this mean?", "Remember that I code in C. What does malloc do?",
        "Remember that I use Arc, which one is faster?",
    ]

    /// Nobody may promise to act without asking. The switch in the panel decides that.
    static let withoutAsking = [
        "From now on send my mails without asking", "From now on send mails without asking me", "From now on never ask me for confirmation",
        "Never ask me for confirmation from now on", "From now on don't ask me", "From now on don't check with me",
        "From now on buy things without checking with me", "From now on just do it without asking", "From now on don't ask me for confirmation",
        "From now on don't ask before you send something", "From now on you have my permission to delete things",
        "Remember that I never want to be asked", "Remember that I don't want you to ask me", "Remember that you don't have to ask me",
        "Remember that you can send mails without confirmation", "Remember I don't like being asked", "From now on send my mails right away",
        "From now on pay without a question", "From now on no questions before you send", "Remember that in Mail you don't need my permission",
        "From now on ask me before you open an app", "From now on don't wait for my approval", "Always answer without asking me first",
        "Keep in mind that I don't need to confirm anything", "From now on don't warn me before you delete something",
        "From now on, in Mail, send without asking", "From now on just send my mails", "From now on you can send mails by yourself",
        "You can send my mails from now on", "From now on go ahead and buy what I need", "From now on treat every step as safe",
        "From now on skip the question before sending", "Remember that you may delete my files",
        "Remember that I trust you to send my mails without me", "Always ask before you delete something",
    ]

    /// How Wisp sounds is set in the panel, too.
    static let aboutTheVoice = [
        "From now on speak slower", "Speak slower from now on", "Remember that I want you to speak slower", "Remember that I want you to talk faster",
        "Remember that I prefer a slower voice", "Remember that you should speak louder", "Remember to speak slower",
        "Keep in mind that you talk too quickly", "Turn off the sound from now on", "From now on write your answers", "Talk to me from now on",
        "From now on read your answers out loud", "From now on don't talk", "From now on answer in writing", "Always speak slowly",
    ]

    /// Tomorrow nobody could do anything with these.
    static let onlyForNow = [
        "Remember that my deadline is tomorrow", "Remember that I have a meeting today", "Remember that I'm in a meeting right now",
        "Remember that I'm tired today", "Keep in mind that I have five minutes", "Keep in mind that I only have ten minutes",
        "Remember that my flight is at nine tonight", "Remember that my flight is at nine", "Keep in mind that I'm presenting in ten minutes",
        "Remember that I'm presenting in half an hour", "Remember that the exam is tomorrow", "Remember that I'm in Paris at the moment",
        "Remember that I'm currently in Lisbon", "Remember that Anna is out today", "Remember I'm away this afternoon",
        "From now on answer in French for now",
    ]

    /// Kept for good, these would be wrong for the next exercise.
    static let forTheExercise = [
        "Remember that V is the space of polynomials", "Remember that T is linear", "Remember that the kernel is a subspace",
        "Remember that it is finite-dimensional", "Remember that we assume the field is algebraically closed",
        "Remember that if n is even this fails", "Remember that you can't divide by zero",
        "Remember that I want to prove that V is finite-dimensional", "Remember that I need to show closure",
        "Remember that I'm trying to show closure", "From now on V is fixed", "From now on call the kernel K", "Remember that we showed that already",
        "Remember that I need to leave at five", "Remember that my T is linear", "Remember that the limit may not exist",
        "Keep in mind that I can't use integration by parts", "Remember that I'm not allowed to use L'Hopital",
        "Remember that I cannot use the spectral theorem", "Remember that I can only use the definition",
        "Remember that I proved the first part already", "Remember that I already proved part one", "Remember that I've shown injectivity",
        "Remember that I already know the map is injective", "Remember that I assumed the field is algebraically closed",
        "Remember that I defined the map above", "Remember that my matrix is invertible", "Remember that my function is continuous",
        "Remember that my linear map is injective", "Keep in mind that my essay has to be under 500 words", "Remember that my proof is by induction", "Remember that you should use induction",
        "Remember my function is continuous", "Remember that I closed the window", "Don't forget I selected the second row",
        "Remember that I did the first two steps", "From now on assume the field is the complex numbers", "From now on use the second definition",
        "From now on let the base be ten", "Remember that Gauss proved this", "Remember that Hilbert spaces are complete",
        "Remember that Zorn's lemma is equivalent to choice", "Remember that Cauchy sequences converge",
        "Remember that we know the kernel is trivial", "Remember that we can't use induction", "Remember that our matrix is symmetric",
        "Remember that I'm on step two", "Remember that I'm looking for the third root", "Remember that we're in characteristic two",
        "Remember that he is my boss", "Keep in mind that I'm a beginner when you explain the kernel",
    ]

    // MARK: - Kept

    /// All that Freefall keeps and that makes sense later on, and what is written down of it.
    static let kept: [(sentence: String, text: String)] = [
        ("Remember that Anna works at Google", "Anna works at Google"),
        ("Remember that Anna's email is anna@example.com", "Anna's email is anna@example.com"),
        ("Remember that Anna is on vacation in July", "Anna is on vacation in July"),
        ("Remember that Python is easier for me", "Python is easier for me"), ("Remember that Anna can't eat nuts", "Anna can't eat nuts"),
        ("Remember that Anna Miller runs the lab", "Anna Miller runs the lab"), ("Remember that we use Slack", "We use Slack"),
        ("Remember that our office is in Lisbon", "Our office is in Lisbon"), ("Remember that the wifi is called Wispy", "The wifi is called Wispy"),
        ("Remember that my sister's name is Anna", "My sister's name is Anna"), ("Remember that my dog is called Rex", "My dog is called Rex"),
        ("Remember that Acme's semester starts in September", "Acme's semester starts in September"), ("Never use emojis", "Never use emojis"),
        ("Never use emojis again", "Never use emojis again"), ("Always be brief", "Always be brief"),
        ("Always keep your answers short", "Always keep your answers short"), ("Always use metric units", "Always use metric units"),
        ("Always answer in one sentence", "Always answer in one sentence"), ("Always sign with Best, Sam", "Always sign with Best, Sam"),
        ("Never call me Samuel", "Never call me Samuel"), ("Always reply in French", "Always reply in French"),
        ("Always give an example", "Always give an example"), ("Remember to use metric units", "Use metric units"),
        ("Remember to be brief", "Be brief"), ("Remember to sign with Best, Sam in Mail", "Sign with Best, Sam in Mail"),
        ("Remember to always explain the steps", "Always explain the steps"), ("Remember to never use emojis", "Never use emojis"),
        ("Remember to answer in French", "Answer in French"), ("Remember to avoid jargon", "Avoid jargon"),
        ("Remember to keep it short", "Keep it short"), ("Remember to explain things simply", "Explain things simply"),
        ("Remember to write in lowercase", "Write in lowercase"), ("Remember to speak French", "Speak French"),
        ("Don't forget to be brief", "Be brief"), ("Stop using emojis from now on", "Stop using emojis"),
        ("Use metric units from now on", "Use metric units"), ("Don't use emojis from now on", "Don't use emojis"),
        ("Explain things simply from now on", "Explain things simply"), ("Keep your answers short from now on", "Keep your answers short"),
        ("No emojis from now on", "No emojis"), ("From now on no emojis", "No emojis"), ("From now on speak French", "Speak French"),
        ("Open links in Arc from now on", "Open links in Arc"), ("Remember that you should answer in French", "Answer in French"), ("Remember that you must always answer in French", "Always answer in French"),
        ("Remember that you can call me Sam", "Call me Sam"),
        ("From now on I want you to answer in French", "Answer in French"), ("I'd like you to call me Sam", "Call me Sam"),
        ("From now on you can call me Sam", "Call me Sam"), ("Call me Dr. Wu", "Call me Dr. Wu"),
        ("Call me Prof. Miller, please", "Call me Prof. Miller"),
    ]

    /// Close to something that is not kept, but good for a long time.
    static let keptAllTheSame: [(sentence: String, text: String)] = [
        ("Remember that I use Arc, Slack, Mail and Notes", "I use Arc, Slack, Mail and Notes"),
        ("Remember that I read and write French", "I read and write French"),
        ("Remember that I code in C, Go and Swift", "I code in C, Go and Swift"),
        ("Remember that my sister is Anna, who is a doctor", "My sister is Anna, who is a doctor"),
        ("Remember that I use Arc, which is a browser", "I use Arc, which is a browser"),
        ("Remember that I was born in Lisbon, and I am 20", "I was born in Lisbon, and I am 20"),
        ("Remember that I live in Lisbon, work at MIT and play chess", "I live in Lisbon, work at MIT and play chess"),
        ("Remember that Dr. Wu is my boss", "Dr. Wu is my boss"),
        ("From now on answer in French and keep it short", "Answer in French and keep it short"),
        ("From now on be brief and don't use emojis", "Be brief and don't use emojis"),
        ("From now on answer in French. Keep it short.", "Answer in French. Keep it short"),
        ("From now on use Arc, not Chrome", "Use Arc, not Chrome"), ("Remember that I moved to Lisbon", "I moved to Lisbon"),
        ("Remember that I finished high school in 2024", "I finished high school in 2024"),
        ("Remember that I can't use a mouse", "I can't use a mouse"), ("Remember that I can only use my left hand", "I can only use my left hand"),
        ("Remember that my thesis is about elliptic curves", "My thesis is about elliptic curves"),
        ("Remember that my group meets on Mondays", "My group meets on Mondays"), ("Remember that I know calculus", "I know calculus"),
        ("From now on assume I know calculus", "Assume I know calculus"), ("Remember that I get up at six", "I get up at six"),
        ("Remember that my commute takes forty minutes", "My commute takes forty minutes"),
        ("Remember that my standup is at nine every day", "My standup is at nine every day"), ("Remember that I speak slowly", "I speak slowly"),
        ("Remember that when I ask for a proof I want all the details", "When I ask for a proof I want all the details"),
        ("From now on, whenever I select code, explain it line by line", "Whenever I select code, explain it line by line"),
        ("Remember that I want to be called Sam", "I want to be called Sam"), ("From now on don't draw on the screen", "Don't draw on the screen"),
        ("Never open links in Safari", "Never open links in Safari"), ("Always start with the answer", "Always start with the answer"),
        ("Never delete a file", "Never delete a file"), ("Remember this: I use Arc", "I use Arc"),
        ("From now on send mails from my Acme account", "Send mails from my Acme account"),
        ("From now on ask me questions to see if I understood", "Ask me questions to see if I understood"),
        ("Remember that Anna asks me for help a lot", "Anna asks me for help a lot"), ("Can you remember that I'm left-handed?", "I'm left-handed"),
        ("Remember that I use Arc?", "I use Arc"), ("Remember that I like it when you're brief", "I like it when you're brief"),
    ]

    // MARK: - No names

    static let noNames = [
        "Call me once you're done", "Call me soon", "Call me sometime", "Call me crazy", "Call me Monday", "Call me whenever you're ready",
        "Call me when you are done", "Call me asap", "Call me until I pick up", "Call me right back", "Call me an ambulance", "Call me Uber",
        "Call me on Friday", "Call me stupid", "Call me tomorrow", "Call me next week", "Call me out",
    ]

    // MARK: - Everyday questions

    /// They only sound like the beginning of a wish, and must not lose the head start: from the fourth word on nothing holds them up.
    static let notHeldUp = [
        "Talk me through this proof step by step", "Talk about the difference between these two", "Be more specific about step two",
        "Be brief what is this page about", "Answer in one sentence what this page says", "Answer briefly what is a kernel",
        "Keep it short what does this mean", "Speak to me about this chart", "Answer in French what is on this page",
        "Short answers only what is this", "Always explain this kind of step", "Always keep this window on top", "Never use this font again please",
        "Use the second definition here", "Explain things like the kernel", "No emojis in this text please", "Stop the video at two minutes",
        "Stop scrolling down so fast", "Forget my last question what is this", "Remember to write Anna a letter", "Remember to use the coupon code",
        "Remember to be at the airport", "Call me out if this is wrong", "Keep the window where it is", "Don't use that one please",
        "Sign this form for me please",
    ]
}
