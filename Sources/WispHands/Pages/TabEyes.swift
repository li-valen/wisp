/// The fourth script that Wisp runs in a page: what there is to act on in a tab that accessibility does not reach, because it lies on another desktop or behind another tab.
/// The same every time, and it only reads. What stands in a password field never goes along.
enum TabEyes {
    static let source = ["(function (ask) {\n  \"use strict\";", PageMoves.basics, PageMoves.naming, kinds, walk].joined(separator: "\n")

    /// Things as accessibility calls them, so that everything behind this knows only one language.
    private static let kinds = #"""

      const ROLES = { button: "AXButton", link: "AXLink", checkbox: "AXCheckBox", switch: "AXCheckBox/AXSwitch", radio: "AXRadioButton", tab: "AXRadioButton/AXTabButton", menuitem: "AXMenuItem",
        menuitemcheckbox: "AXMenuItem", menuitemradio: "AXMenuItem", option: "AXMenuItem", slider: "AXSlider", dialog: "AXGroup/AXApplicationDialog", alertdialog: "AXGroup/AXApplicationAlertDialog" };
      const TYPES = { button: "AXButton", submit: "AXButton", reset: "AXButton", image: "AXButton", file: "AXButton", color: "AXButton", checkbox: "AXCheckBox", radio: "AXRadioButton",
        range: "AXSlider", password: "AXTextField/AXSecureTextField", search: "AXTextField/AXSearchField", hidden: "" };
      const roleOf = (el, tag) => {
        if (el.isContentEditable === true) return editorOf(el) === el ? "AXTextArea" : "";
        const role = attribute(el, "role");
        if (tag === "input") {
          const type = typeOf(el);
          if (type === "checkbox" && role === "switch") return ROLES.switch;
          if (TYPES[type] !== undefined) return TYPES[type];
          return role === "combobox" || el.list ? "AXComboBox" : role === "searchbox" ? TYPES.search : "AXTextField";
        }
        if (tag === "textarea") return "AXTextArea";
        if (tag === "select") return "AXPopUpButton";
        if (ROLES[role]) return ROLES[role];
        if (tag === "button" || tag === "summary") return "AXButton";
        if ((tag === "a" || tag === "area") && el.href) return "AXLink";
        if (tag === "dialog") return "AXGroup/AXApplicationDialog";
        if (tag === "img" && attribute(el, "alt") !== "") return "AXImage";
        return "";
      };
      const nameOf = (el, role) => {
        const own = attribute(el, "aria-label") || labelledBy(el);
        if (own.trim() !== "") return own;
        if (/^AX(TextField|TextArea|ComboBox|PopUpButton|Slider)/.test(role)) return labelOf(el) || attribute(el, "title");
        if (tagOf(el) === "input") return one(typeOf(el), ["button", "submit", "reset", "image"]) ? el.value || attribute(el, "alt") || (typeOf(el) === "submit" ? "Submit" : "") : labelOf(el) || attribute(el, "title");
        if (role === "AXImage") return attribute(el, "alt");
        if (role.indexOf("AXGroup") === 0) return "";
        return words(el, 300).trim() || attribute(el, "title");
      };
      const valueOf = (el, role) => {
        if (role.indexOf("Secure") > 0) return "";
        if (role === "AXPopUpButton") { const chosen = el.options[el.selectedIndex]; return chosen ? chosen.label || chosen.text : ""; }
        if (/^AX(CheckBox|RadioButton)/.test(role) || (role === "AXMenuItem" && attribute(el, "aria-checked") !== "")) return el.checked === true || attribute(el, "aria-checked") === "true" ? "1" : "0";
        if (role === "AXTextArea" && tagOf(el) !== "textarea") return words(el, 2000);
        if (/^AX(TextField|TextArea|ComboBox|Slider)/.test(role)) return typeof el.value === "string" ? el.value : attribute(el, "aria-valuenow");
        return "";
      };
    """#

    /// One line for each: how deep it lies, its way down, what it is, its state, its place, its name, its value, and an example of what to type.
    private static let walk = #"""

