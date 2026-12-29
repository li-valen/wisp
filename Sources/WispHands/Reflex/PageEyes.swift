/// The second script that Wisp runs in a page, and only while a reflex carries out something in it: it tells where buttons, numbers and other texts are. The same
/// every time, and it only reads. What stands in fields never goes along, only that they are there, and the page cannot learn what is looked for.
///
/// As `PageScript` it runs in Safari beside the page's own code, so it uses few methods.
enum PageEyes {
    static let source = #"""
    (function (ask) {
      "use strict";
      const getter = (type, name) => { const f = Object.getOwnPropertyDescriptor(type.prototype, name); return f && f.get ? n => f.get.call(n) : n => n[name]; };
      const first = getter(Node, "firstChild"), next = getter(Node, "nextSibling");
      const kind = getter(Node, "nodeType"), textOf = getter(Node, "nodeValue"), localName = getter(Element, "localName");
      const shadow = getter(Element, "shadowRoot"), frameDocument = getter(HTMLIFrameElement, "contentDocument"), rootOf = getter(Document, "documentElement");
      const stateOf = getter(Document, "readyState"), typeOf = getter(HTMLInputElement, "type"), filled = getter(HTMLInputElement, "value");
      const attributeOf = Element.prototype.getAttribute, boxOf = Element.prototype.getBoundingClientRect;
      const attribute = (el, name) => attributeOf.call(el, name) || "";
      const started = +new Date();
      const one = (text, list) => { for (let i = 0; i < list.length; i++) if (list[i] === text) return true; return false; };
      // Host and path without the signs that browsers write in different ways, as `PageAddress.mark` has them.
      const plainSign = c => (c >= "0" && c <= "9") || (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || one(c, ["/", ".", "-", "_", ":"]);
      const markOf = text => { let out = ""; for (let i = 0; i < text.length; i++) { if (text[i] === "%") i += 2; else if (plainSign(text[i])) out += text[i]; } return out; };
      const PRESS = ["a", "button", "summary", "label", "select", "input", "textarea", "option"];
      const ROLES = ["button", "link", "tab", "menuitem", "checkbox", "switch", "option", "radio", "gridcell"];
      const SHUT = ["script", "style", "noscript", "template", "head", "meta", "link", "title", "br", "wbr"];
      const LEAF = ["img", "canvas", "video", "svg", "object", "embed"];
      const r = v => Math.round(v * 10) / 10;
      // Text without line breaks, tabs and signs that show nothing, at most `most` letters.
      const clean = (text, most) => {
        let out = "", gap = false;
        for (let i = 0; i < text.length && out.length < most; i++) {
          const c = text[i];
          if (c <= " " || c === "\u00a0" || (c >= "\u007f" && c < "\u00a0") || (c >= "\u200b" && c <= "\u200f") || (c >= "\u2028" && c <= "\u202e") || c === "\ufeff") { gap = out !== ""; continue; }
          out += (gap ? " " : "") + c; gap = false;
        }
        return out;
      };
      // The words of the label that belongs to a field, without what stands in fields.
      const labelOf = el => {
        const label = el.labels && el.labels.length > 0 ? el.labels[0] : null;
        let text = "";
        const add = (parent, depth) => {
          for (let n = first(parent); n && text.length < 60 && depth < 6; n = next(n)) {
            if (kind(n) === 3) text += textOf(n); else if (kind(n) === 1 && !one(localName(n), ["textarea", "select", "input", "script", "style"])) add(n, depth + 1);
          }
        };
        if (label) add(label, 0);
        return text;
      };
      const view = window.visualViewport, root = rootOf(document);
      const barsX = Math.max(0, window.innerWidth - root.clientWidth), barsY = Math.max(0, window.innerHeight - root.clientHeight);
      const plain = !view || view.scale === 1;
      const left = view ? view.pageLeft - window.scrollX : 0, top = view ? view.pageTop - window.scrollY : 0;
      const width = view ? view.width + (plain && barsX < 30 ? barsX : 0) : window.innerWidth, height = view ? view.height + (plain && barsY < 30 ? barsY : 0) : window.innerHeight;
      let out = "", count = 0, visited = 0, cut = 0, drawn = 0, foreign = 0, index = 0;
      const tell = (what, x, y, w, h, color, flags, words) => {
        const line = what + "\t" + r(x - left) + "\t" + r(y - top) + "\t" + r(w) + "\t" + r(h) + "\t" + color + "\t" + flags + "\t" + index + "\t" + words + "\n";
        if (out.length + line.length > ask.limit) { cut = 1; return; }
        out += line; count++;
      };
      // Its own stack: pages can be nested deeply. Each entry: node, x and y of its frame, whether the hand sign comes from above, the document.
      const walk = () => {
        const nodes = [root], xs = [0], ys = [0], hands = [false];
        let size = 1;
        while (size > 0) {
          size--;
          const node = nodes[size], ox = xs[size], oy = ys[size], hand = hands[size];
          if (++visited % 128 === 0 && +new Date() - started > ask.milliseconds) { cut = 1; return; }
          if (node !== root) { const after = next(node); if (after) { nodes[size] = after; size++; } }
          if (kind(node) !== 1) continue;
          index++;
          const tag = localName(node);
          if (one(tag, SHUT)) continue;
          const box = boxOf.call(node), x = box.left + ox, y = box.top + oy, w = box.width, h = box.height;
          const seen = w > 0 && h > 0 && x < left + width && y < top + height && x + w > left && y + h > top;
          let nowHand = hand;
          if (seen) {
            const style = window.getComputedStyle(node);
            if (style.opacity === "0") continue;
            const pointer = style.cursor === "pointer";
            nowHand = pointer;
            if (style.visibility === "visible") {
              let own = "", kids = false;
              for (let n = first(node); n; n = next(n)) { const k = kind(n); if (k === 3) { if (own.length < 60) own += textOf(n); } else if (k === 1) kids = true; }
              const press = one(tag, PRESS) || one(attribute(node, "role"), ROLES) || (pointer && !hand) || attributeOf.call(node, "onclick") !== null || attributeOf.call(node, "onmousedown") !== null;
              const back = style.backgroundColor, painted = back !== "rgba(0, 0, 0, 0)" || style.backgroundImage !== "none";
              let words = clean(own, 40), flags = "";
              const isField = tag === "input" || tag === "textarea" || tag === "select" || node.isContentEditable === true;
              if (isField) {
                // What is in a field never goes along, only whether something is in it.
                const type = tag === "input" ? typeOf(node) : tag === "textarea" || tag === "select" ? tag : "editor";
                words = type + ":" + clean(type === "password" ? "" : attribute(node, "aria-label") || attribute(node, "placeholder") || labelOf(node) || attribute(node, "name"), 40);
                if (type !== "password" && tag === "input" && filled(node) !== "") flags += "f";
              }
              if (press) flags += "p";
              if (node.disabled === true || attribute(node, "aria-disabled") === "true") flags += "d";
              const leaf = !kids && (painted || one(tag, LEAF) || style.borderTopWidth !== "0px");
              const large = painted && w * h > width * height * 0.1;
              if (tag === "canvas" || tag === "video" || tag === "object" || tag === "embed") drawn += Math.max(0, Math.min(x + w, left + width) - Math.max(x, left)) * Math.max(0, Math.min(y + h, top + height) - Math.max(y, top));
              if ((press || words !== "" || leaf || large) && w >= 4 && h >= 4) {
                tell(isField ? "field" : press ? "press" : large ? "area" : leaf ? "tile" : "text", x, y, w, h, back, flags, words);
              }
            }
          }
          if (node.isContentEditable === true) continue;
          if (tag === "svg" && !(w > 64 && h > 64)) continue;
          if (tag === "iframe") {
            let inner = null;
            try { inner = frameDocument(node); } catch (e) { inner = null; }
            if (inner && rootOf(inner)) { nodes[size] = rootOf(inner); xs[size] = x + node.clientLeft; ys[size] = y + node.clientTop; hands[size] = false; size++; }
            else if (seen) { foreign++; tell("frame", x, y, w, h, "", "", ""); }
            continue;
          }
          const inside = shadow(node), child = inside && first(inside);
          if (child) { nodes[size] = child; xs[size] = ox; ys[size] = oy; hands[size] = nowHand; size++; }
          const kid = first(node);
          if (kid) { nodes[size] = kid; xs[size] = ox; ys[size] = oy; hands[size] = nowHand; size++; }
        }
      };
      try {
        if (markOf(window.location.host + window.location.pathname) !== ask.page) return "this is another page";
        walk();
        return "eyes1\t" + r(width) + "\t" + r(height) + "\t" + (view ? r(view.scale * 100) : 100) + "\t" + r(window.scrollX) + "\t" + r(window.scrollY) + "\t" + stateOf(document) + "\t" +
          count + "\t" + visited + "\t" + cut + "\t" + r(100 * drawn / (width * height)) + "\t" + foreign + "\t" + (document.hidden ? 1 : 0) + "\n" + out;
      } catch (error) { return "This page does not let its code be read."; }
    })
    """#
}
