/// The third script that Wisp runs in a page, and the only one that changes something there: it presses, types, chooses and scrolls in the page itself, so that no window
/// has to come forward. It is a part of the app and the same every time. What a step needs goes in as data, see `PageDeed`: where, what is meant to be there, and the text.
///
/// Before it touches anything it compares the address of the page and the name of the thing. Text goes in as the browser's own editing does it, so that pages which
/// keep their fields to themselves, as with React, hear of it. It never touches a password field, and nothing at all while a page shows a riddle for humans.
///
/// In Safari it runs beside the page's own code, which can replace any method, and see and forge what happens here, as it can with a real click.
enum PageMoves {
    static let source = ["(function (ask) {\n  \"use strict\";", basics, naming, finding, printing, pressing, typing, keys, choosing, answers].joined(separator: "\n")
    /// The answer of a page that is not the one that was meant.
    static let otherPage = PageScript.otherPage

    /// What `TabEyes` needs as well. Getters come straight from the prototypes, because a field called "id" hides form.id.
    static let basics = #"""

      const getter = (type, name) => { const f = Object.getOwnPropertyDescriptor(type.prototype, name); return f && f.get ? n => f.get.call(n) : n => n[name]; };
      const first = getter(Node, "firstChild"), next = getter(Node, "nextSibling"), up = getter(Node, "parentNode"), last = getter(Node, "lastChild");
      const before = getter(Node, "previousSibling"), kind = getter(Node, "nodeType"), textOf = getter(Node, "nodeValue"), localName = getter(Element, "localName");
      const shadow = getter(Element, "shadowRoot"), slotOf = getter(Element, "assignedSlot"), frameDocument = getter(HTMLIFrameElement, "contentDocument");
      const rootOf = getter(Document, "documentElement");
      const attributeOf = Element.prototype.getAttribute, boxOf = Element.prototype.getBoundingClientRect;
      const attribute = (el, name) => attributeOf.call(el, name) || "";
      const box = el => boxOf.call(el), tagOf = el => localName(el).toLowerCase();
      const viewOf = el => el.ownerDocument.defaultView || window, styleOf = el => viewOf(el).getComputedStyle(el);
      const one = (text, list) => { for (let i = 0; i < list.length; i++) if (list[i] === text) return true; return false; };
      const insideFrame = el => { try { const inner = frameDocument(el); return inner && rootOf(inner) ? inner : null; } catch (e) { return null; } };
      const plainSign = c => (c >= "0" && c <= "9") || (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || one(c, ["/", ".", "-", "_", ":"]);
      // An address without the signs that browsers write in different ways, as `PageAddress.wholeMark` has it.
      const markOf = text => { let out = ""; for (let i = 0; i < text.length; i++) { if (text[i] === "%") i += 2; else if (plainSign(text[i])) out += text[i]; } return out; };
      const showsNothing = c => c <= " " || (c >= "\u007f" && c <= "\u00a0") || c === "\u00ad" || (c >= "\u200b" && c <= "\u200f") || (c >= "\u2028" && c <= "\u202e") || c === "\ufeff";
      // On one line, without signs that show nothing, at most `most` letters.
      const clean = (text, most) => {
        let out = "", gap = false;
        for (let i = 0; i < text.length && out.length < most; i++) {
          if (showsNothing(text[i])) { gap = out !== ""; continue; }
          out += (gap ? " " : "") + text[i]; gap = false;
        }
        return out;
      };
      // The element around it in the layout, also out of a shadow root or a frame.
      const around = el => {
        const parent = slotOf(el) || up(el);
        if (!parent) return null;
        if (kind(parent) === 1) return parent;
        if (parent.host && kind(parent.host) === 1) return parent.host;
        try { return parent.defaultView && parent.defaultView !== window ? parent.defaultView.frameElement : null; } catch (e) { return null; }
      };
      const TEXT_TYPES = ["text", "search", "email", "tel", "url", "number", "date", "time", "month", "week", "datetime-local"];
      const typeOf = el => tagOf(el) === "input" ? el.type : "";
      // The outermost element that can be edited like a page.
      const editorOf = el => {
        let found = null;
        for (let near = el; near && near.isContentEditable === true; near = around(near)) found = near;
        return found;
      };
      const isField = el => one(typeOf(el), TEXT_TYPES) || tagOf(el) === "textarea" || editorOf(el) !== null;
      const isOff = el => el.disabled === true || attribute(el, "aria-disabled") === "true" || (el.matches && el.matches(":disabled"));
    """#

    /// What things are called. More than one name for each: accessibility and the page do not always agree which one counts.
    static let naming = #"""

      const SILENT = ["script", "style", "noscript", "template"];
      const words = (el, most) => {
        let out = "";
        const add = (parent, depth) => {
          const inside = kind(parent) === 1 && shadow(parent);
          if (inside && depth < 40) add(inside, depth + 1);
          for (let n = first(parent); n && out.length < most && depth < 40; n = next(n)) {
            if (kind(n) === 3) out += textOf(n);
            else if (kind(n) === 1 && !one(tagOf(n), SILENT)) {
              const tag = tagOf(n);
              if (tag === "img") out += " " + attribute(n, "alt") + " ";
              else if (!one(tag, ["textarea", "select"])) { out += " "; add(n, depth + 1); out += " "; }
            }
          }
        };
        add(el, 0);
        return out;
      };
      const labelledBy = el => {
        const ids = attribute(el, "aria-labelledby").split(" "), root = el.getRootNode();
        let out = "";
        for (let i = 0; i < ids.length && i < 8; i++) { const by = ids[i] && root.getElementById ? root.getElementById(ids[i]) : null; if (by) out += " " + (attribute(by, "aria-label") || words(by, 200)); }
        return out;
      };
      const labelOf = el => { let out = ""; const all = el.labels; for (let i = 0; all && i < all.length && i < 3; i++) out += " " + words(all[i], 200); return out; };
      // Only letters and digits, small, as `PageDeed.folded` has them.
      const fold = text => {
        let out = "";
        for (let i = 0; i < text.length && out.length < 60; i++) {
          const c = text[i];
          if (showsNothing(c) || (c < "\u0080" && !((c >= "0" && c <= "9") || (c >= "a" && c <= "z") || (c >= "A" && c <= "Z")))) continue;
          out += c.toLowerCase();
        }
        return out;
      };
      const isCalled = (el, wanted) => {
        if (wanted === "") return true;
        const type = typeOf(el), isPress = one(type, ["button", "submit", "reset", "image"]);
        const names = [attribute(el, "aria-label"), labelledBy(el), labelOf(el), attribute(el, "title"), attribute(el, "alt"), attribute(el, "placeholder"),
          isPress ? el.value || (type === "submit" ? "Submit" : type === "reset" ? "Reset" : "") : "", isField(el) || tagOf(el) === "select" ? "" : words(el, 300)];
        for (let i = 0; i < names.length; i++) {
          const name = fold(names[i]);
          if (name !== "" && (name === wanted || (name.length > 2 && wanted.length > 2 && (name.startsWith(wanted) || wanted.startsWith(name) || (wanted.length > 3 && name.includes(wanted)))))) return true;
        }
        return false;
      };
    """#

    /// One element, by its way down the page, by its place, or by what has the focus.
    static let finding = #"""

      const CHECKS = ["checkbox", "radio", "switch", "menuitemcheckbox", "menuitemradio"];
      const isKind = el => {
        if (ask.want === "text") return isField(el) || typeOf(el) === "password";
        if (ask.want === "choice") return tagOf(el) === "select";
        if (ask.want === "check") return one(typeOf(el), ["checkbox", "radio"]) || one(attribute(el, "role"), CHECKS);
        return true;
      };
      const isIt = el => isKind(el) && (ask.want === "text" || isCalled(el, ask.name));
      // "0.2.s.1": the first child, its third, into its shadow root, the second there. "f" is the page in a frame.
      const down = path => {
        let node = rootOf(document);
        const parts = path === "" ? [] : path.split(".");
        for (let i = 0; i < parts.length && node; i++) {
          if (parts[i] === "s") { node = shadow(node); continue; }
          if (parts[i] === "f") { const inner = insideFrame(node); node = inner && rootOf(inner); continue; }
          let index = +parts[i], child = first(node);
          while (child && (kind(child) !== 1 || index-- > 0)) child = next(child);
          node = child;
        }
        return node && kind(node) === 1 ? node : null;
      };
      const viewport = () => {
        const view = window.visualViewport, root = rootOf(document);
        const bars = Math.max(0, window.innerWidth - root.clientWidth), sheets = Math.max(0, window.innerHeight - root.clientHeight);
        if (!view) return { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight };
        const isPlain = view.scale === 1;
        return { x: view.pageLeft - window.scrollX, y: view.pageTop - window.scrollY,
          width: view.width + (isPlain && bars < 30 ? bars : 0), height: view.height + (isPlain && sheets < 30 ? sheets : 0) };
      };
      let isForeign = false;
      const under = (x, y) => {
        let root = document, found = null;
        for (let i = 0; i < 20; i++) {
          const hit = root.elementFromPoint(x, y);
          if (!hit || hit === found) break;
          found = hit;
          if (tagOf(hit) === "iframe") {
            const inner = insideFrame(hit), edge = box(hit);
            if (!inner) { isForeign = true; break; }
            x -= edge.left + hit.clientLeft; y -= edge.top + hit.clientTop; root = inner;
          } else if (shadow(hit)) root = shadow(hit); else break;
        }
        return found;
      };
      const active = () => {
        let el = document.activeElement;
        for (let i = 0; el && i < 20; i++) {
          const inner = tagOf(el) === "iframe" ? insideFrame(el) : shadow(el), deeper = inner && inner.activeElement;
          if (!deeper || deeper === el) break;
          el = deeper;
        }
        return el;
      };
      // Where it is in the window, also from within frames.
      const placeOf = el => {
        const edge = box(el);
        let x = edge.left, y = edge.top;
        for (let view = viewOf(el), i = 0; view !== window && i < 10; i++) {
          const frame = view.frameElement;
          if (!frame) break;
          const outer = box(frame);
          x += outer.left + frame.clientLeft; y += outer.top + frame.clientTop; view = viewOf(frame);
        }
        return { x, y, w: edge.width, h: edge.height };
      };
      const everywhere = use => {
        const stack = [rootOf(document)], started = +new Date();
        for (let count = 0; stack.length > 0 && count < 20000; count++) {
          const node = stack.pop();
          if (count % 256 === 255 && +new Date() - started > 150) return false;
          const after = next(node);
          if (after && node !== rootOf(document)) stack.push(after);
          if (kind(node) !== 1 || one(tagOf(node), SILENT)) continue;
          use(node);
          const inner = tagOf(node) === "iframe" ? insideFrame(node) : shadow(node), child = inner && (kind(inner) === 9 ? rootOf(inner) : first(inner));
          if (first(node)) stack.push(first(node));
          if (child) stack.push(child);
        }
        return stack.length === 0;
      };
      const PRESSABLE = "a,button,summary,label,select,input,textarea,option,[role],[onclick],[tabindex],[contenteditable]";
      // It may have moved since it was looked at, or something may lie over it. Then the name has to be the only one of its kind.
      const elsewhere = (x, y) => {
        const all = [];
        const isWhole = everywhere(el => {
          if (all.length < 3 && el.matches(PRESSABLE) && isKind(el) && isCalled(el, ask.name) && box(el).width > 0 && !all.some(o => o.contains(el))) all.push(el);
        });
        for (let i = 0; i < all.length; i++) { const p = placeOf(all[i]); if (x >= p.x && y >= p.y && x <= p.x + p.w && y <= p.y + p.h) return "covered"; }
        return isWhole && all.length === 1 && ask.name !== "" ? all[0] : isForeign ? "foreign" : "missing";
      };
      const placed = () => {
        const view = viewport(), x = view.x + ask.x * view.width, y = view.y + ask.y * view.height, hit = under(x, y);
        for (let near = hit, i = 0; near && i < 12 && !isForeign; near = around(near), i++) {
          if (isIt(near)) return near;
          if (tagOf(near) === "label" && near.control && isIt(near.control)) return near.control;
        }
        return elsewhere(x, y);
      };
      const found = () => {
        if (ask.path !== null) { const el = down(ask.path); return el && isIt(el) ? el : "missing"; }
        if (ask.x !== null) return placed();
        return active() || document.body || rootOf(document);
      };
    """#

    /// A number for how the page looks, to tell whether a step has changed anything.
    static let printing = #"""

      const TELLING = ["class", "style", "hidden", "disabled", "open", "src", "href", "aria-expanded", "aria-selected", "aria-checked", "aria-pressed", "aria-hidden", "aria-current", "aria-busy", "aria-disabled", "data-state"];
      const print = el => {
        let sum = 7;
        const add = text => { for (let i = 0; i < text.length && i < 200; i++) sum = (sum * 31 + text.charCodeAt(i)) | 0; sum = (sum * 31 + text.length) | 0; };
        // From the end: what comes up is mostly added there.
        const walk = (root, most) => {
          const stack = [root];
          for (let count = 0; stack.length > 0 && count < most; count++) {
            const node = stack.pop(), sort = kind(node), after = before(node);
            if (after && node !== root) stack.push(after);
            if (sort === 3) { add(textOf(node)); continue; }
            if (sort !== 1 || one(tagOf(node), SILENT)) continue;
            for (let i = 0; i < TELLING.length; i++) { const value = attributeOf.call(node, TELLING[i]); if (value !== null) { sum = (sum * 31 + i) | 0; add(value); } }
            if (tagOf(node) === "input") { if (node.checked) sum = (sum * 31 + 1) | 0; if (node.type !== "password") add(node.value); }
            else if (one(tagOf(node), ["textarea", "select"])) add(node.value);
            if (node.scrollTop) sum = (sum * 31 + node.scrollTop) | 0;
            const inner = tagOf(node) === "iframe" ? insideFrame(node) : shadow(node), child = inner && (kind(inner) === 9 ? rootOf(inner) : last(inner));
            if (last(node)) stack.push(last(node));
            if (child) stack.push(child);
          }
        };
        let near = el && el.isConnected ? el : null;
        for (let i = 0; near && i < 5; i++) near = around(near) || near;
        if (near) walk(near, 1500);
        walk(rootOf(document), 6000);
        add(window.location.href); add(document.title);
        return (sum >>> 0).toString(16);
      };
      const isRiddle = () => {
        const all = document.getElementsByTagName("iframe");
        for (let i = 0; i < all.length && i < 200; i++) {
          const from = attribute(all[i], "src"), edge = box(all[i]);
          if (edge.height < 250 || edge.bottom < 0 || edge.top > window.innerHeight || styleOf(all[i]).visibility !== "visible") continue;
          if (/recaptcha\/(api2|enterprise)\/bframe|hcaptcha\.com|challenges\.cloudflare\.com|arkoselabs|funcaptcha/.test(from)) return true;
        }
        return false;
      };
    """#
}
