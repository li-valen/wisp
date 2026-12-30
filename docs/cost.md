# What Wisp costs

[Back to the README](../README.md)

Wisp is free, but the answers are not, unless the model runs on your Mac. The connection decides who
gets paid.

- [API key](#api-key)
- [Claude plan](#claude-plan)
- [Other models](#other-models)
- [The connection never changes by itself](#the-connection-never-changes-by-itself)
- [What makes a question cost more](#what-makes-a-question-cost-more)
- [Head start](#head-start)
- [The models](#the-models)
- [What an answer took](#what-an-answer-took)
- [What costs nothing](#what-costs-nothing)

## API key

Billed to your Claude Console organization, separately from any claude.ai plan. You buy credits in
the Console, under Billing. [Anthropic's price
list](https://platform.claude.com/docs/en/about-claude/pricing) has the price of each model.

Max, Ultra and Team plans include some monthly API credits that have to be claimed first. The
[current rules](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers) say
how.

## Claude plan

Only for your own personal use, see [Setting up Wisp](setup.md#claude-plan-only-for-yourself). Every
question counts toward your Claude plan's limits, the same ones your other Claude use draws on. If
you turned on paid extra usage for your account, it can still be charged.

## Other models

Billed by the provider that you chose, at its prices. A model on this Mac costs nothing but time.

The panel shows the tokens as far as the provider counts them, and with OpenRouter also what it took
off your credits. Wisp has no price list of its own, so it shows no price for the others. Some models
think before they answer. That is in the count, takes time, and Wisp cannot turn it off. When a
provider is too busy, no other model steps in.

## The connection never changes by itself

After your first question, only you change the connection. When the plan is signed out, at its limit
or failing, Wisp says so and stops there. It does not turn to a saved API key, because that would
bill a different account. The same goes for other models: Wisp never turns to one, or away from one, by
itself.

## What makes a question cost more

- **More displays.** Each question sends one picture per display, so a second monitor makes every
  question cost more.
- **Tasks.** While Wisp does something for you, it takes a new picture after each round of steps,
  and each of those costs about as much as a question.
- **Guides.** While Wisp guides you, some steps need a picture of one display, which costs about as
  much as a question. Steps that Claude has foreseen cost nothing.
- **Whole web pages.** A question that needs the whole web page costs more as well: an article of
  10,000 English words is about 15,000 tokens, and mostly a second request. That is about the most
  of one page, but Chinese, Japanese and other scripts can cost up to twice as much for the same
  room, and Claude may read up to six times for one answer.
- **Proofs.** A check of a proof sends a sharper picture of the screen with the pointer, which
  counts up to a bit more than twice as much.

With an API key, Wisp's own instructions, which are the same every time, are kept by Anthropic for
five minutes, so questions that come soon after each other cost a little less.

## Head start

With "Head start" on, some questions are sent twice, because you went on talking or the screen
changed after the first time. The one that was sent in vain costs as much as any other question.
Rest the pointer on "Head start" under More in the panel to see how often that happened and about
how many tokens it cost. When more than half of the early ones were wrong lately, Wisp stops trying
for a while. [Using Wisp](using-wisp.md#head-start) says what the head start is.

[Hands-free](using-wisp.md#hands-free), a question goes out as soon as it can be whole. If you go on
after that, it is asked once more with the rest, twice at most in one sentence, and each time costs
as much as any other question. Short commands cost nothing.

## The models

You can switch models in the panel:

- **Fast** is Claude Haiku 5.5, the quickest and cheapest. With an API key, it also answers when the
  model you chose is too busy after two tries, and says so. A task that Fast began stays with Fast.
  Your next question goes to the model you chose.
- **Brisk** is Claude Sonnet 5.5. With an API key it answers without thinking first. With the Claude
  plan it thinks as much as it likes.
- **Balanced** is Claude Sonnet 5.6, the default.
- **Deep** is Claude Opus 5.6, for harder questions. With an API key it has [a condition of its
  own](privacy.md#how-long-anthropic-keeps-it).

## What an answer took

Under the last answer, the panel says what it took: "3 looks, 21,000 tokens". These are Claude's own
counts, rounded, and a look is each time that Claude got the screens. Rest the pointer on the line
for the exact numbers, and for how much was kept from before, which costs less.

An answer that you stopped, and mostly also the last look of a task, ends before Claude says how
much it wrote, so there it is "at least". What an early question cost in vain is under "Head start".

## What costs nothing

[Short commands](tasks.md#short-commands) such as "scroll down", "open Notes", "volume 40" or "stop"
are done without Claude. So is bringing back a board, copying an answer, and saving a picture or a
video of a board.
