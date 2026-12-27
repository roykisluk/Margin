// The app's chat panel: one question's chat as a tree (tree.js), set up as reader.js sets it up for a box.
// Swift calls panel.show({id, page, number, text, turns, running, canAsk}), panel.stream({id, text}) and
// panel.error({id, message}); id is a user turn's id. (panel.dictate: below.) The page posts {type: "ask", parent, question, quote},
// {type: "retry", id}, {type: "stop"}, {type: "delete"}, {type: "close"} and {type: "wide"} to Swift. With `mic: true` the ask box
// has a microphone, which posts {type: "mic"}; panel.mic(on) says whether it listens.
// With `canEdit: true` (a document that Claude edits) an ask may carry `edit: true`: a change to make. That is what a new box
// asks for, with a quiet "Only Ask" beside it; in a question already asked, "Change the File" is the quiet one.
// With `edit: true` it shows an edit of a document and what was said about it instead: one line of turns, no branches, and
// {type: "undo", commit} under a change that can be taken back.
(function () {
  "use strict";
  const post = (m) => window.webkit.messageHandlers.margin.postMessage(m);
  const DEFAULT_Q = "Explain this in plain words";   // what an empty first question asks, as in reader.js
  const STARTS = [DEFAULT_Q, "Show me a numerical example", "Walk me through it step by step"];   // offered in a new question
  const IN_FULL = "Answer in full this time: the whole argument, step by step.";
  const ARROW = '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 19V5M5.5 11.5L12 5l6.5 6.5"/></svg>';
  const SQUARE = '<svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="3"/></svg>';
  const MODELS = { "claude-opus-5-6": "Opus 5.6", "claude-opus-5-5": "Opus 5.5" };
  const chat = document.getElementById("chat"), head = document.querySelector("header");
  // Carrel's app bundles this panel with its own copy of tree.js: until that copy has the dock, the old ask boxes stay.
  const dock = MarginTree.dock ? document.getElementById("dock") : null;
  if (!dock) document.getElementById("dock").hidden = true;
  const $x = (k) => head.querySelector('[data-x="' + k + '"]');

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
  function renderMD(el, src, doTypeset = true) {
    const maths = [];
    const masked = String(src).replace(MATH_RE, (m) => { maths.push(m); return `@@MQ${maths.length - 1}@@`; });
    let html = window.marked ? marked.parse(masked, { gfm: true, breaks: false }) : esc(masked).replace(/\n/g, "<br>");
    if (window.DOMPurify) html = DOMPurify.sanitize(html);
    html = html.replace(/@@MQ(\d+)@@/g, (_, i) => esc(maths[+i]));
    el.innerHTML = html;
    if (doTypeset) typeset(el);
  }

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
      dock, branchLabel: (id) => (id == null ? "New question" : "Branch here"), rootLine: "A new question about the box",
      emptyQuestion: (id) => (edits() ? (id != null ? "Make this change." : null) : id == null && !S.turns.length ? DEFAULT_Q : null),   // an old tree.js: fillDefault below
      answer: (t) => {
        const w = document.createElement("div"), a = document.createElement("div"); a.className = "ans";
        renderMD(a, t.content || ""); w.append(a);
        if (t.incomplete) { const c = document.createElement("div"); c.className = "cut"; c.textContent = "The answer stopped before the end."; w.append(c); }
        if (t.model) { const by = document.createElement("div"); by.className = "by"; by.textContent = MODELS[t.model] || t.model; w.append(by); }
        return w;
      },
      placeholder: (id) => (S.edit ? "Reply to Claude…" : id != null ? "Ask a follow-up…" : S.turns.length ? "Ask a new question about this box…"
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
        if (S.edit) {
          if (!node.a || !(node.a.commit || node.a.undone)) return [];
          const b = document.createElement("button"); b.type = "button"; b.className = "tq-btn";
          b.textContent = node.a.undone ? "Undone" : "Undo"; b.disabled = !!node.a.undone;
          b.onclick = () => { b.disabled = true; post({ type: "undo", commit: node.a.commit }); };
          return [b];
        }
        if (!node.a || !node.a.incomplete || !S.canAsk) return [];
        const out = [];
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

  // The quiet button under the ask box: the same words, the other way.
  function quiet(form) {
    let b = form.querySelector(".alt");
    if (!b) {
      b = document.createElement("button"); b.type = "button"; b.className = "iconbtn alt";
      b.onclick = () => { other = true; try { form.requestSubmit(); } finally { other = false; } };
      form.append(b);
    }
    b.hidden = !S.canEdit; b.disabled = !S.canAsk;
    b.textContent = S.turns.length ? "Change the File" : "Only Ask";
  }

  // What to ask, in a question with nothing asked yet: one tap asks it.
  function starts() {
    const old = chat.querySelector(".starts"); if (old) old.remove();
    if (S.edit || S.canEdit || S.turns.length || !S.canAsk) return;
    const w = document.createElement("div"); w.className = "starts";
    for (const q of STARTS) {
      const b = document.createElement("button"); b.type = "button"; b.textContent = q;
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
      row.insertBefore(b, row.querySelector(".primary"));
    }
    b.hidden = !S.mic; b.disabled = !S.canAsk && !listening;
    b.classList.toggle("on", listening);
    b.setAttribute("aria-label", listening ? "Stop Dictating" : "Dictate");
  }

  $x("close").onclick = () => post({ type: "close" });
  $x("wide").onclick = () => post({ type: "wide" });   // the column covers the window, or goes back beside the page
  const del = $x("del");
  del.onclick = () => {
    if (!del.dataset.armed) {
      del.dataset.armed = "1"; del.textContent = "Delete?"; del.classList.add("warn");
      setTimeout(() => { delete del.dataset.armed; del.textContent = "Delete"; del.classList.remove("warn"); }, 3000);
      return;
    }
    post({ type: "delete" });
  };

  let said = null;   // the phrase being heard, and the box as it left it
  const askBox = () => (dock || chat).querySelector("textarea");

  window.panel = {
    show(s) {
      const fresh = !S || S.id !== s.id;
      S = s;
      if (fresh) { errors = new Map(); mount(); }
      head.hidden = false;
      document.body.classList.toggle("edit", !!s.edit);
      $x("close").querySelector("span").textContent = s.edit ? "Back" : "Questions";
      head.querySelector(".t").textContent = s.edit ? "Edit" : s.number;
      head.querySelector(".s").textContent = "Page " + (s.page + 1);
      del.hidden = !s.turns.length || !!s.running;
      box.textContent = s.edit && !s.box ? "Your marks on p. " + (s.page + 1) : "The marked area on p. " + (s.page + 1);
      const off = !fresh && askBox() && askBox().disabled;   // while an answer comes, which takes the cursor away
      V.draw(s.turns);
      if (off && !askBox().disabled) post({ type: "ready" });
      const go = dock && dock.querySelector(".tq-btn.primary");
      if (go) { send(go); quiet(go.closest("form")); }
      if (dock) starts();
      mic();
      if (s.running && V.focus !== s.running) V.setFocus(s.running);   // as reader.js does when it asks
      else if (fresh) scrollTo(0, 0);
    },
    stream({ id, text }) {
      const l = V && V.liveEl(id);
      if (!l || !l.isConnected) return;
      l.classList.add("ans");
      const now = Date.now(), doTs = now - lastTypeset > 900;
      if (doTs) lastTypeset = now;
      const atEnd = innerHeight + scrollY > document.body.scrollHeight - 80;
      renderMD(l, text, doTs);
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
    type() { const ta = askBox(); if (ta) ta.focus(); },
    typesetAll() { chat.querySelectorAll(".ans").forEach((el) => typeset(el)); },
  };
})();
