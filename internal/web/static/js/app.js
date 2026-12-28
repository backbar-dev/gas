// The app's behaviour. Alpine's CSP build cannot evaluate expressions written
// in the HTML, so every component is defined here with Alpine.data and the
// templates refer to it by name (x-data="counter"). Attributes may name a
// property or call a method, nothing more.
document.addEventListener("alpine:init", () => {
  // The masthead menu on narrow screens.
  Alpine.data("menu", () => ({
    open: false,
    toggle() { this.open = !this.open; },
    get expanded() { return this.open ? "true" : "false"; },
    get menuClass() { return this.open ? "is-open" : ""; },
  }));

  // A successful HTTP status alone does not confirm a save. An empty
  // reply leaves the original target in place or removes it.
  function updatedNotes({ target }) {
    const list = document.getElementById("note-list");
    return list && list !== target;
  }

  // A lost reply can follow a successful insert. Read the list without
  // sending the draft, even in the query string. Never replay the POST.
  function checkNotes(form, box, status, submitted) {
    const previous = document.getElementById("note-list");
    const save = form.querySelector("button[type=submit]");
    if (!previous || !save) return;
    previous.hidden = true;
    save.disabled = true;

    const message = document.createElement("p");
    message.className = "hint";
    message.textContent = "We couldn’t confirm the save. Check the latest notes before saving again.";
    const check = document.createElement("button");
    check.type = "button";
    check.className = "button button--primary";
    check.textContent = "Check saved notes";
    check.setAttribute("hx-get", "/notes");
    check.setAttribute("hx-params", "none");
    check.setAttribute("hx-select", "#note-list");
    check.setAttribute("hx-disabled-elt", "this");
    status.className = "actions";
    status.replaceChildren(message, check);
    check.addEventListener("htmx:afterRequest", ({ detail }) => {
      const list = document.getElementById("note-list");
      if (!detail.successful || !list || list === previous) {
        // A response without the list must leave a target for the next check.
        if (!list) form.after(previous);
        message.textContent = "We couldn’t check the list. Please try again.";
        return;
      }
      save.disabled = false;
      status.replaceChildren(message);
      // Notes are shared. Equal text cannot tell us who wrote it.
      const recent = new Set(Array.from(list.querySelectorAll(".note-body"), note => note.textContent));
      const label = document.createElement("label");
      label.className = "check";
      const copy = document.createElement("input");
      copy.type = "checkbox";
      copy.required = true;
      const caption = document.createTextNode("");
      label.append(copy, caption);
      // A save can finish after the check or fall outside the latest 50.
      // Only a different draft can proceed without deciding about a copy.
      let previousResult;
      function compare() {
        const text = box.value.trim();
        let result = "uncertain";
        if (recent.has(text)) result = "match";
        else if (submitted != null && text !== submitted.trim()) result = "changed";
        copy.checked = false;
        if (result === previousResult) return;
        previousResult = result;
        if (result === "changed") {
          label.remove();
          message.textContent = "Your draft is different. Save it as a new note when you’re ready.";
          return;
        }
        if (result === "match") {
          message.textContent = "A recent note has the same text. If one copy is enough, you’re done.";
          caption.textContent = "Save another copy of this note";
        } else {
          message.textContent = "Your note isn’t in the latest list. It may still have been saved.";
          caption.textContent = "Save again even if this adds a second copy";
        }
        if (!label.isConnected) status.append(label);
      }
      compare();
      box.addEventListener("input", compare);
      form.addEventListener("htmx:beforeRequest", () => {
        box.removeEventListener("input", compare);
      }, { once: true });
    });
    htmx.process(check);
  }

  // Characters left in a text box. The limit comes from data-max on the
  // component's own element, read once in init: inside a getter, $el is the
  // element doing the reading, not the component.
  Alpine.data("counter", () => ({
    text: "",
    field: "",
    max: 0,
    init() {
      this.max = Number(this.$el.dataset.max) || 0;
      // Keep what the page was rendered with, such as a refused form shown
      // again: x-model would otherwise replace it with the empty default.
      const box = this.$el.querySelector("textarea, input[type=text]");
      if (box) {
        this.field = box.name;
        this.text = box.value;
      }
      // A second click must not queue a post of whatever is typed next.
      // Let htmx disable just the submit button while the form is in flight.
      if (this.$el.matches("form[hx-post]:not([hx-disabled-elt])")) {
        this.$el.setAttribute("hx-disabled-elt", "find button[type=submit]");
      }
      // Announce failures below Save without moving the editor or button.
      const form = this.$el;
      const post = form.getAttribute("hx-post");
      if (form.matches("form") && post && post === form.getAttribute("action")) {
        const notes = post === "/notes" && form.getAttribute("hx-target") === "#note-list" && box;
        if (notes) {
          // Accept only a top-level list. A whole page after a redirect
          // can contain an older list nested inside the page.
          form.setAttribute("hx-select", "#note-list:not(* *)");
          form.setAttribute("hx-swap", "outerHTML ignoreTitle:true");
        }
        const status = document.createElement("div");
        status.setAttribute("role", "status");
        form.append(status);
        const ownPost = ({ detail }) =>
          detail.elt === form && detail.pathInfo?.requestPath === post;
        form.addEventListener("htmx:beforeRequest", event => {
          if (ownPost(event)) {
            status.removeAttribute("class");
            status.replaceChildren();
          }
        });
        form.addEventListener("htmx:afterRequest", event => {
          if (!ownPost(event)) return;
          const { xhr } = event.detail;
          if (notes) {
            // Both a save and a validation error bring back a new list.
            if (updatedNotes(event.detail)) return;
            // An empty selection may have removed the target for the check.
            if (!document.getElementById("note-list")) form.after(event.detail.target);
            // A refusal from the POST itself leaves the draft editable. A
            // redirected response cannot tell us whether the note was saved.
            if (xhr.responseURL === form.action && [401, 403, 413].includes(xhr.status)) {
              const detail = document.createElement("span");
              status.className = "field-error";
              status.replaceChildren(detail);
              if (xhr.status === 401) {
                const link = document.createElement("a");
                link.href = post;
                link.target = "_blank";
                link.rel = "noopener noreferrer";
                link.textContent = "Sign in again in a new tab";
                detail.append(link, ", then save your note here.");
              } else {
                detail.textContent = xhr.status === 413
                  ? "This note is too large. Shorten it and save again."
                  : "You can’t save this note. Copy your draft before leaving.";
              }
              return;
            }
          } else if (xhr.status > 0 && xhr.status < 500) return;
          const delay = xhr.status === 503 ? xhr.getResponseHeader("Retry-After") : null;
          // A planned pause supplies a numeric wait of up to one hour.
          const seconds = Number(delay);
          if (!/^[0-9]+$/.test(delay) || seconds > 3600) {
            if (notes) {
              const sent = event.detail.requestConfig?.formData;
              checkNotes(form, box, status, sent?.get(this.field));
            }
            return;
          }
          const message = document.createElement("p");
          message.className = "error";
          message.textContent = seconds <= 5
            ? "Please try again in a few seconds."
            : `Please try again in ${seconds} seconds.`;
          status.replaceChildren(message);
        });
      }
    },
    // Characters as the server counts them (Unicode code points), so an emoji
    // counts once, not twice. The server decides; this only informs.
    get remaining() {
      const left = this.max - Array.from(this.text).length;
      if (left < 0) {
        return -left === 1 ? "1 character over the limit" : -left + " characters over the limit";
      }
      return left === 1 ? "1 character left" : left + " characters left";
    },
    clear(event) {
      // Leave a newer draft in place when an earlier save completes.
      if (event.detail?.target?.id === "note-list" && !updatedNotes(event.detail)) return;
      const sent = event.detail?.requestConfig?.formData;
      if (event.detail?.elt === this.$el && event.detail.successful &&
          sent?.get(this.field) === this.text) {
        this.text = "";
      }
    },
  }));

  // A dialog that asks before something that cannot be undone. A button
  // with x-on:click="ask" opens the <dialog x-ref="dialog"> inside the
  // component, and x-on:click="cancel" closes it. The confirming button is
  // an ordinary submit button in a form inside the dialog.
  Alpine.data("confirm", () => ({
    ask() { this.$refs.dialog.showModal(); },
    cancel() { this.$refs.dialog.close(); },
  }));
});
