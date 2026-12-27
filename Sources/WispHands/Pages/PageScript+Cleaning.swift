import WispHandsCore

// Parts of `PageScript`: what is private in a page, and how it is taken out.
extension PageScript {
    /// Names from `PageSecrets` as they stand in the script.
    private static func list(_ names: [String]) -> String { names.map { "\"\($0)\"" }.joined(separator: ", ") }

    /// Names and values that sign somebody in.
    static let secrets = #"""

      const SECRET_PARTS = [\#(list(PageSecrets.parts))], SECRET_WORDS = [\#(list(PageSecrets.words))];
      const OFTEN_HARMLESS = [\#(list(PageSecrets.oftenHarmless))];
      const isSecretName = (name, value) => {
        const small = low(name);
        if (value === "") return false;
        for (let i = 0; i < SECRET_PARTS.length; i++) if (has(small, SECRET_PARTS[i])) return true;
        let last = "";
        for (let i = 0; i < small.length; i++) last = isOneOf(small[i], ["-", "_", ".", ":"]) ? "" : last + small[i];
        return isOneOf(last, SECRET_WORDS) || (value.length >= \#(PageSecrets.shortestKey) && isOneOf(last, OFTEN_HARMLESS));
      };
      const sort = c => c >= "0" && c <= "9" ? 1 : c >= "a" && c <= "z" ? 2 : c >= "A" && c <= "Z" ? 3 : 0;
      // A long run of letters and digits that change places all the time, as in a key. "iphone15promax2024" and names with dashes stay.
      const looksLikeKey = (text, least = 20) => {
        let length = 0, changes = 0, digits = 0, before = 0;
        for (let i = 0; i <= text.length; i++) {
          const now = i < text.length ? sort(text[i]) : 0;
          if (now === 0) {
            if (length >= least && digits > 0 && changes >= length * 0.35) return true;
            length = changes = digits = 0;
          } else {
            length++;
            if (now === 1) digits++;
            if (before !== 0 && now !== before) changes++;
          }
          before = now;
        }
        return false;
      };
    """#

    /// Texts, addresses and attributes without them.
    static let cleaning = #"""

      // One line, without control characters and halves of characters, which would not survive the way to Wisp.
      const clean = (text, max, keepsKeys) => {
        let out = "", word = "";
        const put = () => {
          if (word !== "") out += (out === "" ? "" : " ") + (!keepsKeys && looksLikeKey(word, 32) ? GONE : word);
          word = "";
        };
        for (let i = 0; i < text.length; i++) {
          let c = text[i];
          if (c <= " " || c === "\u00a0" || (c >= "\u007f" && c <= "\u009f") || c === "\u2028" || c === "\u2029") { put(); continue; }
          if (c >= "\ud800" && c <= "\udfff") {
            const pair = i + 1 < text.length ? text[i + 1] : "";
            const isWhole = c <= "\udbff" && pair >= "\udc00" && pair <= "\udfff";
            c = isWhole ? c + pair : "\ufffd";
            if (isWhole) i++;
          }
          if (c === '"') c = "'"; else if (c === "<") c = "&lt;";
          if (c === "d" && at(text, i, "data:") && !keepsPlainData(text, i)) { word += "data:" + GONE; i = endOfData(text, i) - 1; continue; }
          word += c;
          if (out.length + word.length > max) { put(); return out.length > max ? slice(out, 0, max) + GONE : out + GONE; }
        }
        put();
        return out;
      };
      const endOfData = (text, i) => { while (i < text.length && !isOneOf(text[i], [")", " ", '"', "'"])) i++; return i; };
      const keepsPlainData = (text, i) => endOfData(text, i) - i < 24;

      const isPart = (text, i) => isOneOf(text[i], ["?", "#", "&", ";"]) ? 1 : encoded(text, i, ["3f", "23", "26"]);
      const isEqual = (text, i) => text[i] === "=" ? 1 : encoded(text, i, ["3d"]);
      const encoded = (text, i, codes) => text[i] === "%" && i + 2 < text.length && isOneOf(low(text[i + 1] + text[i + 2]), codes) ? 3 : 0;

      // An address without sign-ins and tokens, wherever they hide: in front of the host, in the path, behind "?" or "#".
      const address = value => {
        const text = clean(value, 2000, true), small = low(slice(text, 0, 12));
        if (at(small, 0, "javascript:")) return "javascript:" + GONE;
        if (at(small, 0, "data:")) return slice(text, 0, 5) + GONE;
        let out = "", part = "", name = null, start = 0;
        for (let i = 0; i + 3 <= text.length; i++) {
          if (!at(text, i, "://")) { if (isPart(text, i)) break; continue; }
          let host = i + 3, end = host;
          while (end < text.length && !isOneOf(text[end], ["/", "?", "#"])) { if (text[end] === "@") host = end + 1; end++; }
          out = slice(text, 0, i + 3);
          start = host;
          break;
        }
        const put = () => {
          out += name === null ? (looksLikeKey(part) ? GONE : part) : isSecretName(name, part) || looksLikeKey(part) ? GONE : part;
          part = "";
        };
        for (let i = start; i < text.length;) {
          const cut = isPart(text, i), equal = name === "" ? isEqual(text, i) : 0;
          if (cut) { put(); name = ""; out += slice(text, i, i + cut); i += cut; }
          else if (equal) { name = part === "" ? "=" : part; out += part + slice(text, i, i + equal); part = ""; i += equal; }
          else if (text[i] === "/" && name === null) { put(); out += "/"; i++; }
          else { part += text[i]; i++; }
        }
        put();
        return out.length > 400 ? slice(out, 0, 400) + GONE : out;
      };

      // The value of a style. An address can hold a key, and nobody needs to know which picture it is.
      const styleText = (value, max) => {
        let out = "";
        for (let i = 0; i < value.length && out.length <= 2 * max; i++) {
          if (at(value, i, "://") || at(value, i, "url(") || at(value, i, "URL(") || at(value, i, "image-set(")) return clean(out, max, true) + GONE;
          out += value[i];
        }
        return clean(out, max, true);
      };
      // "/invite?code=..." is one as well.
      const isAddress = value => has(value, "://") || (has(value, "?") && has(value, "="));

      const ADDRESSES = ["href", "src", "action", "formaction", "poster", "cite", "data", "xlink:href", "background", "ping"];
      const NAMES = ["class", "id", "for", "name", "aria-labelledby", "aria-describedby", "aria-controls", "slot", "part"];
      const PRESSED = ["button", "submit", "reset", "checkbox", "radio"];
      const isOpenValue = (el, tag) => {
        const type = low(attribute(el, "type"));
        if (type === "password" || isSecretName(attribute(el, "name"), attribute(el, "value"))) return false;
        return isOneOf(tag, ["option", "li", "button", "progress", "meter"]) || (tag === "input" && isOneOf(type, PRESSED));
      };
      const valueOf = (el, tag, name, value) => {
        if (value === "") return "";
        if (at(name, 0, "on") || isOneOf(name, ["srcdoc", "integrity", "srcset", "imagesrcset"]) || isSecretName(name, value)) return GONE;
        // What somebody typed can be in "value", because some pages write it back there, also of elements that a page has made up.
        if (name === "value" && !isOpenValue(el, tag)) return GONE;
        if (tag === "meta" && name === "content") {
          return isSecretName(attribute(el, "name") + attribute(el, "property"), value) ? GONE : clean(isAddress(value) ? address(value) : value, 200);
        }
        if (isOneOf(name, ADDRESSES)) return address(value);
        if (isOneOf(name, NAMES)) return clean(value, 200, true);
        if (name === "style") return styleText(value, 300);
        if (at(name, 0, "data-") && (value[0] === "{" || value[0] === "[" || value.length > 120)) return GONE;
        return looksLikeKey(value) ? GONE : clean(isAddress(value) ? address(value) : value, 120);
      };
    """#
}
