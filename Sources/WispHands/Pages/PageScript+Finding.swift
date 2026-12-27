// Parts of `PageScript`: the code of a page as short text, and finding one element in it.
extension PageScript {
    /// HTML, indented instead of closed, and without what is no use.
    static let writing = #"""

      const tagOf = el => low(localName(el));
      const openTag = (el, max) => {
        const tag = tagOf(el), list = attributes(el);
        let out = "<" + clean(tag, 60, true);
        for (let i = 0; i < list.length; i++) {
          const name = low(list[i].name), value = valueOf(el, tag, name, list[i].value);
          const piece = " " + clean(name, 60, true) + (value === "" ? "" : '="' + value + '"');
          if (out.length + piece.length > max) { out += " " + GONE; break; }
          out += piece;
        }
        return out + ">";
      };
      const LEFT_OUT = ["style", "noscript"];
      const isLeftOut = (el, tag) => isOneOf(tag, LEFT_OUT) || (tag === "script" && attribute(el, "src") === "") ||
        (tag === "link" && isOneOf(low(attribute(el, "rel")), ["preload", "prefetch", "modulepreload", "dns-prefetch", "preconnect"]));
      const isShut = tag => isOneOf(tag, ["svg", "template", "textarea", "script", "canvas", "video", "audio", "object", "math"]);

      // Indented instead of closed. `room` is how much may still be written.
      const writer = (room, tagRoom) => {
        let out = "", isFull = false;
        const line = (depth, text) => {
          if (isFull) return;
          let indent = "";
          for (let i = 0; i < depth; i++) indent += " ";
          if (out.length + indent.length + text.length + 1 > room) { isFull = true; return; }
          out += indent + text + "\n";
        };
        return { line, tagRoom, isFull: () => isFull, text: () => out };
      };
      const onlyText = el => {
        let out = "";
        for (let node = first(el); node; node = next(node)) {
          if (kind(node) === 1) return null;
          if (kind(node) === 3) out += textOf(node);
          if (out.length > 4000) break;
        }
        return out;
      };
      const insideFrame = el => { try { return frameDocument(el); } catch (error) { return null; } };

      // Pages keep a lot in their head, and also who is signed in. Only what is known to help is shown, the rest is counted.
      const SHOWN_IN_HEAD = ["title", "description", "viewport", "robots", "generator", "theme-color", "canonical", "og:title", "og:type", "og:image", "og:url"];
      const writeHead = (head, depth, paper) => {
        let sheets = 0, scripts = 0, others = 0;
        for (let node = first(head); node && !paper.isFull(); node = next(node)) {
          if (kind(node) !== 1) continue;
          const tag = tagOf(node), name = low(attribute(node, "name") || attribute(node, "property") || attribute(node, "rel") || tag);
          if (tag === "script") scripts++;
          else if (tag === "style" || name === "stylesheet") sheets++;
          else if (isOneOf(name, SHOWN_IN_HEAD)) paper.line(depth, openTag(node, 400) + (tag === "title" ? clean(onlyText(node) || "", 160) : ""));
          else others++;
        }
        paper.line(depth, GONE + " " + sheets + " style sheets, " + scripts + " scripts, " + others + " others");
      };

      const write = (el, depth, deepest, paper) => {
        if (paper.isFull() || tired()) return;
        const tag = tagOf(el);
        if (isLeftOut(el, tag)) return;
        const open = openTag(el, paper.tagRoom), hidden = shadow(el);
        if (isShut(tag)) { paper.line(depth, open + (first(el) ? GONE : "")); return; }
        const words = hidden || tag === "iframe" ? null : onlyText(el);
        if (words !== null) { paper.line(depth, open + clean(words, 160)); return; }
        paper.line(depth, open + (depth >= deepest && first(el) ? " " + GONE : ""));
        if (depth >= deepest) { if (first(el) || hidden) paper.tooDeep = true; return; }
        if (tag === "iframe") {
          const inner = insideFrame(el), root = inner && rootOf(inner);
          paper.line(depth + 1, root ? "#document in the frame" : "#document of another site, not readable");
          if (root) write(root, depth + 2, deepest, paper);
          return;
        }
        if (tag === "head") { writeHead(el, depth + 1, paper); return; }
        if (hidden) { paper.line(depth + 1, "#shadow-root"); writeChildren(hidden, depth + 2, deepest, paper); }
        writeChildren(el, depth + 1, deepest, paper);
      };
      const withoutDigits = text => { let out = ""; for (let i = 0; i < text.length && i < 200; i++) if (sort(text[i]) !== 1) out += text[i]; return out; };
      const FIELDS = ["input", "select", "textarea", "button", "label"];
      const writeChildren = (parent, depth, deepest, paper) => {
        let before = "", same = 0, skipped = 0, tag = "";
        const tell = () => { if (skipped > 0) paper.line(depth, GONE + " " + skipped + " more <" + tag + ">"); skipped = 0; };
        for (let node = first(parent); node && !paper.isFull() && !wasCut; node = next(node)) {
          if (kind(node) === 3) { const words = clean(textOf(node), 160); if (words !== "") { tell(); paper.line(depth, words); } continue; }
          if (kind(node) !== 1) continue;
          const kindOf = tagOf(node), looks = kindOf + "." + withoutDigits(attribute(node, "class"));
          same = looks === before && !isOneOf(kindOf, FIELDS) ? same + 1 : 0;
          if (looks !== before) tell();
          before = looks;
          if (same >= 5) { skipped++; tag = kindOf; tired(); continue; }
          write(node, depth, deepest, paper);
        }
        tell();
      };
    """#

    /// An element by its place or its name, also in frames of the same site and in shadow roots.
    static let finding = #"""

