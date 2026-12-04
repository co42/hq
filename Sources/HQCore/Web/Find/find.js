// Find in a web page, in each of its frames: WebFind.swift puts it there, in a content world of its own.
(() => {
  // `gen` counts the ops: a reveal stops when a newer one comes.
  const S = window.__hqFind = { id: Math.random().toString(36).slice(2) + Date.now().toString(36), ranges: [], query: "", gen: 0, flashes: 0 };
  S.supersede = () => { S.gen++; };
  const unmark = () => { try { CSS.highlights.delete("hq-find"); CSS.highlights.delete("hq-find-current"); } catch (e) {} };
  // Repaints the whole view: WebKit leaves the edges of a removed mark painted where text sits between pixels. The
  // page's background, nudged by an alpha no eye sees, until WebKit has drawn it.
  const repaint = () => {
    const root = document.documentElement, own = getComputedStyle(root);
    const html = own.backgroundColor !== "rgba(0, 0, 0, 0)" || own.backgroundImage !== "none" || !document.body;
    const color = html ? own.backgroundColor : getComputedStyle(document.body).backgroundColor;
    if (!/^rgba?\(/.test(color)) return;
    const [r, g, b, a = 1] = color.match(/[\d.]+/g).map(Number);
    try {
      if (!S.flash) { S.flash = new CSSStyleSheet(); document.adoptedStyleSheets = [...document.adoptedStyleSheets, S.flash]; }
      ++S.flashes;
      S.flash.replaceSync(`${html ? "html" : "body"} { background-color: rgba(${r}, ${g}, ${b}, ${a > 0.5 ? a - 0.002 : a + 0.002}) !important }`);
    } catch (e) {}
  };
  // Off once WebKit has drawn it: HQ calls it after the view's next presentation.
  S.unflash = flash => { if (S.flashes === flash && S.flash) S.flash.replaceSync(""); };
  const find = (query, limit) => {
    const shown = new Map();
    const visible = el => {
      if (!shown.has(el)) shown.set(el, !/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(el.tagName)
        && (!el.checkVisibility || el.checkVisibility({ visibilityProperty: true })));
      return shown.get(el);
    };
    const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT,
      { acceptNode: n => n.parentElement && visible(n.parentElement) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT });
    const nodes = [], starts = [];
    let text = "";
    while (walker.nextNode()) { nodes.push(walker.currentNode); starts.push(text.length); text += walker.currentNode.data; }
    const at = offset => {
      let low = 0, high = nodes.length - 1;
      while (low < high) { const mid = (low + high + 1) >> 1; if (starts[mid] <= offset) low = mid; else high = mid - 1; }
      return [nodes[low], offset - starts[low]];
    };
    const hay = text.toLowerCase(), needle = query.toLowerCase();
    const ranges = [];
    for (let from = hay.indexOf(needle); needle && from >= 0 && ranges.length < limit; from = hay.indexOf(needle, from + needle.length)) {
      const range = new Range();
      range.setStart(...at(from));
      const [node, offset] = at(from + needle.length - 1);
      range.setEnd(node, offset + 1);
      ranges.push(range);
    }
    S.ranges = ranges;
    S.query = query;
  };
  S.run = (op, query, current, limit, all, shown) => {
    S.gen++;
    const marked = S.marked;
    unmark();
    S.marked = false;
    if (op === "clear") { S.ranges = []; S.query = ""; if (marked) repaint(); return 0; }
    if (!S.sheet) {
      try {
        S.sheet = new CSSStyleSheet();
        S.sheet.replaceSync(`::highlight(hq-find) { ${all} } ::highlight(hq-find-current) { ${shown} }`);
        document.adoptedStyleSheets = [...document.adoptedStyleSheets, S.sheet];
      } catch (e) {}
    }
    if (op === "find" || query !== S.query || S.ranges.some(r => !r.startContainer.isConnected)) find(query, limit);
    const range = S.ranges[current];
    if (S.ranges.length) {
      try {
        CSS.highlights.set("hq-find", new Highlight(...S.ranges));
        if (range) CSS.highlights.set("hq-find-current", new Highlight(range));
        S.marked = true;
      } catch (e) {
        if (range) { const selection = getSelection(); selection.removeAllRanges(); selection.addRange(range); }
      }
    }
    if (marked) repaint();
    return S.ranges.length;
  };
  // After the page draws again, or 100 ms in a window that doesn't draw.
  const later = () => new Promise(done => { requestAnimationFrame(() => requestAnimationFrame(done)); setTimeout(done, 100); });
  const clips = el => /(auto|scroll|hidden|clip|overlay)/.test(getComputedStyle(el).overflow);
  // What shows of the page, clear of the find bar.
  const view = foot => new DOMRect(0, 0, innerWidth, Math.max(innerHeight - foot, 0));
  const inside = (box, area) => box.top >= area.top && box.bottom <= area.bottom && box.left >= area.left && box.right <= area.right;
  // `box` shows: in the page's view and every scroller's around `element`, not under another element (a sticky header).
  const shows = (box, element, foot) => {
    if (!(box.width || box.height) || !inside(box, view(foot))) return false;
    for (let el = element.parentElement; el && el !== document.body && el !== document.documentElement; el = el.parentElement) {
      if (clips(el) && !inside(box, el.getBoundingClientRect())) return false;
    }
    const hit = document.elementFromPoint((box.left + box.right) / 2, (box.top + box.bottom) / 2);
    return !hit || hit === element || element.contains(hit) || hit.contains(element);
  };
  // Scrolls each scroller around `element`, inner first, so `measure()` shows in it, then the page, so it sits in the middle (a
  // sticky header may cover it where it is); whether any moved.
  const center = (element, measure, foot) => {
    let moved = false;
    for (let el = element.parentElement; ; el = el.parentElement) {
      const page = !el || el === document.body || el === document.documentElement;
      if (!page && !(clips(el) && (el.scrollHeight > el.clientHeight || el.scrollWidth > el.clientWidth))) continue;
      const own = page ? view(foot) : el.getBoundingClientRect();
      const shown = page ? own : new DOMRect(own.left, Math.max(own.top, 0), own.width, Math.max(Math.min(own.bottom, view(foot).bottom) - Math.max(own.top, 0), 0));
      const area = shown.height > 0 ? shown : own;
      const box = measure();
      const x = box.left < area.left || box.right > area.right ? (box.left + box.right - area.left - area.right) / 2 : 0;
      const y = page || box.top < area.top || box.bottom > area.bottom ? (box.top + box.bottom - area.top - area.bottom) / 2 : 0;
      const scroller = page ? document.scrollingElement || document.documentElement : el;
      const before = scroller.scrollTop + scroller.scrollLeft;
      if (x || y) (page ? window : el).scrollBy({ left: x, top: y, behavior: "instant" });
      moved ||= scroller.scrollTop + scroller.scrollLeft !== before;
      if (page) return moved;
    }
  };
  // The match's box; in content not laid out yet (content-visibility), its nearest ancestor's that is.
  const measure = range => {
    const box = range.getBoundingClientRect();
    if (box.width || box.height) return box;
    for (let el = range.startContainer.parentElement; el; el = el.parentElement) {
      const outer = el.getBoundingClientRect();
      if (outer.width || outer.height) return outer;
    }
    return box;
  };
  const answer = (box) => [box.top, box.bottom, box.left, box.right, innerWidth, innerHeight];
  // The match shown in the middle of this frame, unless it shows; again once the content around it is laid out.
  S.reveal = async (current, foot) => {
    const range = S.ranges[current], element = range?.startContainer.parentElement;
    if (!element) return null;
    const gen = S.gen;
    for (let round = 0; round < 6 && !shows(range.getBoundingClientRect(), element, foot); round++) {
      const laid = range.getBoundingClientRect();
      if (!center(element, () => measure(range), foot) && (laid.width || laid.height)) break;
      await later();
      if (S.gen !== gen) return null;
    }
    return answer(measure(range));
  };
  // A child frame's match: `box` in the frame this document holds that is `width` by `height`, scrolled into the
  // middle of this one; null when it holds no such frame.
  S.host = async (box, width, height, foot) => {
    const frame = [...document.querySelectorAll("iframe, frame")]
      .find(f => Math.abs(f.clientWidth - width) < 2 && Math.abs(f.clientHeight - height) < 2);
    if (!frame) return null;
    const place = () => {
      const outer = frame.getBoundingClientRect(), style = getComputedStyle(frame);
      const x = outer.left + frame.clientLeft + parseFloat(style.paddingLeft), y = outer.top + frame.clientTop + parseFloat(style.paddingTop);
      return new DOMRect(x + box[2], y + box[0], box[3] - box[2], box[1] - box[0]);
    };
    const gen = S.gen;
    for (let round = 0; round < 3 && !shows(place(), frame, foot); round++) {
      if (!center(frame, place, foot)) break;
      await later();
      if (S.gen !== gen) return null;
    }
    return answer(place());
  };
  window.webkit.messageHandlers.hqFind.postMessage(S.id);
})();
