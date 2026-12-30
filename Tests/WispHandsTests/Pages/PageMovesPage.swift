/// A made-up page with the kinds of controls that real ones have. `log` holds what the page itself has noticed.
enum PageMovesPage {
    static let html = #"""
    <!doctype html><html><head><title>Shop</title><style>body { margin: 0; font: 16px sans-serif } input, button, select, textarea { height: 24px } .row { height: 40px }
    #modal { display: none } #modal.open { display: block } #box { width: 300px; height: 100px; overflow: auto } #inside { height: 1000px }
    .toggle input { position: absolute; opacity: 0 } #cover { position: absolute; left: 0; top: 600px; width: 300px; height: 40px; background: gray } #under { position: absolute; left: 10px; top: 605px }</style></head><body>
    <div class="row"><label for="plain">Name</label> <input id="plain" value="old"></div>
    <div class="row"><label for="controlled">City</label> <input id="controlled"></div>
    <div class="row"><label for="fixed">Fixed</label> <input id="fixed" value="stays"></div>
    <div class="row"><textarea id="area" aria-label="Notes" cols="40"></textarea></div>
    <div class="row" id="editor" contenteditable="true" role="textbox" aria-label="Message"></div>
    <div class="row" id="own" contenteditable="true" role="textbox" aria-label="Own editor"></div>
    <div class="row"><select id="size" aria-label="Size"><option>Small</option><option disabled>Middle</option><option value="l">Large</option></select></div>
    <div class="row"><button id="add"><span>Add to <b>cart</b></span></button> <button id="off" disabled>Buy now</button> <button id="hard">Only by hand</button> <div id="pointer" role="button" tabindex="0" style="display:inline-block">Menu</div></div>
    <div class="row"><label class="toggle"><input type="checkbox" id="news"><span>Send me news</span></label></div>
    <div class="row"><input type="password" id="secret" aria-label="Password" value="hidden"> <input type="date" id="day" aria-label="Day"> <input id="read" readonly aria-label="Read only" value="x"></div>
    <div class="row"><form id="search"><input id="q" aria-label="Search"><button id="go" type="submit">Go</button></form></div>
    <div class="row"><a id="link" href="#there">Next page</a> <a id="blank" href="page://one/other" target="_blank">New tab</a> <a id="mail" href="mailto:a@b.example">Mail us</a> <input type="file" id="file" aria-label="Upload"></div>
    <div id="host"></div><div id="box"><div id="inside">much</div></div><button id="under">Below</button><div id="cover">Cookies</div><div id="modal">Added</div><iframe id="frame" style="position:absolute;left:400px;top:0;width:300px;height:100px;border:0"></iframe>
    <script>
      const log = [], $ = id => document.getElementById(id);
      const note = (id, types) => types.forEach(type => $(id).addEventListener(type, e => log.push(id + ":" + type)));
      // As React keeps a field: what a script sets is taken for its own, and only what differs from that when an event comes counts.
      const keep = (id, takes) => {
        const own = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value"), el = $(id);
        let state = own.get.call(el), known = state;
        Object.defineProperty(el, "value", { configurable: true, get() { return own.get.call(this); }, set(v) { known = "" + v; own.set.call(this, v); } });
        document.addEventListener("input", e => {
          if (e.target !== el) return;
          const now = own.get.call(el);
          if (now === known) return;
          known = now;
          if (takes) { state = now; log.push(id + "=" + state); } else el.value = state;
        });
      };
      keep("controlled", true); keep("fixed", false);
      note("plain", ["keydown", "beforeinput", "input", "keyup", "change", "focus", "focusin"]);
      $("add").addEventListener("click", e => { log.push("add"); $("modal").classList.add("open"); });
      $("hard").addEventListener("click", e => { if (e.isTrusted) log.push("hard"); });
      $("pointer").addEventListener("pointerdown", e => { log.push("pointer:" + e.pointerType + e.button); $("pointer").setAttribute("aria-expanded", "true"); });
      note("size", ["input", "change"]); note("news", ["click", "change"]); note("secret", ["focus", "click", "input"]);
      $("search").addEventListener("submit", e => { e.preventDefault(); log.push("submit:" + $("q").value); });
      $("area").addEventListener("keydown", e => { if (e.key === "Enter" && !e.shiftKey && window.isChat) { e.preventDefault(); log.push("sent:" + $("area").value); $("area").value = ""; } });
      // An editor that does everything itself, a moment later.
      $("own").addEventListener("beforeinput", e => { e.preventDefault(); const text = e.data; if (text) setTimeout(() => { $("own").textContent += text; }, 30); });
      const shadow = $("host").attachShadow({ mode: "open" });
      shadow.innerHTML = "<button>In the shadow</button><input aria-label='Deep field'>";
      shadow.querySelector("button").addEventListener("click", () => log.push("shadow"));
      $("frame").contentDocument.body.innerHTML = "<button style='margin:20px'>In the frame</button>";
      $("frame").contentDocument.querySelector("button").addEventListener("click", () => log.push("frame"));
    </script></body></html>
    """#
}
