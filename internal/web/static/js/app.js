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
