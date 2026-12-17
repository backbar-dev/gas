// Moving around a page, the same as on the organisation's static sites:
// a link button beside each heading that has an id, a "Link copied" notice,
// a Top button after two screens, a masthead that tightens once the page
// scrolls, and the / key for the page's search box. Nothing here moves for
// a reader whose device asks for less motion: the stylesheet turns the
// transitions off, and scrolling jumps instead of gliding.
(() => {
  "use strict";
  const reduced = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const main = document.querySelector("main");
  const masthead = document.querySelector(".masthead");

  // The notice, announced politely to screen readers.
  let toast = null;
  let toastTimer = 0;
  function notify(text) {
    if (!toast) {
      toast = document.createElement("div");
      toast.className = "toast";
      toast.setAttribute("role", "status");
      toast.setAttribute("aria-live", "polite");
      document.body.appendChild(toast);
    }
    toast.textContent = text;
    toast.classList.add("is-shown");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove("is-shown"), 2200);
  }

  // A copy-link button beside each heading that has an id.
  if (main && navigator.clipboard) {
    for (const h of main.querySelectorAll("h2[id], h3[id]")) {
      // A dialog's title has an id for aria-labelledby, not for linking.
      if (h.closest("dialog")) continue;
      const b = document.createElement("button");
      b.type = "button";
      b.className = "copy-link";
      b.setAttribute("aria-label", "Copy a link to this section");
      b.title = "Copy a link to this section";
      b.textContent = "#";
      b.addEventListener("click", () => {
        const url = new URL(window.location.href);
        url.hash = h.id;
        navigator.clipboard.writeText(url.href).then(() => notify("Link copied"), () => {});
      });
      h.appendChild(b);
    }
  }

  // The Top button, after two screens.
  const top = document.createElement("button");
  top.type = "button";
  top.className = "to-top";
  top.setAttribute("aria-label", "Back to the top of the page");
  top.textContent = "Top";
  top.addEventListener("click", () => {
    window.scrollTo({ top: 0, behavior: reduced() ? "auto" : "smooth" });
    const target = main || document.body;
    if (!target.hasAttribute("tabindex")) target.setAttribute("tabindex", "-1");
    target.focus({ preventScroll: true });
  });
  if (main) main.after(top);
  else document.body.appendChild(top);

  let ticking = false;
  function onScroll() {
    ticking = false;
    const y = window.scrollY;
    top.classList.toggle("is-shown", y > window.innerHeight * 2);
    if (masthead) masthead.classList.toggle("is-compact", y > 40);
  }
  window.addEventListener("scroll", () => {
    if (!ticking) {
      ticking = true;
      window.requestAnimationFrame(onScroll);
    }
  }, { passive: true });
  onScroll();

  // Native navigation can wrap after a font loads. Publish its occupied
  // space through scroll-padding so links and in-page results share it.
  const tabs = document.querySelector(".tabbar");
  if (masthead && document.body.classList.contains("native") && window.ResizeObserver) {
    const insets = new ResizeObserver(() => {
      const root = document.documentElement.style;
      root.setProperty("--masthead-inset", Math.ceil(masthead.getBoundingClientRect().height) + "px");
      if (tabs?.offsetHeight) {
        const bottom = parseFloat(getComputedStyle(tabs).bottom) || 0;
        root.setProperty("--bottom-inset", Math.ceil(tabs.getBoundingClientRect().height + bottom) + "px");
      } else {
        root.removeProperty("--bottom-inset");
      }
    });
    insets.observe(masthead, { box: "border-box" });
    if (tabs) insets.observe(tabs, { box: "border-box" });
  }

  // Tab can reveal just the caret, leaving the field under a fixed bar.
  // Let the browser move focus first. Never move a pointer target or
  // interfere with a dialog, the navigation itself or an htmx swap.
  document.addEventListener("keydown", (e) => {
    if (e.key !== "Tab" || e.defaultPrevented) return;
    const previous = document.activeElement;
    requestAnimationFrame(() => {
      const active = document.activeElement;
      if (active === previous || !active.closest("main, .footer") ||
          active.closest("dialog, [popover]")) return;
      const rect = active.getBoundingClientRect();
      const start = Math.max(0, masthead?.getBoundingClientRect().bottom || 0) + 6;
      const end = (tabs?.getBoundingClientRect().top || innerHeight) - 6;
      if (rect.height > end - start) return;
      const offset = rect.top < start ? rect.top - start : Math.max(0, rect.bottom - end);
      if (offset) window.scrollBy({ top: offset, behavior: "instant" });
    });
  });

  // The / key puts the cursor in the page's search box, if it has one.
  document.addEventListener("keydown", (e) => {
    if (e.key !== "/" || e.ctrlKey || e.metaKey || e.altKey) return;
    const t = e.target;
    if (t instanceof HTMLElement && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
    const box = document.querySelector("input[type=search], [data-search]");
    if (!box) return;
    e.preventDefault();
    box.focus();
  });

  // A poll (an element with data-poll, see the kit's README) asks nothing
  // while the tab is hidden, and asks once more when the tab is shown, for
  // which its hx-trigger names visible-again.
  document.addEventListener("htmx:beforeRequest", (e) => {
    if (document.hidden && e.detail.elt.closest("[data-poll]")) e.preventDefault();
  });
  document.addEventListener("visibilitychange", () => {
    if (document.hidden || !window.htmx) return;
    for (const el of document.querySelectorAll("[data-poll]")) window.htmx.trigger(el, "visible-again");
  });
})();
