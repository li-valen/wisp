/// The code that Wisp runs in a page for Claude. The only other one is `PageEyes`, for a reflex. It is a part of the app and the same every time: what Claude asks goes in as data, see
/// `PageQuestion`. It only reads. It finds an element by its place or name, or writes the outline of the page, and leaves out what is no use or
/// is nobody's business: scripts, styles, long data, what was typed into fields, keys and tokens.
///
/// It runs in Safari beside the page's own code, which can replace any method. So it uses no JSON and few methods, and a page that wants to can
/// still notice that it is read, and hide or forge what is found there. But it must not learn what Claude is looking for: `ask.text` is only
/// ever compared, sign by sign, and never handed to a method. In Chromium the script runs in a world of its own.
enum PageScript {
    static let source = [opening, texts, secrets, cleaning, writing, finding, layout, answers].joined(separator: "\n")
    /// The answer of a page from another site than the one that was meant.
    static let otherPage = "this is another page"

    /// What it works with. Getters come straight from the prototypes, because a field called "id" hides form.id.
    static let opening = #"""
    (function (ask) {
      "use strict";
      // Only reads. In Safari it runs beside the page's own code, which may have replaced any method: so no JSON, no array or string
      // methods where it matters, and getters straight from the prototypes, because a field called "id" hides form.id.
      const getter = (type, name) => {
        const found = Object.getOwnPropertyDescriptor(type.prototype, name);
        return found && found.get ? node => found.get.call(node) : node => node[name];
      };
      const first = getter(Node, "firstChild"), next = getter(Node, "nextSibling"), up = getter(Node, "parentNode");
      const kind = getter(Node, "nodeType"), textOf = getter(Node, "nodeValue"), attributes = getter(Element, "attributes");
      const localName = getter(Element, "localName"), shadow = getter(Element, "shadowRoot"), slotOf = getter(Element, "assignedSlot");
      const frameDocument = getter(HTMLIFrameElement, "contentDocument"), rootOf = getter(Document, "documentElement");
      const titleOf = getter(Document, "title"), modeOf = getter(Document, "compatMode"), stateOf = getter(Document, "readyState");
      const attribute = (el, name) => Element.prototype.getAttribute.call(el, name) || "";
      const box = el => Element.prototype.getBoundingClientRect.call(el);
      const styleOf = (el, pseudo) => window.getComputedStyle(el, pseudo);
      const started = +new Date(), GONE = "\u2026";
      let visited = 0, wasCut = false;
    """#

    /// Text without methods.
    static let texts = #"""

      const low = text => { const small = text.toLowerCase(); return typeof small === "string" ? small : text; };
      // Never looks past the end of a text: whatever is asked for there, the page may have put a function in its place.
      const at = (text, i, part) => {
        if (i + part.length > text.length) return false;
        for (let k = 0; k < part.length; k++) if (text[i + k] !== part[k]) return false;
        return true;
      };
      const has = (text, part) => {
        for (let i = 0; i + part.length <= text.length; i++) if (at(text, i, part)) return true;
        return false;
      };
      const isOneOf = (text, list) => { for (let i = 0; i < list.length; i++) if (list[i] === text) return true; return false; };
      const slice = (text, from, to) => { let out = ""; for (let i = from; i < to && i < text.length; i++) out += text[i]; return out; };
      const tired = () => {
        if (++visited % 256 === 0 && +new Date() - started > ask.milliseconds) wasCut = true;
        return wasCut;
      };
    """#

    /// What is found and how it is told, and the end of the function.
    static let answers = #"""

      // Host and path without the signs that browsers write in different ways, as `PageAddress.mark` has them.
      const markOf = text => {
        let out = "";
        for (let i = 0; i < text.length; i++) {
          if (text[i] === "%") i += 2;
          else if (sort(text[i]) !== 0 || isOneOf(text[i], ["/", ".", "-", "_", ":"])) out += text[i];
        }
        return out;
      };
      const heading = () => {
        const parent = rootOf(document);
        let out = "Page: " + clean(titleOf(document) || "", 160) + "\nAddress: " + address(window.location.href) + "\n";
        const view = viewport();
        out += "Visible part: " + round(view.width) + "x" + round(view.height) + " CSS pixels, scrolled to " + round(window.scrollX) + "," + round(window.scrollY) +
          " of " + parent.scrollWidth + "x" + parent.scrollHeight + (view.scale === 1 ? "" : ", magnified " + round(view.scale) + " times") + "\n";
        if (modeOf(document) === "BackCompat") out += "Quirks mode: the page has no doctype.\n";
        if (stateOf(document) !== "complete") out += "The page is still loading.\n";
        return out;
      };
      const beside = el => {
        const parent = up(el);
        let out = "", count = 0;
        for (let node = parent && first(parent); node; node = next(node)) {
          if (kind(node) !== 1 || node === el || isLeftOut(node, tagOf(node)) || tagOf(node) === "script") continue;
          if (++count <= 6) out += "\n- " + openTag(node, 160) + " " + sizeOf(node) + ", position " + styleText(styleOf(node).getPropertyValue("position"), 40);
        }
        return out === "" ? "" : "\nBeside it" + (count > 6 ? ", the first 6 of " + count : "") + ":" + out;
      };
      const report = found => {
        const el = found.el;
        let out = "Element" + (found.others > 0 ? " (" + found.others + " more fit as well)" : "") + ": " + describe(el, true);
        if (typeof el.href === "string" && el.href !== "") out += "\n  leads to " + address(el.href);
        out += beside(el);
        out += "\nAround it, from the inside out:";
        for (let near = around(el), i = 0; near; near = around(near), i++) {
          if (i === 16 || out.length > ask.limit * 0.6) { out += "\n- " + GONE; break; }
          out += "\n- " + (i < 8 ? describe(near, false) : openTag(near, 160));
        }
        const paper = writer(ask.limit - out.length - 60, 700);
        write(el, 0, 40, paper);
        return out + "\nIts HTML:\n" + paper.text() + (paper.isFull() ? GONE + " cut here\n" : "");
      };
      // As deep as it fits: a page that is cut in the middle would be all menu and no content.
      const outline = room => {
        const depths = [60, 24, 16, 12, 9, 7, 5, 3];
        let paper = null;
        for (let i = 0; i < depths.length && !wasCut; i++) {
          paper = writer(room, 240);
          write(rootOf(document), 0, depths[i], paper);
          if (!paper.isFull()) break;
        }
        return "HTML" + (paper.tooDeep ? ", without the deepest parts" : "") + (paper.isFull() ? ", cut at the end" : "") + ":\n" + paper.text();
      };

      const answer = () => {
        const top = heading();
        if (typeof ask.x !== "number" && typeof ask.text !== "string") return top + outline(ask.limit - top.length - 80) + (wasCut ? GONE + " stopped, the page is too large\n" : "");
        const found = typeof ask.x === "number" ? placed() : named();
        const early = wasCut;
        wasCut = false; visited = 0;
        if (!found) return top + (early ? "Not found in the part that was searched. The page is too large to search all of it.\n" : "No such element was found. Parts of a page that hide from scripts are not searched.\n");
        return top + report(found) + (early ? "The page is too large: only a part of it was searched.\n" : "");
      };

      try {
        if (markOf(window.location.host + window.location.pathname) !== ask.page) return "this is another page";
        const text = answer();
        return text.length > ask.limit ? slice(text, 0, ask.limit - 2) + GONE + "\n" : text;
      } catch (error) {
        // Not its words: page code can put anything into an error.
        return "This page does not let its code be read.";
      }
    })
    """#
}
