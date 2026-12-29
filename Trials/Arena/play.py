"""Wisp's own reflexes play the pages in pages/, in a Chrome without a window and with a profile that is thrown away. Pictures and clicks go over its DevTools
connection, so neither the mouse nor the screen of this Mac is touched.

    swift build -c release -Xswiftc -enable-testing
    python3 play.py order            the program that fits, once
    python3 play.py all 3            each page three times
    python3 play.py order 1 "for(;;){go();click(numbers())}"

The pages are for people as well: open pages/index.html. ?seed=7 makes chance the same each time, ?framed puts a drawn browser around the page."""
import json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
PROGRAMS = {
    "embers": "each(756,636)", "green": 'signal("green")', "lanterns": "repeat()", "order": "order()", "number": "recall()",
    "lanes": "click(change([460,200,1012,750]))",
}
# What has to be true at the end.
RULES = {
    "embers": lambda page: page["missed"] == 0, "green": lambda page: page["early"] == 0, "lanterns": lambda page: page["won"],
    "order": lambda page: page["best"] == 40, "number": lambda page: page["won"], "lanes": lambda page: True,
}


def play(name, seed, program):
    """The log of one game: what the page says of it, and when each click went out."""
    with tempfile.TemporaryDirectory() as folder:
        log = os.path.join(folder, "log.json")
        lines = [f"look {folder}/seen.jpg {folder}/list.json", f'do reflex 180 "Trying it" {program}', "end", ""]
        arena = os.path.join(HERE, ".build/release/Arena")
        subprocess.run([arena, os.path.join(HERE, "pages"), f"{name}.html?framed&seed={seed}", log], input="\n".join(lines),
                       text=True, stdout=subprocess.DEVNULL, check=True, timeout=240)
        with open(log) as file:
            return json.load(file)


def show(name, seed, log):
    page, step = json.loads(log["result"]), log["steps"][0]
    won = bool(page.get("done")) and RULES[name](page)
    first, last = step.get("first"), step.get("last")
    time = f"{last - first:.2f} s from the first click to the last" if first and last else "no click"
    own = page.get("times") or page.get("waits") or []
    middle = f", in the middle {sorted(own)[len(own) // 2]:.0f} ms each" if own else ""
    print(f"{name} {seed}: {'won' if won else 'LOST'}, {time}{middle}, ended: {step['end']}", flush=True)
    return won


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in [*PROGRAMS, "all"]:
        sys.exit(__doc__)
    names = list(PROGRAMS) if sys.argv[1] == "all" else [sys.argv[1]]
    times = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    won = [show(name, seed, play(name, seed, sys.argv[3] if len(sys.argv) > 3 else PROGRAMS[name])) for seed in range(1, times + 1) for name in names]
    print(f"{sum(won)} of {len(won)} won")
    sys.exit(0 if all(won) else 1)


if __name__ == "__main__":
    main()
