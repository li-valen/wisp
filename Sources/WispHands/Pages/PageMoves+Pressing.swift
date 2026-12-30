// Parts of `PageMoves`: clicks, and what a step answers.
extension PageMoves {
    /// The whole row of events that a mouse sets off, because some pages listen to the first of them and others to the last.
    static let pressing = #"""

      const FOCUSABLE = "a[href],button,input,select,textarea,summary,iframe,[tabindex],[contenteditable]";
      // While its window has no keys, a browser moves the focus and tells the page nothing.
      const focus = el => {
        const old = active();
        if (old === el) return true;
        let isTold = false;
        const hears = () => { isTold = true; };
        el.addEventListener("focus", hears, true);
        el.focus({ preventScroll: true });
        el.removeEventListener("focus", hears, true);
        const now = active(), has = now === el || el.contains(now);
        if (has && !isTold) {
          if (old && old !== document.body && old.isConnected) { old.dispatchEvent(new FocusEvent("blur", { composed: true, relatedTarget: el })); old.dispatchEvent(new FocusEvent("focusout", { bubbles: true, composed: true, relatedTarget: el })); }
          el.dispatchEvent(new FocusEvent("focus", { composed: true, relatedTarget: old })); el.dispatchEvent(new FocusEvent("focusin", { bubbles: true, composed: true, relatedTarget: old }));
        }
        return has;
      };
      const middle = el => { const edge = box(el); return { clientX: edge.left + edge.width / 2, clientY: edge.top + edge.height / 2 }; };
      const isSeen = el => { const p = placeOf(el), x = p.x + p.w / 2, y = p.y + p.h / 2; return x >= 0 && y >= 0 && x <= window.innerWidth && y <= window.innerHeight; };
      const show = el => { if (!isSeen(el)) el.scrollIntoView({ block: "center", inline: "nearest", behavior: "instant" }); };
      const send = (el, type, more) => {
        const isPointer = type.startsWith("pointer"), stays = type.endsWith("enter");
        const facts = Object.assign({ bubbles: !stays, cancelable: !stays, composed: true, view: viewOf(el), button: 0, buttons: 0, detail: 0 }, middle(el), more,
          isPointer ? { pointerId: 1, pointerType: "mouse", isPrimary: true, detail: 0 } : {});
        return el.dispatchEvent(isPointer ? new PointerEvent(type, facts) : new MouseEvent(type, facts));
      };
      const click = (el, count) => {
        const hit = tagOf(el) === "input" || tagOf(el) === "select" ? null : under(placeOf(el).x + box(el).width / 2, placeOf(el).y + box(el).height / 2);
        const inner = hit && el.contains(hit) ? hit : el;
        if (count === 1) for (const type of ["pointerover", "pointerenter", "mouseover", "mouseenter", "pointermove", "mousemove"]) send(inner, type, {});
        send(inner, "pointerdown", { buttons: 1 });
        if (send(inner, "mousedown", { buttons: 1, detail: count })) {
          let near = inner;
          while (near && !near.matches(FOCUSABLE)) near = around(near);
          if (near && near.isConnected && !isOff(near)) focus(near);
        }
        if (!inner.isConnected) return;
        send(inner, "pointerup", {}); send(inner, "mouseup", { detail: count });
        if (!inner.isConnected) return;
        let handedIn = null;
        const hears = event => { handedIn = event; }, view = viewOf(el);
        view.addEventListener("submit", hears, true);
        const isFree = send(inner, "click", { detail: count });
        view.removeEventListener("submit", hears, true);
        // A page that keeps the browser from doing what it would do has taken it on itself.
        if (handedIn ? !handedIn.defaultPrevented : isFree && isForElsewhere(inner)) more = "goes"; else if (handedIn || !isFree) more = "took";
      };
      // Whether the browser now loads something else, which may take a while to show.
      const isForElsewhere = el => {
        const link = linkOf(el);
        return link !== null && one(link.protocol, ["http:", "https:", "file:"]) && attributeOf.call(link, "download") === null && link.href.split("#")[0] !== window.location.href.split("#")[0];
      };
      const linkOf = el => { for (let near = el, i = 0; near && i < 12; near = around(near), i++) if (one(tagOf(near), ["a", "area"]) && near.href) return near; return null; };
      const opensAnother = el => {
        const base = document.querySelector("base[target]"), target = (attribute(el, "target") || (base ? attribute(base, "target") : "")).toLowerCase();
        return target !== "" && !one(target, ["_self", "_parent", "_top"]) && !(window.frames[target] && target !== "_blank");
      };
      // A browser lets no script open a tab. Where nobody can click for real, the page comes into this one.
      const staysHere = (el, act) => {
        const old = attributeOf.call(el, "target");
        el.setAttribute("target", "_self");
        try { act(); } finally { if (old === null) el.removeAttribute("target"); else el.setAttribute("target", old); }
      };
      const press = el => {
        if (tagOf(el) === "select") return "menu";
        if (typeOf(el) === "file") return "file";
        const link = linkOf(el), another = link && opensAnother(link);
        if (link && link.protocol && !one(link.protocol, ["http:", "https:", "file:", "javascript:", "blob:", "page:"])) return "outside";
        if (another && !ask.here) return "newTab";
        show(el);
        const act = () => { click(el, 1); if (ask.twice && el.isConnected) { click(el, 2); send(el, "dblclick", { detail: 2 }); } };
        if (another) staysHere(link, act); else act();
        return "done";
      };
    """#

    /// The end of the function. One line: the state, how the page looked before and after, and a number or word more.
    static let answers = #"""

      const run = el => {
        switch (ask.act) {
        case "press": return press(el);
        case "fill": return fill(el);
        case "key": return pressKey(el);
        case "choose": return choose(el);
        case "all": return selectAll(el);
        case "scroll": return scroll(el);
        case "show": el.scrollIntoView({ block: "center", inline: "nearest", behavior: "instant" }); return "done";
        case "focus": show(el); return focus(el) ? "done" : "noFocus";
        case "holds": return holds(el) ? "done" : "notTaken";
        case "back": window.history.back(); return "done";
        case "forward": window.history.forward(); return "done";
        case "reload": window.location.reload(); return "done";
        }
        return "unknown";
      };
      const FREE = ["look", "scroll", "show", "holds", "back", "forward", "reload"];
      const answer = (state, one, other, more) => "deed1\t" + state + "\t" + one + "\t" + other + "\t" + more;
      try {
        if (markOf(window.location.href) !== ask.page) return "this is another page";
        if (ask.act === "look") return answer("done", "", print(null), "");
        const isFree = one(ask.act, FREE);
        if (!isFree && isRiddle()) return answer("human", "", "", "");
        const el = ask.act === "scroll" && ask.path === null && ask.x === null ? rootOf(document) : found();
        if (typeof el === "string") return answer(el, "", "", "");
        if (typeOf(el) === "password" && !isFree) return answer("password", "", "", "");
        if (!isFree && isOff(el)) return answer("dimmed", "", "", "");
        const looked = isFree ? "" : print(null), state = run(el), isDone = state === "done" || state === "later";
        return answer(state, looked, isFree || !isDone ? "" : print(null), more);
      } catch (error) {
        // Not its words: page code can put anything into an error.
        return answer("trouble", "", "", "");
      }
    })
    """#
}
