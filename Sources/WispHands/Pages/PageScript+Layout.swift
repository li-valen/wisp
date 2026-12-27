// A part of `PageScript`: why something is where it is.
extension PageScript {
    /// Size, place, the room on each side, and the styles that say something.
    static let layout = #"""

      const round = value => Math.round(value * 10) / 10;
      const number = text => { const value = +slice(text, 0, text.length - 2); return value === value ? value : 0; };
      // Each with the value that says nothing.
      const COMMON = ["float", "none", "margin", "0px", "padding", "0px", "border-width", "0px", "min-width", "auto", "max-width", "none",
        "min-height", "auto", "max-height", "none", "text-align", "start", "vertical-align", "baseline", "white-space", "normal", "overflow", "visible",
        "transform", "none", "translate", "none", "scale", "none", "rotate", "none", "z-index", "auto", "opacity", "1", "visibility", "visible",
        "pointer-events", "auto", "direction", "ltr", "writing-mode", "horizontal-tb", "background-color", "rgba(0, 0, 0, 0)"];
      const OWN = ["box-sizing", "", "font-size", "", "font-weight", "", "font-family", "", "line-height", "", "color", "", "cursor", "auto"];
      const FLEX = ["flex-direction", "", "flex-wrap", "nowrap", "justify-content", "normal", "align-items", "normal", "align-content", "normal", "gap", "normal"];
      const GRID = ["grid-template-columns", "none", "grid-template-rows", "none", "justify-items", "normal", "align-items", "normal",
        "justify-content", "normal", "align-content", "normal", "gap", "normal"];
      const ITEM = ["flex", "0 1 auto", "align-self", "auto", "justify-self", "auto", "order", "0", "grid-column", "auto", "grid-row", "auto"];
      const PLACED = ["top", "auto", "right", "auto", "bottom", "auto", "left", "auto"];
      const stylesOf = (el, isTarget) => {
        const style = styleOf(el), parent = around(el), outer = parent && low(styleOf(parent).getPropertyValue("display"));
        const display = style.getPropertyValue("display"), position = style.getPropertyValue("position");
        let out = "display " + styleText(display, 60);
        const add = list => {
          for (let i = 0; i < list.length; i += 2) {
            const value = style.getPropertyValue(list[i]);
            if (value !== "" && value !== list[i + 1] && !(list[i + 1] === "auto" && value === "0px" && at(list[i], 0, "min-"))) {
              out += "; " + list[i] + " " + styleText(value, 120);
            }
          }
        };
        if (position !== "static") { out += "; position " + styleText(position, 60); add(PLACED); }
        add(COMMON);
        if (has(display, "flex")) add(FLEX);
        if (has(display, "grid")) add(GRID);
        if (outer && (has(outer, "flex") || has(outer, "grid"))) add(ITEM);
        if (isTarget) add(OWN);
        return out;
      };
      const sizeOf = el => { const edge = box(el); return round(edge.width) + "x" + round(edge.height) + " at " + round(edge.left) + "," + round(edge.top); };
      const offsetParentOf = getter(HTMLElement, "offsetParent");
      // The box that an element is laid out in: the element around it that has one, or what it is placed against.
      const holder = el => {
        const position = styleOf(el).getPropertyValue("position");
        if (position === "fixed") return { words: "the visible part", left: 0, top: 0, right: window.innerWidth, bottom: window.innerHeight };
        let parent = around(el);
        if (position === "absolute" && el instanceof HTMLElement) parent = offsetParentOf(el) || parent;
        else while (parent && styleOf(parent).getPropertyValue("display") === "contents") parent = around(parent);
        if (!parent) return null;
        const outer = box(parent), style = styleOf(parent);
        const edge = side => number(style.getPropertyValue("border-" + side + "-width")) +
          (position === "absolute" ? 0 : number(style.getPropertyValue("padding-" + side)));
        return { words: "<" + tagOf(parent) + ">", left: outer.left + edge("left"), top: outer.top + edge("top"),
          right: outer.right - edge("right"), bottom: outer.bottom - edge("bottom") };
      };
      // How much room is left on each side. That answers most questions about what is not centered.
      const roomAround = el => {
        const inner = box(el), outer = holder(el);
        return outer ? "; room to the edges of " + outer.words + ": left " + round(inner.left - outer.left) + ", right " + round(outer.right - inner.right) +
          ", above " + round(inner.top - outer.top) + ", below " + round(outer.bottom - inner.bottom) : "";
      };
      const pseudo = (el, name) => {
        const style = styleOf(el, name), content = style.getPropertyValue("content");
        if (content === "none" || content === "normal" || content === "") return "";
        const say = property => styleText(style.getPropertyValue(property), 60);
        return "\n  " + name + " content " + clean(styleText(content, 40), 40) + ", display " + say("display") + ", position " + say("position") +
          ", " + say("width") + " x " + say("height") + ", margin " + say("margin");
      };
      const describe = (el, isTarget) => openTag(el, isTarget ? 1200 : 300) + "\n  " + sizeOf(el) + (isTarget ? roomAround(el) : "") + "\n  " +
        stylesOf(el, isTarget) + pseudo(el, "::before") + pseudo(el, "::after");
    """#
}
