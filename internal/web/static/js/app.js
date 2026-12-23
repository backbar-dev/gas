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
      // A 503 leaves the list untouched. Keep a live region below the button
      // so its message is announced without moving the editor or Save.
      const form = this.$el;
      const post = form.getAttribute("hx-post");
      if (form.matches("form") && post && post === form.getAttribute("action")) {
        const status = document.createElement("div");
        status.setAttribute("role", "status");
        form.append(status);
        const ownPost = ({ detail }) =>
          detail.elt === form && detail.pathInfo?.requestPath === post;
        form.addEventListener("htmx:beforeRequest", event => {
          if (ownPost(event)) status.replaceChildren();
        });
        form.addEventListener("htmx:afterRequest", event => {
          if (!ownPost(event)) return;
          const { xhr } = event.detail;
          if (xhr.status !== 503) return;
          const delay = xhr.getResponseHeader("Retry-After");
          // Only describe a numeric wait of up to one hour. The person
          // decides when to resubmit the current draft.
          if (!/^[0-9]+$/.test(delay)) return;
          const seconds = Number(delay);
          if (seconds > 3600) return;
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
      const sent = event.detail?.requestConfig?.formData;
      if (event.detail?.successful && sent?.get(this.field) === this.text) {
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
