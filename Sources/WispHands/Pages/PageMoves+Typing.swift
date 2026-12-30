// Parts of `PageMoves`: text, keys, choosing from a list, and the wheel.
extension PageMoves {
    static let typing = #"""

      let more = "", isByPage = false;
      const IS_WEBKIT = (navigator.vendor || "").indexOf("Apple") === 0;
      const setter = (type, name) => Object.getOwnPropertyDescriptor(type.prototype, name).set;
      const setValue = { input: setter(HTMLInputElement, "value"), textarea: setter(HTMLTextAreaElement, "value") };
      const sendKey = (el, type, name, code, facts) => el.dispatchEvent(new KeyboardEvent(type, Object.assign({
        key: name, code: name.length === 1 ? (/[a-z]/i.test(name) ? "Key" + name.toUpperCase() : /[0-9]/.test(name) ? "Digit" + name : "") : name, keyCode: code, which: code, charCode: type === "keypress" ? code : 0,
        bubbles: true, cancelable: true, composed: true, view: viewOf(el) }, facts)));
      const tellInput = (el, type, data, how) => el.dispatchEvent(new InputEvent(type, { bubbles: true, cancelable: type === "beforeinput", composed: true, data, inputType: how }));
      const tellChange = el => el.dispatchEvent(new Event("change", { bubbles: true }));
      const contents = el => tagOf(el) === "input" || tagOf(el) === "textarea" ? el.value : words(el, 100000);
      const editor = el => tagOf(el) === "input" || tagOf(el) === "textarea" ? null : editorOf(el);
      const wholeOf = el => { const range = el.ownerDocument.createRange(); range.selectNodeContents(el); return range; };
      const selectIn = (el, isWhole) => {
        const inner = editor(el);
        if (!inner) { if (isWhole) el.select(); return; }
        const root = inner.getRootNode(), selection = root.getSelection ? root.getSelection() : inner.ownerDocument.getSelection();
        if (!selection || (!isWhole && selection.rangeCount > 0 && inner.contains(selection.anchorNode))) return;
        const range = wholeOf(inner);
        if (!isWhole) range.collapse(false);
        selection.removeAllRanges(); selection.addRange(range);
      };
      const command = (el, name, text) => { try { return el.ownerDocument.execCommand(name, false, text); } catch (e) { return false; } };
      // The browser's own editing: pages hear of it as of real typing. Where it does nothing, the value is set as the browser would, past what the page has put in its way.
      const insert = (el, text) => {
        const old = contents(el);
        const letter = text === "" ? "" : text[text.length - 1], code = letter.toUpperCase().charCodeAt(0) || 8;
        if (letter !== "" && !editor(el)) sendKey(el, "keydown", letter, code, {});
        let told = null;
        const hears = event => { told = event; }, view = viewOf(el);
        view.addEventListener("beforeinput", hears, true);
        // Chromium edits without asking the page first, and editors that write everything themselves wait for that question.
        if (!IS_WEBKIT && !tellInput(el, "beforeinput", text === "" ? null : text, text === "" ? "deleteContentBackward" : "insertText")) { isByPage = true; return; }
        const isDone = text === "" ? command(el, "delete") : command(el, "insertText", text);
        view.removeEventListener("beforeinput", hears, true);
        // The page does it itself, and maybe only in a moment. A second time would be the text twice.
        if (told && told.defaultPrevented) isByPage = true;
        else if (!isDone && contents(el) === old) { if (editor(el)) paste(el, text); else setText(el, text, old); }
        if (letter !== "" && !editor(el)) sendKey(el, "keyup", letter, code, {});
      };
      const setText = (el, text, old) => {
        let start = null, end = null;
        try { start = el.selectionStart; end = el.selectionEnd; } catch (e) { start = null; }
        const isPart = start !== null && !ask.replaces, now = isPart ? old.slice(0, start) + text + old.slice(end) : text;
        if (now === old) return;
        setValue[tagOf(el)].call(el, now);
        if (isPart) { try { el.setSelectionRange(start + text.length, start + text.length); } catch (e) { /* it has no cursor */ } }
        tellInput(el, "input", text, "insertText");
      };
      const paste = (el, text) => {
        const data = new DataTransfer();
        data.setData("text/plain", text);
        if (!el.dispatchEvent(new ClipboardEvent("paste", { bubbles: true, cancelable: true, composed: true, clipboardData: data }))) isByPage = true;
      };
      const DATED = ["date", "time", "month", "week", "datetime-local"];
      const fits = (el, text) => { const probe = document.createElement("input"); probe.type = el.type; setValue.input.call(probe, text); return probe.value !== ""; };
      const plainText = () => { let out = ""; for (let i = 0; i < ask.text.length; i++) if (ask.text[i][0] === "t") out += ask.text[i].slice(1) + " "; return out; };
      const holds = el => { const inner = editor(el) || el, wanted = fold(plainText()); return wanted === "" ? true : foldAll(contents(inner)).includes(wanted); };
      const foldAll = text => { let out = ""; for (let i = 0; i < text.length; i += 60) out += fold(text.slice(i, i + 60)); return out; };

