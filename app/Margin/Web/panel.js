// The app's chat panel: one question's chat as a tree (tree.js), set up as reader.js sets it up for a box.
// Swift calls panel.show({id, page, number, text, turns, running, canAsk}), panel.stream({id, text}) and
// panel.error({id, message}); id is a user turn's id. (panel.dictate: below.) The page posts {type: "ask", parent, question, quote},
// {type: "retry", id}, {type: "stop"}, {type: "delete"}, {type: "close"} and {type: "wide"} to Swift. With `mic: true` the ask box
// has a microphone, which posts {type: "mic"}; panel.mic(on) says whether it listens.
// With `canEdit: true` (a document that Claude edits) an ask may carry `edit: true`: a change to make. That is what a new box
// asks for, with a quiet "Only Ask" beside it; in a question already asked, "Change the File" is the quiet one.
// With `edit: true` it shows an edit of a document and what was said about it instead: one line of turns, no branches, and
// {type: "undo", commit} under a change that can be taken back.
// `list` is this document's chats, for the clock's list: {id, title, number, page, at}, the newest first; {type: "open", id} opens one.
// `tabs`: the ids of those open as tabs above the chat, the one shown among them; {type: "shut", id} closes a tab, {type: "new"} opens a chat
// about the page in view. `whole`: this chat is about a page, not a box on it.
// `phone: true`: a call can be started here, {type: "call"}. panel.call(line) shows one under way: {id, state, words, muted, busy, since},
// in the chat `id`; null: none. {type: "mute"} and {type: "hangup"} are its buttons.
// {type: "skip"} ends the answer being said; the line's `speaking` says whether one is.
// A code block marked mermaid or vega-lite in an answer is drawn (`draw`), once the answer is all there.
// {type: "copy", text} puts an answer on the clipboard, which a page from a file may not do itself.
(function () {
  "use strict";
  const post = (m) => window.webkit.messageHandlers.margin.postMessage(m);
  const DEFAULT_Q = "Explain this in plain words";   // what an empty first question asks, as in reader.js
  const STARTS = [DEFAULT_Q, "Show me a numerical example", "Walk me through it step by step"];   // offered in a new question
  const IN_FULL = "Answer in full this time: the whole argument, step by step.";
  const ARROW = '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 19V5M5.5 11.5L12 5l6.5 6.5"/></svg>';
  const SQUARE = '<svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="3"/></svg>';
  const MODELS = { "claude-opus-5-6": "Opus 5.6", "claude-opus-5-5": "Opus 5.5" };
  // What stands under an answer while it comes: a star that turns, and a word.
  const STARS = ["·", "✢", "✶", "✻", "✽", "✻", "✶", "✢"], WORDS = ["Thinking", "Reading the page", "Working it out", "Pondering", "Writing"];
  const COPY = '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M15 9V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v7a2 2 0 0 0 2 2h3"/></svg>';
  const chat = document.getElementById("chat"), head = document.querySelector("header");
  // Carrel's app bundles this panel with its own copy of tree.js: until that copy has the dock, the old ask boxes stay.
  const dock = MarginTree.dock ? document.getElementById("dock") : null;
  if (!dock) document.getElementById("dock").hidden = true;
  const $x = (k) => document.querySelector('[data-x="' + k + '"]');

  /* ---------- markdown + math: renderMD and typeset from reader.js, without figures ---------- */
  let typesetChain = Promise.resolve();
  function typeset(el) {
    if (!window.MathJax || !MathJax.typesetPromise) return;
    typesetChain = typesetChain.then(() => (el.isConnected ? MathJax.typesetPromise([el]).then(() => fitMath(el)) : null)).catch(() => {});
  }
  // An equation wider than the chat is drawn smaller (panel.html), but to no less than half: below that it could not be read.
  function fitMath(el) {
    el.querySelectorAll('mjx-container[display="true"] > svg').forEach((s) => {
      const w = s.getAttribute("width");
      if (/^[\d.]+ex$/.test(w)) s.style.minWidth = parseFloat(w) * 0.5 + "ex";
    });
  }
  function esc(s) { return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])); }
  const MATH_RE = /(\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\\\([\s\S]+?\\\)|(?<![\\$])\$(?![\s$])(?:[^$\n\\]|\\.)+?(?<!\s)\$)/g;
  function renderMD(el, src, doTypeset = true, whole = true) {
    const maths = [];
    const masked = String(src).replace(MATH_RE, (m) => { maths.push(m); return `@@MQ${maths.length - 1}@@`; });
    let html = window.marked ? marked.parse(masked, { gfm: true, breaks: false }) : esc(masked).replace(/\n/g, "<br>");
    if (window.DOMPurify) html = DOMPurify.sanitize(html);
    html = html.replace(/@@MQ(\d+)@@/g, (_, i) => esc(maths[+i]));
    el.innerHTML = html;
    draw(el, whole);
    if (doTypeset) typeset(el);
  }

  /* ---------- drawings: a ```mermaid block is a diagram, a ```vega-lite block a plot ---------- */
  const dark = matchMedia("(prefers-color-scheme: dark)"), drawn = new Map(), libs = {};   // drawn: the SVG by theme and source, since every change draws the chat anew
  const lib = (src) => libs[src] = libs[src] || new Promise((ok, no) => {
    const s = document.createElement("script"); s.src = src; s.onload = ok;
    s.onerror = () => { delete libs[src]; no(new Error("could not load " + src)); };
    document.head.append(s);
  });
  let nth = 0, drawing = Promise.resolve();
  const ink = (v) => getComputedStyle(document.documentElement).getPropertyValue(v).trim();
  async function mermaidSVG(src) {
    await lib("mermaid.min.js");
    // labels as SVG text: HTML in them would not outlive the sanitizer
    mermaid.initialize({ startOnLoad: false, securityLevel: "strict", theme: dark.matches ? "dark" : "neutral", htmlLabels: false, flowchart: { htmlLabels: false }, fontFamily: "-apple-system, system-ui, sans-serif", suppressErrorRendering: true });
    return (await mermaid.render("drawing" + ++nth, src)).svg;
  }
  async function plotSVG(src) {
    await lib("vega.min.js"); await lib("vega-lite.min.js");
    const line = ink("--line"), text = ink("--ink");
    const spec = { width: 340, height: 220, ...JSON.parse(src), background: null };
    const look = { font: "-apple-system, system-ui, sans-serif", view: { stroke: null }, title: { color: text },
      axis: { labelColor: text, titleColor: text, gridColor: line, domainColor: text, tickColor: text, labelFontSize: 12, titleFontSize: 13 },
      legend: { labelColor: text, titleColor: text, orient: "bottom" }, line: { strokeWidth: 2.5 }, text: { color: text }, rule: { color: text } };
    const none = () => Promise.reject(new Error("a plot carries its own numbers"));
    const view = new vega.View(vega.parse(vegaLite.compile(spec, { config: look }).spec), { renderer: "none", loader: { load: none, sanitize: none, http: none, file: none }, logLevel: vega.Error });
    try { return await view.toSVG(); } finally { view.finalize(); }
  }
  // `whole`: the answer is all there. Until then a drawing is only announced, as half of one is an error.
  function draw(el, whole) {
    el.querySelectorAll("pre > code").forEach((code) => {
      const kind = /\blanguage-(mermaid|vega-lite)\b/.exec(code.className);
      if (!kind) return;
      const src = code.textContent, key = kind[1] + dark.matches + src, pre = code.parentElement, fig = document.createElement("figure");
      fig.className = "draw mathjax_ignore";
      const fill = (svg) => { fig.innerHTML = svg; fig.setAttribute("role", "img"); fig.setAttribute("aria-label", kind[1] === "mermaid" ? "Diagram" : "Plot"); };
      if (drawn.has(key)) { if (drawn.get(key)) { fill(drawn.get(key)); pre.replaceWith(fig); } return; }   // null: it failed, and its source stays
      fig.textContent = "Drawing…";
      pre.replaceWith(fig);
      if (!whole) return;
      drawing = drawing.then(async () => {   // one at a time: Mermaid keeps one state for all
        if (!drawn.has(key)) {
          try {
            const svg = await (kind[1] === "mermaid" ? mermaidSVG : plotSVG)(src);
            drawn.set(key, DOMPurify.sanitize(svg, { USE_PROFILES: { svg: true, svgFilters: true } }) || null);
          } catch (e) { console.warn(e); drawn.set(key, null); }
        }
        if (drawn.get(key)) return fill(drawn.get(key));
        const why = document.createElement("div"); why.className = "cut"; why.textContent = "This could not be drawn.";
        fig.replaceWith(pre, why);
      });
    });
  }
  dark.addEventListener("change", () => { if (V) V.redraw(); });

  /* ---------- one question ---------- */
  let S = null, V = null, errors = new Map(), lastTypeset = 0, other = false;   // other: the quiet button was pressed
  const edits = () => !!S.canEdit && (S.turns.length > 0) === other;
  const box = document.createElement("div"); box.className = "q";

  function mount() {
    const last = [...S.turns].reverse().find((t) => t.role === "assistant");   // in focus at first: the newest answer
    V = MarginTree.view({
      focus: last ? last.parent : null,
      look: () => "nested", root: () => box, rootTitle: S.edit ? "Edit" : "Question " + S.number,
      // one ask box, at the bottom: a follow-up to the newest answer, or a branch from the answer picked
      dock, branchLabel: (id) => (id == null ? "New question" : "Branch here"), rootLine: S.whole ? "A new question about the page" : "A new question about the box",
      emptyQuestion: (id) => (edits() ? (id != null ? "Make this change." : null) : id == null && !S.turns.length ? DEFAULT_Q : null),   // an old tree.js: fillDefault below
      answer: (t) => {
        const w = document.createElement("div"), a = document.createElement("div"); a.className = "ans";
        renderMD(a, t.content || ""); w.append(a);
        if (t.incomplete) { const c = document.createElement("div"); c.className = "cut"; c.textContent = "The answer stopped before the end."; w.append(c); }
        if (t.model && t.model !== S.model) { const by = document.createElement("div"); by.className = "by"; by.textContent = MODELS[t.model] || t.model; w.append(by); }
        return w;
      },
      placeholder: (id) => (S.edit ? "Reply to Claude…" : id != null ? "Ask a follow-up…" : S.turns.length ? "Ask a new question about this " + (S.whole ? "page…" : "box…")
        : S.canEdit ? "Say what to change, or ask…" : DEFAULT_Q),
      quick: S.edit ? [] : [["In full", IN_FULL]],
      ask: (id, q, quote) => {
        const parent = id == null ? null : V.tree().get(id) && V.tree().get(id).a && V.tree().get(id).a.id;
        if (id != null && !parent) return;
        post({ type: "ask", parent, question: q, quote: quote || null, edit: edits() });
      },
      retry: (node) => { errors.delete(node.id); post({ type: "retry", id: node.id }); },
      canAsk: () => S.canAsk,
      state: (node) => (S.running === node.id ? "running" : ""),
      noAnswer: (node) => errors.get(node.id),
      stop: S.edit || dock ? null : () => post({ type: "stop" }),   // the relay finishes an edit it has begun
      // a partial answer (stopped, cut off, or the app closed) can be asked again
      tools: (node) => {
        const copy = copyButton(node);
        if (S.edit) {
          if (!node.a || !(node.a.commit || node.a.undone)) return copy;
          const b = document.createElement("button"); b.type = "button"; b.className = "tq-btn";
          b.textContent = node.a.undone ? "Undone" : "Undo"; b.disabled = !!node.a.undone;
          b.onclick = () => { b.disabled = true; post({ type: "undo", commit: node.a.commit }); };
          return [...copy, b];
        }
        if (!node.a || !node.a.incomplete || !S.canAsk) return copy;
        const out = copy;
        if (errors.has(node.id)) { const e = document.createElement("span"); e.className = "err"; e.textContent = errors.get(node.id); out.push(e); }
        const b = document.createElement("button"); b.type = "button"; b.className = "tq-btn"; b.textContent = "Retry";
        b.onclick = () => { errors.delete(node.id); post({ type: "retry", id: node.id }); };
        out.push(b);
        return out;
      },
    });
    chat.replaceChildren(V.el);
  }

  // With an old tree.js (no dock): its Ask button does not submit its form (only Enter does), and an empty question
  // asks nothing. Here the button submits, and an empty question about the box itself asks DEFAULT_Q.
  if (!dock) {
    const fillDefault = (form) => {
      const ta = form && form.querySelector("textarea");
      if (ta && !ta.value.trim() && form.parentElement && form.parentElement.classList.contains("tq-rootnode")) ta.value = DEFAULT_Q;
    };
    chat.addEventListener("click", (e) => {
      const b = e.target instanceof Element && e.target.closest(".tq-ask .tq-btn.primary");
      if (!b) return;
      e.preventDefault();   // were the button ever to submit by itself, the form would be sent twice
      const f = b.closest("form"); fillDefault(f); f.requestSubmit();
    }, true);
    chat.addEventListener("keydown", (e) => {
      if (e.key === "Enter" && !e.shiftKey && !e.isComposing && e.target.tagName === "TEXTAREA") fillDefault(e.target.closest("form"));
    }, true);
  }

  function copyButton(node) {
    if (!node.a || !node.a.content) return [];
    const b = document.createElement("button"); b.type = "button"; b.className = "tq-btn"; b.innerHTML = COPY;
    b.setAttribute("aria-label", "Copy");
    b.onclick = () => { post({ type: "copy", text: node.a.content }); b.textContent = "Copied"; setTimeout(() => { b.innerHTML = COPY; }, 1500); };
    return [b];
  }

  // The star and its word stay last in the answer that comes (tree.js writes "Thinking…" there, which this replaces).
  const spin = document.createElement("div"); spin.className = "spin";
  const star = document.createElement("i"), word = document.createElement("span"); star.setAttribute("aria-hidden", "true"); spin.append(star, word);
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  let turning = 0, beat = 0;
  function working() {
    const l = S.running && V.liveEl(S.running);
    if (!l) { clearInterval(turning); turning = 0; return spin.remove(); }
    const note = l.querySelector(":scope > .tq-note"); if (note) note.remove();
    l.append(spin);
    if (turning) return;
    beat = 0;
    const turn = () => {
      star.textContent = still.matches ? "✻" : STARS[beat % STARS.length];
      word.textContent = WORDS[Math.floor(beat / 30) % WORDS.length] + "…";
      beat++;
    };
    turn(); turning = setInterval(turn, 130);
  }

  // Under the words in the ask box, on the left: the model, and the page that goes along.
  function along(row) {
    let w = row.querySelector(".with");
    if (!w) {
      w = document.createElement("div"); w.className = "with"; w.innerHTML = '<span class="model"></span><span class="chip"></span>';
      row.insertBefore(w, row.querySelector(".primary"));
    }
    w.firstChild.textContent = S.model ? MODELS[S.model] || S.model : "";
    w.lastChild.textContent = "Page " + (S.page + 1);
  }

  /* ---------- the open chats, as tabs ---------- */
  const tabs = document.getElementById("tabs"), strip = tabs.querySelector(".row");
  function drawTabs(title) {
    tabs.hidden = false;
    const at = strip.scrollLeft;
    let front;
    strip.replaceChildren(...(S.tabs || [S.id]).map((id) => {
      const c = (S.list || []).find((x) => x.id === id), name = id === S.id ? title : c ? c.title : "New chat";
      const t = document.createElement("div"), b = document.createElement("button"), x = document.createElement("button");
      t.className = "tab"; b.type = x.type = "button"; b.className = "name"; x.className = "shut"; x.textContent = "×"; x.setAttribute("aria-label", "Close tab");
      const num = document.createElement("span"), n = document.createElement("span"); num.className = "num"; n.className = "n";
      num.textContent = (c ? c.number : id === S.id && !S.edit ? S.number : "") || ""; n.textContent = b.title = name; b.append(num, n);
      if (id === S.id) { t.classList.add("on"); b.setAttribute("aria-current", "true"); front = t; } else b.onclick = () => post({ type: "open", id });
      x.onclick = () => post({ type: "shut", id });
      t.onauxclick = (e) => { if (e.button === 1) { e.preventDefault(); x.click(); } };   // the middle button closes it, as in an editor
      t.append(b, x);
      return t;
    }));
    strip.scrollLeft = at;
    if (front) { const l = front.offsetLeft - strip.offsetLeft; strip.scrollLeft = Math.min(l, Math.max(strip.scrollLeft, l + front.offsetWidth - strip.clientWidth)); }
  }
  $x("new").onclick = () => post({ type: "new" });

  /* ---------- a call in this chat ---------- */
  const saying = document.getElementById("saying");
  let C = null, second = 0;
  function calls() {
    if (!dock || !S) return;
    const form = dock.querySelector("form"), row = form && form.querySelector(".tq-row"), on = !!C && C.id === S.id;
    if (!row) return;
    let b = row.querySelector(".phone");
    if (!b) {
      b = document.createElement("button"); b.type = "button"; b.className = "iconbtn phone"; b.setAttribute("aria-label", "Start voice call"); b.title = "Talk with Claude out loud";
      b.innerHTML = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" aria-hidden="true"><path d="M4 10v4M8 7v10M12 4v16M16 8v8M20 10.5v3"/></svg>';
      b.onclick = () => post({ type: "call" });
      row.insertBefore(b, row.querySelector(".primary"));
    }
    b.hidden = !S.phone || on;
    let l = form.querySelector(".line");
    if (on && !l) {
      l = document.createElement("div"); l.innerHTML = '<span class="sign"></span><span class="state" role="status"></span><span class="time"></span><span class="acts"><button type="button" class="skip" title="End this answer">Skip</button><button type="button" class="mute"></button><button type="button" class="end">End call</button></span>';
      l.querySelector(".skip").onclick = () => post({ type: "skip" });
      l.querySelector(".mute").onclick = () => post({ type: "mute" });
      l.querySelector(".end").onclick = () => post({ type: "hangup" });
      form.prepend(l);
    }
    if (on) {
      l.className = "line" + (C.busy ? " busy" : C.muted ? " muted" : "");
      const st = l.querySelector(".state"); if (st.textContent !== C.state) st.textContent = C.state;
      l.querySelector(".skip").hidden = !C.speaking;
      l.querySelector(".mute").textContent = C.muted ? "Unmute" : "Mute";
    } else if (l) l.remove();
    clearInterval(second); second = 0;
    if (on && C.since) {
      const tick = () => { const n = Math.max(0, Math.floor((Date.now() - C.since) / 1000)); l.querySelector(".time").textContent = Math.floor(n / 60) + ":" + String(n % 60).padStart(2, "0"); };
      tick(); second = setInterval(tick, 1000);
    }
    const words = on ? C.words : "", atEnd = innerHeight + scrollY > document.body.scrollHeight - 80;
    saying.hidden = !words;
    if (saying.textContent !== words) { saying.textContent = words; if (words && atEnd) scrollTo(0, document.body.scrollHeight); }
    mic();
  }

  /* ---------- the chats asked before ---------- */
  const past = document.getElementById("past"), find = past.querySelector("input"), rows = past.querySelector(".rows");
  function ago(at) {
    const m = Math.max(0, Date.now() - at) / 60000;
    return m < 1 ? "now" : m < 60 ? Math.floor(m) + "m" : m < 1440 ? Math.floor(m / 60) + "h" : m < 10080 ? Math.floor(m / 1440) + "d"
      : new Date(at).toLocaleDateString(undefined, { day: "numeric", month: "short", year: m > 500000 ? "numeric" : undefined });
  }
  function listPast() {
    const want = find.value.trim().toLowerCase();
    const got = (S.list || []).filter((c) => (c.title + " page " + (c.page + 1)).toLowerCase().includes(want));
    rows.replaceChildren(...got.map((c) => {
      const b = document.createElement("button"), [num, n, w] = ["num", "n", "w"].map((k) => { const e = document.createElement("span"); e.className = k; return e; });
      b.type = "button"; num.textContent = c.number || ""; n.textContent = c.title; w.textContent = "p. " + (c.page + 1) + " · " + ago(c.at);
      if (c.id === S.id) { b.className = "on"; b.setAttribute("aria-current", "true"); }
      b.onclick = () => { showPast(false); if (c.id !== S.id) post({ type: "open", id: c.id }); };
      b.append(num, n, w);
      return b;
    }));
    if (!got.length) { const e = document.createElement("div"); e.className = "none"; e.textContent = want ? "No chats found" : "No chats yet"; rows.append(e); }
  }
  function showPast(on) {
    past.hidden = !on; $x("past").setAttribute("aria-expanded", String(on));
    if (on) { find.value = ""; listPast(); if (matchMedia("(hover: hover)").matches) find.focus(); }   // on a touch screen the keyboard would cover the list
  }
  $x("past").onclick = () => showPast(past.hidden);
  find.oninput = listPast;
  find.onkeydown = (e) => { if (e.key === "Enter" && !e.isComposing) { const b = rows.querySelector("button"); if (b) b.click(); } };
  addEventListener("keydown", (e) => { if (e.key === "Escape" && !past.hidden) { e.preventDefault(); showPast(false); $x("past").focus(); } });
  addEventListener("pointerdown", (e) => { if (!past.hidden && !past.contains(e.target) && !$x("past").contains(e.target)) showPast(false); });

  // The quiet button in the ask box: the same words, the other way.
  function quiet(form) {
    let b = form.querySelector(".alt");
    if (!b) {
      b = document.createElement("button"); b.type = "button"; b.className = "iconbtn alt";
      b.onclick = () => { other = true; try { form.requestSubmit(); } finally { other = false; } };
      const row = form.querySelector(".tq-row"); row.insertBefore(b, row.querySelector(".mic, .phone, .primary"));
    }
    b.hidden = !S.canEdit; b.disabled = !S.canAsk;
    b.textContent = S.turns.length ? "Change the File" : "Only Ask";
  }

  // What to ask, in a question with nothing asked yet: one tap asks it, and in a document that Claude edits it changes nothing. While
  // another chat's answer comes they wait, as the ask box does.
  function starts() {
    const old = chat.querySelector(".starts"); if (old) old.remove();
    document.body.classList.toggle("fresh", !S.edit && !S.turns.length);
    if (S.edit || S.turns.length) return;
    const w = document.createElement("div"); w.className = "starts";
    for (const q of STARTS) {
      const b = document.createElement("button"); b.type = "button"; b.textContent = q; b.disabled = !S.canAsk;
      b.onclick = () => post({ type: "ask", parent: null, question: q, quote: null, edit: false });
      w.append(b);
    }
    V.el.append(w);
  }

  // The ask box's button: an arrow; words where it matters which of two things it does (a document that Claude edits). While an
  // answer comes, Stop is in its place (the relay finishes an edit it has begun, so not for one).
  function send(go) {
    const word = S.edit ? "Reply" : S.canEdit && !S.turns.length ? "Send" : "Ask", words = S.edit || S.canEdit;
    if (words) go.textContent = word; else go.innerHTML = ARROW;
    go.classList.toggle("words", !!words);
    go.setAttribute("aria-label", word);
    let stop = go.parentElement.querySelector(".stop");
    if (!stop) {
      stop = document.createElement("button"); stop.type = "button"; stop.className = "tq-btn primary stop"; stop.innerHTML = SQUARE;
      stop.setAttribute("aria-label", "Stop");
      stop.onclick = () => post({ type: "stop" });
      go.after(stop);
    }
    stop.hidden = S.edit || !S.running;
    go.hidden = !stop.hidden;
  }

  // The microphone beside the ask box.
  let listening = false;
  function mic() {
    const row = dock && dock.querySelector(".tq-row");
    if (!row || !S) return;
    let b = row.querySelector(".mic");
    if (!b) {
      b = document.createElement("button"); b.type = "button"; b.className = "iconbtn mic";
      b.innerHTML = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3"/></svg>';
      b.onmousedown = (e) => e.preventDefault();   // the box keeps the keys
      b.onclick = () => post({ type: "mic" });
      row.insertBefore(b, row.querySelector(".phone, .primary"));
    }
    b.hidden = !S.mic || (!!C && C.id === S.id);   // in a call the microphone is the call's
    b.disabled = !S.canAsk && !listening;
    b.classList.toggle("on", listening);
    b.setAttribute("aria-label", listening ? "Stop Dictating" : "Dictate");
  }

  $x("close").onclick = () => post({ type: "close" });
  $x("wide").onclick = () => post({ type: "wide" });   // the column covers the window, or goes back beside the page
  const del = $x("del"), BIN = del.innerHTML;
  del.onclick = () => {
    if (!del.dataset.armed) {
      del.dataset.armed = "1"; del.textContent = "Delete?"; del.setAttribute("aria-label", "Delete?"); del.classList.add("warn");
      setTimeout(() => { delete del.dataset.armed; del.innerHTML = BIN; del.setAttribute("aria-label", "Delete"); del.classList.remove("warn"); }, 3000);
      return;
    }
    post({ type: "delete" });
  };

  let said = null;   // the phrase being heard, and the box as it left it
  const askBox = () => (dock || chat).querySelector("textarea");
  let helped = true;   // words corrected and suggested while typing
  function help() {
    const ta = askBox(); if (!ta) return;
    for (const k of ["autocorrect", "spellcheck", "writingsuggestions"]) {
      if (helped) ta.removeAttribute(k); else ta.setAttribute(k, k === "autocorrect" ? "off" : "false");
    }
  }

  window.panel = {
    show(s) {
      const fresh = !S || S.id !== s.id;
      S = s;
      if (fresh) { errors = new Map(); showPast(false); mount(); }
      head.hidden = false;
      document.body.classList.toggle("edit", !!s.edit);
      const first = s.turns.find((t) => t.role === "user");
      head.querySelector(".num").textContent = s.edit ? "" : s.number;
      const title = first ? first.content.trim().split("\n")[0] || "Edit" : s.edit ? "Edit" : s.whole ? "New chat" : "New question";
      head.querySelector(".s").textContent = title;
      drawTabs(title);
      if (!past.hidden) listPast();
      del.hidden = !s.turns.length || !!s.running;
      box.textContent = s.edit && !s.box ? "Your marks on p. " + (s.page + 1) : s.whole ? "All of page " + (s.page + 1) : "The marked area on p. " + (s.page + 1);
      const off = !fresh && askBox() && askBox().disabled;   // while an answer comes, which takes the cursor away
      V.draw(s.turns);
      help();
      if (off && !askBox().disabled) post({ type: "ready" });
      const go = dock && dock.querySelector(".tq-btn.primary");
      if (go) { along(go.parentElement); send(go); quiet(go.closest("form")); }
      if (dock) starts();
      calls();
      if (s.running && V.focus !== s.running) V.setFocus(s.running);   // as reader.js does when it asks
      else if (fresh) scrollTo(0, 0);
      working();
    },
    stream({ id, text }) {
      const l = V && V.liveEl(id);
      if (!l || !l.isConnected) return;
      l.classList.add("ans");
      const now = Date.now(), doTs = now - lastTypeset > 900;
      if (doTs) lastTypeset = now;
      const atEnd = innerHeight + scrollY > document.body.scrollHeight - 80;
      renderMD(l, text, doTs, false);
      l.append(spin);
      if (atEnd) scrollTo(0, document.body.scrollHeight);
    },
    error({ id, message }) { errors.set(id, message); if (V) V.redraw(); },
    // Dictation: what is heard goes in at the ask box's cursor. A phrase comes again and again, longer each time, and takes its own
    // place, until `done`. `spaced`: the same, for after a word. Posts {type: "typed"} if the person changed the box meanwhile.
    dictate({ turn, text, spaced, done }) {
      const ta = askBox();
      if (said && said.turn !== turn) said = null;
      if (!ta || (said && (said.ta !== ta || said.value !== ta.value || said.end !== ta.selectionEnd))) {
        if (done) said = null;
        return post({ type: "typed" });
      }
      const from = said ? said.from : ta.selectionEnd;
      ta.setRangeText(/\S$/.test(ta.value.slice(0, from)) ? spaced : text, from, ta.selectionEnd, "end");
      ta.dispatchEvent(new Event("input", { bubbles: true }));
      said = done ? null : { turn, ta, from, value: ta.value, end: ta.selectionEnd };
    },
    mic(on) { listening = on; mic(); },
    help(on) { helped = on; help(); },
    call(line) { C = line; calls(); },
    type() { const ta = askBox(); if (ta) ta.focus(); },
    typesetAll() { chat.querySelectorAll(".ans").forEach((el) => typeset(el)); },
  };
})();