      const active = (() => { let el = document.activeElement; for (let i = 0; el && i < 20; i++) { const inner = tagOf(el) === "iframe" ? insideFrame(el) : shadow(el), deeper = inner && inner.activeElement; if (!deeper || deeper === el) break; el = deeper; } return el; })();
      const started = +new Date(), r = value => Math.round(value * 10) / 10;
      let out = "", count = 0, wasCut = 0;
      const tell = (depth, path, role, flags, place, name, value, example) => {
        const line = depth + "\t" + path + "\t" + role + "\t" + flags + "\t" + r(place.x) + "\t" + r(place.y) + "\t" + r(place.w) + "\t" + r(place.h) + "\t" + clean(name, 200) + "\t" + clean(value, 400) + "\t" + clean(example, 900) + "\n";
        if (out.length + line.length > ask.limit) { wasCut = 1; return; }
        out += line; count++;
      };
      const seen = place => place.w > 0 && place.h > 0 && place.x < window.innerWidth && place.y < window.innerHeight && place.x + place.w > 0 && place.y + place.h > 0;
      const visit = (el, path, depth, left, top, isInside, hand) => {
        if (wasCut || (count % 32 === 31 && +new Date() - started > ask.milliseconds)) { wasCut = 1; return; }
        const tag = tagOf(el);
        if (one(tag, SILENT) || tag === "head" || depth > 200) return;
        const style = styleOf(el), edge = box(el), place = { x: edge.left + left, y: edge.top + top, w: edge.width, h: edge.height };
        if (style.display === "none" || (style.opacity === "0" && tag !== "input")) return;
        const isVisible = style.visibility === "visible" && seen(place), pointer = style.cursor === "pointer";
        let role = isInside ? "" : roleOf(el, tag), inner = depth, inControl = isInside;
        // Many pages draw a button as a plain box.
        if (role === "" && !isInside && isVisible && ((pointer && !hand) || attributeOf.call(el, "onclick") !== null) && tag !== "label" && tag !== "body" && place.h < 200 && !el.querySelector("a[href],button,input,select,textarea,[role=button]") && clean(words(el, 80), 61).length < 60) role = "AXButton";
        if (role !== "" && isVisible) {
          const isText = /^AX(Text|Combo)/.test(role), flags = (isOff(el) || el.readOnly === true ? "d" : "") + (el === active ? "f" : "") + (attribute(el, "aria-selected") === "true" ? "s" : "") + (isText && el.isContentEditable !== true && el.selectionStart === 0 && el.value !== "" && el.selectionEnd === el.value.length ? "a" : "");
          tell(depth, path, role, flags, place, nameOf(el, role), valueOf(el, role), role === "AXLink" ? "" + (el.href || "") : isText ? attribute(el, "placeholder") || attribute(el, "aria-placeholder") : attribute(el, "title"));
          inner++;
          if (role.indexOf("AXGroup") !== 0) inControl = true;
        } else if (!isInside && isVisible && tag !== "html" && tag !== "body" && el.childElementCount > 1) {
          tell(depth, path, "AXGroup", "", place, "", "", "");
          inner++;
        }
        if (one(tag, ["select", "textarea", "svg", "canvas", "video"]) || el.isContentEditable === true) return;
        if (tag === "iframe") {
          const page = insideFrame(el);
          if (page) visit(rootOf(page), path + ".f", inner, place.x + el.clientLeft, place.y + el.clientTop, false, false);
          return;
        }
        const enter = (parent, way) => {
          let index = 0;
          for (let n = first(parent); n; n = next(n)) {
            if (kind(n) === 1) visit(n, way + (way === "" ? "" : ".") + index++, inner, left, top, inControl, pointer);
            else if (kind(n) === 3 && !inControl && isVisible) { const text = clean(textOf(n), 300); if (text !== "") tell(inner, "", "AXStaticText", "", place, "", text, ""); }
          }
        };
        const hidden = shadow(el);
        if (hidden) enter(hidden, path === "" ? "s" : path + ".s");
        enter(el, path);
      };
      try {
        visit(rootOf(document), "", 0, 0, 0, false, false);
        const isLoading = document.readyState !== "complete";
        return "tab1\t" + count + "\t" + wasCut + "\t" + (document.hidden ? 1 : 0) + "\t" + (document.hasFocus() ? 1 : 0) + "\t" + (isLoading ? 1 : 0) + "\t" + r(window.innerWidth) + "\t" + r(window.innerHeight) + "\t" +
          r(window.screenX) + "\t" + r(window.screenY) + "\t" + r(window.outerWidth) + "\t" + r(window.outerHeight) + "\t" + clean(window.location.href, 2000) + "\t" + clean(document.title, 300) + "\n" + out;
      } catch (error) { return "This page does not let itself be read."; }
    })
    """#
}