      const fill = el => {
        const target = editor(el) || el, type = typeOf(el), text = plainText().trim(), returns = ask.text.some(part => part[0] === "e");
        if (!isField(el)) return "noField";
        if (el.readOnly === true || attribute(el, "aria-readonly") === "true") return "dimmed";
        if (one(type, DATED.concat("number")) && text !== "" && !fits(el, text)) return "format";
        if (returns && type !== "" && el.form && opensAnother(el.form) && !ask.here) return "newTab";
        show(target);
        if (!focus(target)) return "noFocus";
        const old = contents(target);
        if (one(type, DATED)) { if (old !== text) { setValue.input.call(el, text); tellInput(el, "input", text, "insertText"); } }
        else {
          selectIn(target, ask.replaces);
          if (ask.replaces && (ask.text.length === 0 || ask.text[0][0] !== "t") && old !== "") insert(target, "");
          for (let i = 0; i < ask.text.length && target.isConnected; i++) {
            const part = ask.text[i];
            if (part[0] === "t") insert(target, part.slice(1));
            else if (part[0] === "e") { if (type !== "") tellChange(target); enter(target, {}); } else enter(target, part[0] === "s" ? { shiftKey: true } : { altKey: true });
          }
        }
        if (!editor(target) && target.isConnected && !returns) tellChange(target);
        // A field that has gone or was emptied by its own Return has done what it should.
        if (returns || !target.isConnected || text === "") return "done";
        if (holds(target) || contents(target) !== old) return "done";
        return isByPage ? "later" : "notTaken";
      };
    """#

    static let keys = #"""