      const PRESSABLE = ["a", "button", "summary", "label", "select", "input", "textarea"];
      const PRESSABLE_ROLES = ["button", "link", "tab", "menuitem", "checkbox", "switch", "option", "radio"];
      const isPressable = el => isOneOf(tagOf(el), PRESSABLE) || isOneOf(low(attribute(el, "role")), PRESSABLE_ROLES);
      // The element around it in the layout, also out of a shadow root or a frame.
      const around = el => {
        const parent = slotOf(el) || up(el);
        if (!parent) return null;
        if (kind(parent) === 1) return parent;
        if (parent.host && kind(parent.host) === 1) return parent.host;
        try { return parent.defaultView && parent.defaultView !== window ? parent.defaultView.frameElement : null; } catch (error) { return null; }
      };
      // A place inside a button is usually its icon or its text. The question is about the button.
      const lifted = el => {
        let better = el;
        while (better && better.ownerSVGElement) better = up(better);
        for (let i = 0, near = better; near && i < 4; i++, near = around(near)) if (isPressable(near)) return near;
        return better || el;
      };
      const viewport = () => {
        const view = window.visualViewport, root = rootOf(document);
        const bars = Math.max(0, window.innerWidth - root.clientWidth), sheets = Math.max(0, window.innerHeight - root.clientHeight);
        // With the page magnified, `innerWidth` means something else in WebKit than in Chromium. The visual viewport is the same in both.
        if (!view) return { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight, scale: 1 };
        const isPlain = view.scale === 1;
        // Not `offsetLeft`: WebKit counts the places of elements from the magnified part, Chromium from the page behind it.
        return { x: view.pageLeft - window.scrollX, y: view.pageTop - window.scrollY, scale: view.scale,
          width: view.width + (isPlain && bars < 30 ? bars : 0), height: view.height + (isPlain && sheets < 30 ? sheets : 0) };
      };
      const placed = () => {
        const view = viewport();
        let x = view.x + ask.x * view.width, y = view.y + ask.y * view.height, root = document, found = null;
        for (let i = 0; i < 20; i++) {
          const type = kind(root) === 9 ? Document : ShadowRoot;
          const hit = type.prototype.elementFromPoint.call(root, x, y);
          if (!hit || hit === found) break;
          found = hit;
          if (tagOf(hit) === "iframe") {
            const inner = insideFrame(hit), edge = box(hit);
            if (!inner || !rootOf(inner)) break;
            x -= edge.left + hit.clientLeft; y -= edge.top + hit.clientTop; root = inner;
          } else if (shadow(hit)) root = shadow(hit); else break;
        }
        return found && { el: lifted(found), others: 0 };
      };

      // Every element in document order, also in shadow roots and frames, without calling itself: pages can be nested very deeply.
      const each = (root, use) => {
        const stack = [root];
        for (let size = 1; size > 0;) {
          const node = stack[--size];
          if (tired()) return;
          const after = next(node);
          if (after && node !== root) stack[size++] = after;
          if (kind(node) !== 1) { use(node); continue; }
          const tag = tagOf(node);
          if (isLeftOut(node, tag) || tag === "script" || tag === "template") continue;
          use(node, tag);
          if (first(node)) stack[size++] = first(node);
          const inner = tag === "iframe" ? insideFrame(node) : shadow(node);
          const child = inner && (kind(inner) === 9 ? rootOf(inner) : first(inner));
          if (child) stack[size++] = child;
        }
      };
      const isShown = el => { const edge = box(el); return edge.width > 0 && edge.height > 0; };
      const gathered = el => {
        let out = "";
        const add = parent => {
          for (let node = first(parent); node && out.length < 300; node = next(node)) {
            if (kind(node) === 3) out += textOf(node); else if (kind(node) === 1 && !isLeftOut(node, tagOf(node))) { out += " "; add(node); }
          }
        };
        add(el);
        return out;
      };
      const NAMING = ["aria-label", "title", "alt", "placeholder", "id", "name"];
      const TITLED = ["a", "button", "summary", "label", "h1", "h2", "h3", "h4", "h5", "h6", "li", "td", "th", "p", "legend"];
      const named = () => {
        const wanted = ask.text;  // small and on one line already, see `PageQuestion`
        let best = null, points = 0, others = 0;
        const score = text => {
          const small = low(clean(text, 300, true));
          if (small === "") return 0;
          return small === wanted ? 6 : at(small, 0, wanted) ? 3 : has(small, wanted) ? 2 : text.length > 300 && has(low(text), wanted) ? 1 : 0;
        };
        const weigh = (el, value) => {
          if (value === 0) return;
          const target = lifted(el);
          if (target === best) return;
          const total = value + (isShown(target) ? 10 : 0) + (isPressable(target) ? 1 : 0);
          if (total === points) others++;
          if (total > points) { best = target; points = total; others = 0; }
        };
        each(rootOf(document), (node, tag) => {
          if (kind(node) === 3) { const parent = up(node); if (parent && kind(parent) === 1) weigh(parent, score(textOf(node))); return; }
          if (kind(node) !== 1) return;
          for (let i = 0; i < NAMING.length; i++) { const value = attribute(node, NAMING[i]); if (value !== "") weigh(node, score(value)); }
          if (tag === "input" && isOneOf(low(attribute(node, "type")), PRESSED)) weigh(node, score(attribute(node, "value")));
          // "<b>Sign</b> up" is in two pieces.
          if (isOneOf(tag, TITLED) && first(node) && onlyText(node) === null) weigh(node, score(gathered(node)));
        });
        return best && { el: best, others };
      };
    """#
}
