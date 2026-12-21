/// JavaScript injecté dans les pages des services.
enum Scripts {
    /// Remplace l'API Notification du web : chaque notification est relayée à l'app,
    /// qui la transforme en notification macOS. Un clic dessus rappelle le onclick de la page
    /// (ce qui ouvre la bonne conversation dans WhatsApp, Messenger, etc.).
    static let notificationShim = #"""
    (function () {
      if (window.__rucheInstalled) return;
      window.__rucheInstalled = true;
      const post = (m) => { try { window.webkit.messageHandlers.ruche.postMessage(m); } catch (e) {} };
      const live = {};
      const order = [];
      window.__rucheClick = function (id) {
        const n = live[id];
        if (!n) return;
        const ev = new Event("click", { cancelable: true });
        try { n.dispatchEvent(ev); } catch (e) {}
        try { if (typeof n.onclick === "function") n.onclick(ev); } catch (e) {}
      };
      class RucheNotification extends EventTarget {
        constructor(title, options) {
          super();
          options = options || {};
          this.title = String(title || "");
          this.body = String(options.body || "");
          this.tag = options.tag || "";
          this.icon = options.icon || "";
          this.data = options.data;
          this.silent = !!options.silent;
          this.onclick = null; this.onshow = null; this.onclose = null; this.onerror = null;
          const id = Math.random().toString(36).slice(2) + Date.now().toString(36);
          live[id] = this;
          order.push(id);
          if (order.length > 50) { delete live[order.shift()]; }
          post({ type: "notification", id: id, title: this.title, body: this.body, tag: String(this.tag) });
          setTimeout(() => {
            const ev = new Event("show");
            try { this.dispatchEvent(ev); } catch (e) {}
            if (typeof this.onshow === "function") this.onshow(ev);
          }, 0);
        }
        close() {}
        static get permission() { return "granted"; }
        static requestPermission(cb) {
          if (typeof cb === "function") cb("granted");
          return Promise.resolve("granted");
        }
      }
      RucheNotification.maxActions = 0;
      try {
        Object.defineProperty(window, "Notification", { value: RucheNotification, writable: true, configurable: true });
      } catch (e) { window.Notification = RucheNotification; }
      if (window.ServiceWorkerRegistration && ServiceWorkerRegistration.prototype) {
        ServiceWorkerRegistration.prototype.showNotification = function (title, options) {
          new RucheNotification(title, options);
          return Promise.resolve();
        };
      }
      if (navigator.permissions && navigator.permissions.query) {
        const orig = navigator.permissions.query.bind(navigator.permissions);
        navigator.permissions.query = function (d) {
          if (d && d.name === "notifications") {
            return Promise.resolve({ state: "granted", status: "granted", onchange: null,
                                     addEventListener() {}, removeEventListener() {} });
          }
          return orig(d);
        };
      }
    })();
    """#

    /// Garde audio. Deux réglages, envoyés par Ruche :
    /// - `quiet` : la page n'est pas au premier plan. Les sons qu'elle lance sont joués en
    ///   muet (la lecture continue normalement, seul le son est coupé), Ruche jouant le son
    ///   de notification à sa place. Rien n'est bloqué : vidéos et GIF fonctionnent.
    /// - `ctxOff` : les flux WebAudio (AudioContext) sont suspendus. Un AudioContext actif
    ///   garde la sortie audio du Mac ouverte en continu, ce qui fait grésiller les autres
    ///   sons. Suspendus en arrière-plan, et toujours dans les iframes (hors appel), qui
    ///   n'en ont pas besoin (ex. iframe cachée de Messenger).
    /// Les flux d'appel (srcObject) ne sont jamais touchés.
    static let audioGuard = #"""
    (function () {
      if (window.__rucheAudio) return;
      window.__rucheAudio = true;
      const isFrame = window.parent !== window;
      let quiet = false;
      let ctxOff = isFrame;          // iframes : WebAudio suspendu tant qu'on ne dit pas l'inverse
      let frameState = { quiet: false, ctxOff: true };
      const contexts = new Set();
      const pagePaused = new WeakSet();
      // Références faibles : on ne garde pas en mémoire les sons que la page a fini d'utiliser.
      let mutedByUs = [];
      const Orig = window.AudioContext || window.webkitAudioContext;
      let origResume = null, origSuspend = null;
      if (Orig) {
        origResume = Orig.prototype.resume;
        origSuspend = Orig.prototype.suspend;
        class RucheAudioContext extends Orig {
          constructor(...args) {
            super(...args);
            contexts.add(this);
            if (ctxOff) origSuspend.call(this).catch(() => {});
          }
        }
        Orig.prototype.resume = function () {
          pagePaused.delete(this);
          if (ctxOff && contexts.has(this)) return Promise.resolve();
          return origResume.apply(this, arguments);
        };
        Orig.prototype.suspend = function () {
          pagePaused.add(this);
          return origSuspend.apply(this, arguments);
        };
        try { window.AudioContext = RucheAudioContext; } catch (e) {}
        if (window.webkitAudioContext) { try { window.webkitAudioContext = RucheAudioContext; } catch (e) {} }
      }
      const origPlay = HTMLMediaElement.prototype.play;
      HTMLMediaElement.prototype.play = function () {
        if (quiet && !this.srcObject && !this.muted) {
          this.muted = true;
          if (mutedByUs.length > 50) mutedByUs = mutedByUs.filter((r) => r.deref());
          mutedByUs.push(new WeakRef(this));
        }
        return origPlay.apply(this, arguments);
      };
      const applyCtx = () => {
        contexts.forEach((c) => {
          if (c.state === "closed") { contexts.delete(c); return; }
          if (ctxOff) { if (c.state === "running") origSuspend.call(c).catch(() => {}); }
          else if (!pagePaused.has(c) && c.state === "suspended") origResume.call(c).catch(() => {});
        });
      };
      const forward = () => {
        for (let i = 0; i < window.frames.length; i++) {
          try { window.frames[i].postMessage({ __rucheAudioState: frameState }, "*"); } catch (e) {}
        }
      };
      window.__rucheSetAudio = function (q, off, frameOff) {
        quiet = !!q;
        ctxOff = !!off;
        frameState = { quiet: quiet, ctxOff: !!frameOff };
        if (!quiet) {
          mutedByUs.forEach((r) => { const m = r.deref(); if (m) m.muted = false; });
          mutedByUs = [];
        }
        applyCtx();
        forward();
      };
      window.addEventListener("message", (e) => {
        const d = e.data;
        if (!d || typeof d !== "object") return;
        if (d.__rucheAsk === true) {
          try { e.source.postMessage({ __rucheAudioState: frameState }, "*"); } catch (err) {}
          return;
        }
        if (e.source !== window.parent || !d.__rucheAudioState) return;
        const st = d.__rucheAudioState;
        window.__rucheSetAudio(st.quiet, st.ctxOff, st.ctxOff);
      });
      if (isFrame) {
        try { window.parent.postMessage({ __rucheAsk: true }, "*"); } catch (e) {}
      }
      // Filet de sécurité : un flux WebAudio relancé en douce est re-suspendu.
      setInterval(() => { if (ctxOff) applyCtx(); }, 5000);
      window.__rucheAudioState = () => JSON.stringify({
        quiet: quiet, ctxOff: ctxOff, contexts: [...contexts].map((c) => c.state), frames: window.frames.length,
      });
    })();
    """#

    /// Calcule le nombre de non-lus et le remonte à l'app toutes les 3 s (si changement).
    /// Sources : API Badging (navigator.setAppBadge), titre de la page "(3) …",
    /// et pour WhatsApp, les pastilles de non-lus de la liste des discussions.
    static let badgeReporter = #"""
    (function () {
      if (window.__rucheBadge) return;
      window.__rucheBadge = true;
      const post = (n) => { try { window.webkit.messageHandlers.ruche.postMessage({ type: "badge", count: n }); } catch (e) {} };
      let appBadge = null, last = null;
      try {
        navigator.setAppBadge = function (n) { appBadge = (n === undefined) ? -1 : (Number(n) || 0); check(); return Promise.resolve(); };
        navigator.clearAppBadge = function () { appBadge = 0; check(); return Promise.resolve(); };
      } catch (e) {}
      function fromTitle() {
        const t = document.title || "";
        if (location.host === "mail.google.com") {
          // Le titre ne donne le compteur que dans la boîte de réception ; ailleurs c'est l'objet
          // du mail ouvert, « Facture (2026) » par exemple : on garde alors le dernier compteur.
          if (!/^(#inbox(\/p\d+)?)?$/.test(location.hash) || t.indexOf("@") === -1) return null;
          const g = t.match(/\((\d[\d\s.,'’]*)\)/);
          return g ? parseInt(g[1].replace(/\D/g, ""), 10) : 0;
        }
        const lead = t.match(/^\s*\((\d+)\+?\)/);
        if (lead) return parseInt(lead[1], 10);
        const m = t.match(/\((\d+)\+?\)/);
        if (m) {
          const n = parseInt(m[1], 10);
          if (n < 1900 || n > 2099) return n; // sinon c'est une année, pas un compteur
        }
        if (/^[•●]/.test(t)) return -1;
        return 0;
      }
      function fromWhatsApp() {
        if (!location.host.endsWith("whatsapp.com")) return 0;
        const side = document.querySelector("#pane-side");
        if (!side) return 0;
        let total = 0;
        side.querySelectorAll("span[aria-label]").forEach((el) => {
          const label = el.getAttribute("aria-label") || "";
          if (/unread|non lu|ungelesen|non lett|no le[ií]d/i.test(label)) {
            const n = parseInt((el.textContent || "").trim(), 10);
            if (!isNaN(n)) total += n;
          }
        });
        return total;
      }
      function check() {
        if (window.__rucheRecipeBadge) return; // une recette gère le compteur
        const title = fromTitle();
        if (title === null && appBadge === null) return; // compteur inconnu sur cette page
        const values = [title || 0, fromWhatsApp()];
        if (appBadge !== null) values.push(appBadge);
        let n = Math.max.apply(null, values);
        if (n === 0 && values.indexOf(-1) !== -1) n = -1;
        if (n !== last) { last = n; post(n); }
      }
      setInterval(check, 3000);
      document.addEventListener("DOMContentLoaded", check);
    })();
    """#

    /// Renvoie l'URL de la meilleure icône déclarée par la page (apple-touch-icon en priorité).
    static let bestIcon = #"""
    (function () {
      const links = Array.from(document.querySelectorAll(
        'link[rel~="icon"], link[rel="apple-touch-icon"], link[rel="apple-touch-icon-precomposed"]'));
      let best = null, bestSize = -1;
      for (const l of links) {
        if (!l.href || l.href.toLowerCase().endsWith(".svg")) continue;
        let size = 0;
        const m = (l.getAttribute("sizes") || "").match(/(\d+)x/);
        if (m) size = parseInt(m[1], 10);
        if ((l.rel || "").includes("apple-touch-icon")) size = Math.max(size, 180);
        if (size > bestSize) { bestSize = size; best = l.href; }
      }
      return best || (location.origin + "/favicon.ico");
    })();
    """#
}