      const submit = el => {
        const form = el.form;
        if (!form) return;
        const all = form.elements;
        let button = null, fields = 0;
        for (let i = 0; i < all.length; i++) {
          if (!button && (one(all[i].type, ["submit", "image"]) && one(tagOf(all[i]), ["button", "input"]))) button = all[i];
          if (one(typeOf(all[i]), TEXT_TYPES.concat("password"))) fields++;
        }
        const act = () => { if (button) { if (!isOff(button)) button.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, composed: true, view: viewOf(el) })); } else if (fields === 1) form.requestSubmit(); };
        if (opensAnother(form)) staysHere(form, act); else act();
      };
      const enter = (el, facts) => {
        const view = viewOf(el);
        // WebKit hands a form in by itself, also for a key that no keyboard has sent.
        let isPressed = false, handedIn = null;
        const hears = event => { if (event.type === "submit") handedIn = event; else if (event.target !== el) isPressed = true; };
        for (const type of ["submit", "click"]) view.addEventListener(type, hears, true);
        const isFree = sendKey(el, "keydown", "Enter", 13, facts) && sendKey(el, "keypress", "Enter", 13, facts);
        if (isFree && !isPressed && !handedIn && el.isConnected) enterFreely(el, facts);
        for (const type of ["submit", "click"]) view.removeEventListener(type, hears, true);
        if (handedIn) more = handedIn.defaultPrevented ? "took" : "goes"; else if (!isFree) more = "took";
        if (el.isConnected) sendKey(el, "keyup", "Enter", 13, facts);
      };
      const enterFreely = (el, facts) => {
        const tag = tagOf(el), breaks = facts.shiftKey === true || facts.altKey === true;
        if (tag === "textarea") command(el, "insertText", "\n") || setText(el, "\n", el.value);
        else if (editor(el)) command(el, breaks ? "insertLineBreak" : "insertParagraph");
        else if (tag === "input" && !one(typeOf(el), ["button", "submit", "reset", "image", "checkbox", "radio"])) submit(el);
        else if (el.matches("a[href],button,summary,input")) click(el, 1);
      };
      const escape = el => {
        const isFree = sendKey(el, "keydown", "Escape", 27, {});
        if (el.isConnected) sendKey(el, "keyup", "Escape", 27, {});
        const all = isFree ? document.querySelectorAll("dialog:modal") : [], open = all[all.length - 1];
        if (open && open.dispatchEvent(new Event("cancel", { cancelable: true }))) open.close();
      };
      const SCROLLING = { ArrowDown: [0, 40], ArrowUp: [0, -40], ArrowLeft: [-40, 0], ArrowRight: [40, 0], PageDown: [0, 0.85], PageUp: [0, -0.85], End: [0, 1e7], Home: [0, -1e7], " ": [0, 0.85] };
      // What the page does not take itself, the browser would do. Of that only what is certain.
      const pressKey = el => {
        const name = ask.key, isText = isField(el);
        const kindOf = typeOf(el), isBox = one(kindOf, ["checkbox", "radio"]), isPress = !isText && el.matches("button,summary,[role=button],input");
        if (tagOf(el) === "select" || kindOf === "file") return "menu";
        if (name === "Enter") {
          const link = linkOf(el), form = isText && el.form;
          if (!ask.here && ((link && opensAnother(link)) || (form && opensAnother(form)))) return "newTab";
          if (kindOf !== "" && isText) tellChange(el);
          enter(el, ask.shift ? { shiftKey: true } : {});
          return "done";
        }
        if (name === "Escape") { escape(el); return "done"; }
        const isFree = sendKey(el, "keydown", name, ask.code, ask.shift ? { shiftKey: true } : {});
        let state = "done";
        if (isFree && el.isConnected) {
          if (isText && name.length === 1) insert(el, name);
          else if (isText && one(name, ["Backspace", "Delete"])) command(el, name === "Delete" ? "forwardDelete" : "delete");
          else if (isText) state = "noKey";
          else if (name === " " && (isPress || isBox)) click(el, 1);
          else if (SCROLLING[name] && !isBox) { const [x, y] = SCROLLING[name]; move(el, x, Math.abs(y) < 1 ? y * window.innerHeight : y); }
          else if (name.length > 1) state = "noKey";
        }
        if (el.isConnected) sendKey(el, "keyup", name, ask.code, ask.shift ? { shiftKey: true } : {});
        return state;
      };
    """#

    static let choosing = #"""

      const choose = el => {
        if (tagOf(el) !== "select") return "noField";
        const wanted = fold(ask.title);
        let at = -1;
        for (let i = 0; i < el.options.length; i++) if (fold(el.options[i].label || el.options[i].text) === wanted && clean(el.options[i].text, 400) !== "") { at = i; if (!el.options[i].disabled) break; }
        if (at < 0) return "noOption";
        const option = el.options[at];
        if (option.disabled || (tagOf(up(option)) === "optgroup" && up(option).disabled)) return "dimmed";
        show(el); focus(el);
        if (el.selectedIndex === at) return "done";
        if (el.multiple) option.selected = true; else setter(HTMLSelectElement, "selectedIndex").call(el, at);
        el.dispatchEvent(new Event("input", { bubbles: true, composed: true })); tellChange(el);
        return !el.isConnected || el.selectedIndex === at || option.selected ? "done" : "notTaken";
      };
      const selectAll = el => {
        if (!isField(el)) return "noField";
        const target = editor(el) || el;
        if (!focus(target)) return "noFocus";
        selectIn(target, true);
        return "done";
      };
      const canMove = (el, x, y) => {
        const style = styleOf(el), isPage = el === el.ownerDocument.scrollingElement;
        const free = value => isPage ? value !== "hidden" && value !== "clip" : value === "auto" || value === "scroll" || value === "overlay";
        const down = el.scrollHeight - el.clientHeight, right = el.scrollWidth - el.clientWidth;
        return (y > 0 && free(style.overflowY) && el.scrollTop < down - 1) || (y < 0 && free(style.overflowY) && el.scrollTop > 0) ||
          (x > 0 && free(style.overflowX) && el.scrollLeft < right - 1) || (x < 0 && free(style.overflowX) && el.scrollLeft > 0);
      };
      const move = (el, x, y) => {
        for (let near = el, i = 0; near && i < 80; near = around(near), i++) {
          if (!canMove(near, x, y)) continue;
          const top = near.scrollTop, left = near.scrollLeft;
          near.scrollBy({ left: x, top: y, behavior: "instant" });
          // A page that nobody sees draws nothing, and hears of its scrolling only when it does.
          if (document.hidden) (near === near.ownerDocument.scrollingElement ? near.ownerDocument : near).dispatchEvent(new Event("scroll", { bubbles: near === near.ownerDocument.scrollingElement }));
          return Math.abs(near.scrollTop - top) + Math.abs(near.scrollLeft - left);
        }
        return 0;
      };
      const scroll = el => {
        const isFree = el.dispatchEvent(new WheelEvent("wheel", Object.assign({ bubbles: true, cancelable: true, composed: true, view: viewOf(el), deltaX: ask.right, deltaY: ask.down }, middle(el))));
        more = isFree ? String(Math.round(move(el, ask.right, ask.down))) : "page";
        return "done";
      };
    """#
}
