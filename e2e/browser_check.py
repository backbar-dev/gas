"""Open every page in a real browser and fail on anything the CSP blocks.

Unit tests cannot show that htmx and Alpine work under the app's Content
Security Policy; a browser can. This script signs in through the dev
stand-in, opens each page at desktop and phone width, and fails on any CSP
violation, console error or failed request. While the starter's notes are
still in the app, it then adds a note through the htmx form and checks the
Alpine counter; once the notes have been removed, it skips those steps.
It also prints warnings, which never fail the check, for the habits that
docs/DESIGN.md asks pages to avoid. Add each new page to PAGES.

    make run            # in one terminal
    python3 e2e/browser_check.py http://127.0.0.1:8080

Needs: pip install playwright && playwright install chromium
"""

import sys

from playwright.sync_api import Error as PlaywrightError
from playwright.sync_api import TimeoutError as PlaywrightTimeout
from playwright.sync_api import sync_playwright

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8080").rstrip("/")
PAGES = [
    ("/", None),
    ("/privacy", None),
    ("/notes", "staff@example.org|user"),
    ("/admin", "staff@example.org|user,admin"),
    ("/elements", None),
]
# Pages that must refuse, and show the app's error page while doing so.
REFUSED = {("/admin", "staff@example.org|user"): 403}
PAGES += list(REFUSED)
WIDTHS = [1280, 390]


def sign_in(page, identity):
    email, roles = identity.split("|")
    form_url = BASE + "/dev/identity"
    page.goto(form_url)
    page.fill("input[name=email]", email)
    page.fill("input[name=roles]", roles)
    page.click("form button")
    page.wait_for_url(lambda url: url != form_url)


def has_notes(browser, problems):
    """Look for the starter's notes and their phone link with scripts off."""
    ctx = browser.new_context(viewport={"width": 320, "height": 800}, java_script_enabled=False)
    page = ctx.new_page()
    sign_in(page, "staff@example.org|user")
    resp = page.goto(BASE + "/notes")
    if resp is not None and resp.status == 200:
        current = page.locator('nav a[href="/notes"][aria-current="page"]:visible')
        if not current.count():
            problems.append("The current /notes link is hidden or missing at 320px without scripts")
    ctx.close()
    return resp is not None and resp.status != 404


# Habits docs/DESIGN.md asks pages to avoid. Each is reported as a warning
# and never fails the check: the author may have a reason for the page.
DESIGN_JS = """(width) => {
  const out = [];
  const shown = el => { const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
  for (const a of document.querySelectorAll('.menu a')) {
    if (!shown(a)) continue;
    const s = getComputedStyle(a), lh = parseFloat(s.lineHeight) || parseFloat(s.fontSize) * 1.3;
    if (a.getBoundingClientRect().height - parseFloat(s.paddingTop) - parseFloat(s.paddingBottom) - parseFloat(s.borderBottomWidth) > lh * 1.5)
      out.push('the menu link "' + a.textContent.trim() + '" breaks across two lines');
  }
  const badges = [...document.querySelectorAll('main .badge')].filter(shown).length;
  if (badges > 12) out.push(badges + ' badges on one page; a column of states reads better as .status');
  const h1 = document.querySelectorAll('main h1').length;
  if (h1 !== 1) out.push(h1 + ' h1 headings; a page has exactly one');
  for (const t of document.querySelectorAll('main table'))
    if (!t.closest('.table-wrap')) out.push('a table outside .table-wrap, which cannot scroll on a phone');
  if (width >= 1024) {
    let widest = 0;
    for (const p of document.querySelectorAll('main p, main li, main dd')) {
      const text = p.textContent.trim();
      if (text.length < 160 || !shown(p)) continue;
      const lh = parseFloat(getComputedStyle(p).lineHeight) || 26;
      const lines = Math.max(1, Math.round(p.getBoundingClientRect().height / lh));
      if (lines > 1) widest = Math.max(widest, Math.round(text.length / lines));
    }
    if (widest > 85) out.push('a paragraph about ' + widest + ' characters wide; keep lines within the measure');
  }
  return out;
}"""


def main():
    problems = []
    warnings = []
    with sync_playwright() as p:
        browser = p.chromium.launch()
        notes = has_notes(browser, problems)
        pages = PAGES if notes else [pg for pg in PAGES if pg[0] != "/notes"]
        for width in WIDTHS:
            for path, identity in pages:
                ctx = browser.new_context(viewport={"width": width, "height": 900})
                page = ctx.new_page()
                if identity:
                    sign_in(page, identity)
                seen = []
                page.on("console", lambda m: seen.append(f"console {m.type}: {m.text}") if m.type in ("error", "warning") else None)
                page.on("pageerror", lambda e: seen.append(f"page error: {e}"))
                page.on("requestfailed", lambda r: seen.append(f"request failed: {r.url} ({r.failure})"))
                resp = page.goto(BASE + path)
                # For pages that load more content, wait for the result before measuring.
                page.evaluate("document.fonts.ready")
                want = REFUSED.get((path, identity), 200)
                if resp is None or resp.status != want:
                    seen.append(f"status {resp.status if resp else 'none'}")
                overflow = page.evaluate("document.documentElement.scrollWidth > window.innerWidth")
                if overflow:
                    seen.append("the page scrolls sideways")
                if want != 200:
                    # The browser logs the page's own refusal; that is the point.
                    seen = [s for s in seen if f"status of {want}" not in s]
                    if not page.locator("main h1").count():
                        seen.append("the refusal is not the app's error page")
                problems += [f"{path} at {width}px: {s}" for s in seen]
                if want == 200:
                    warnings += [f"{path} at {width}px: {w}" for w in page.evaluate(DESIGN_JS, width)]
                ctx.close()

        problems += check_wide_table(browser)
        if notes:
            problems += check_notes_form(browser)
        browser.close()

    for line in warnings:
        print("WARN", line)
    for line in problems:
        print("FAIL", line)
    if problems:
        sys.exit(1)
    extra = ", the htmx form, a refused note, the counter and the menu" if notes else "; the starter's notes are gone, so the form steps were skipped"
    print(f"ok: {len(pages) * len(WIDTHS)} page views{extra}")


def check_wide_table(browser):
    """A table wider than a phone scrolls inside its .table-wrap, and never
    makes the page scroll sideways, even with a visually hidden label in a
    header cell. Such a label is positioned absolutely, and without a
    positioned wrapper it escapes the wrapper's scrolling and widens the
    page (clean-room round 4)."""
    ctx = browser.new_context(viewport={"width": 390, "height": 900})
    page = ctx.new_page()
    page.goto(BASE + "/elements")
    page.evaluate("document.fonts.ready")
    widened = page.evaluate(
        """() => {
            const table = document.querySelector('.table-wrap table');
            if (!table) return false;
            table.style.minWidth = '60rem';
            const label = document.createElement('span');
            label.className = 'visually-hidden';
            label.textContent = 'Actions';
            const th = document.createElement('th');
            th.scope = 'col';
            th.appendChild(label);
            table.querySelector('thead tr').appendChild(th);
            return true;
        }"""
    )
    problems = []
    if not widened:
        problems.append("/elements has no table inside .table-wrap to check")
    elif page.evaluate("document.documentElement.scrollWidth > window.innerWidth"):
        problems.append("/elements at 390px: a wide table with a visually hidden header label makes the page scroll sideways")
    ctx.close()
    return problems


def check_note_navigation(page):
    """Tab must reveal the whole field, even between the two phone bars."""
    problems = []
    page.set_viewport_size({"width": 320, "height": 480})
    page.evaluate("document.fonts.ready")
    if page.evaluate("document.documentElement.scrollWidth > innerWidth"):
        problems.append("the notes page scrolls sideways at 320px")
    page.focus("#note-body")
    page.keyboard.press("Shift+Tab")
    page.evaluate("window.scrollTo(0, 0)")
    page.keyboard.press("Tab")
    if not page.evaluate("""async () => {
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        const field = document.querySelector('#note-body');
        const r = field.getBoundingClientRect();
        const tabs = document.querySelector('.tabbar');
        return document.activeElement === field &&
            r.top >= document.querySelector('.masthead').getBoundingClientRect().bottom &&
            r.bottom <= (tabs?.getBoundingClientRect().top || innerHeight);
    }"""):
        problems.append("Tab left the new note field partly hidden on a short phone")
    if page.evaluate("""() => {
        const top = document.querySelector('.to-top:not(.is-shown)');
        if (!top) return false;
        top.focus({preventScroll: true});
        return document.activeElement === top;
    }"""):
        problems.append("the hidden Top button is still available to keyboard users")

    if not page.evaluate("""() => {
        if (!document.body.classList.contains('native')) return true;
        const style = getComputedStyle(document.documentElement);
        const top = document.querySelector('.masthead').getBoundingClientRect().bottom;
        const bottom = document.querySelector('.tabbar')?.getBoundingClientRect().top || innerHeight;
        return parseFloat(style.scrollPaddingTop) >= top - 1 &&
               parseFloat(style.scrollPaddingBottom) >= innerHeight - bottom - 1;
    }"""):
        problems.append("native scroll padding leaves targets under navigation")

    # A long list brings Top into view. It must leave the footer clickable.
    page.set_viewport_size({"width": 1280, "height": 480})
    page.evaluate("""() => {
        const row = document.createElement('p');
        row.textContent = 'Long note. '.repeat(500);
        document.querySelector('#note-list').append(row);
        window.scrollTo(0, document.body.scrollHeight);
    }""")
    page.wait_for_selector(".to-top.is-shown", timeout=5000)
    if not page.evaluate("""() => {
        const top = document.querySelector('.to-top').getBoundingClientRect();
        const footer = document.querySelector('.footer').getBoundingClientRect();
        return top.top >= 0 && top.bottom <= footer.top;
    }"""):
        problems.append("Top is offscreen or covers the footer")

    # An embedded list can use container queries. Its content must not
    # determine how much space the host gives it next to the sidebar.
    if not page.evaluate("""() => {
        const main = document.querySelector('main');
        const workspace = document.createElement('div');
        workspace.style.containerType = 'inline-size';
        workspace.textContent = 'Notes';
        main.replaceChildren(workspace);
        const box = workspace.getBoundingClientRect();
        const sidebar = document.querySelector('[data-nav="sidebar"] .masthead-nav');
        const edge = sidebar?.getBoundingClientRect().right || 0;
        if (box.left < edge - 1 || box.right > innerWidth || box.width < innerWidth / 2) return false;
        // When there is no menu, the page should be centred again.
        sidebar?.remove();
        const page = main.getBoundingClientRect();
        return Math.abs(page.left - (document.documentElement.clientWidth - page.right)) <= 1;
    }"""):
        problems.append("a contained list lost its space beside the navigation")
    page.set_viewport_size({"width": 390, "height": 900})
    page.goto(BASE + "/notes")
    return problems


def check_notes_form(browser):
    """The starter's htmx form and Alpine counter, at phone width."""
    problems = []
    ctx = browser.new_context(viewport={"width": 390, "height": 900})
    page = ctx.new_page()
    errors = []
    page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
    sign_in(page, "staff@example.org|user")
    page.goto(BASE + "/notes")
    problems += check_note_navigation(page)
    page.fill("#note-body", "Hello")
    counter = page.inner_text(".hint")
    if counter != "1995 characters left":
        problems.append(f"Alpine counter reads {counter!r}")
    submit = page.locator('form[action="/notes"] button[type=submit]')
    status = page.locator('form[action="/notes"] [role=status]')

    # A refused save leaves the list, draft and controls in place.
    def positions():
        return page.locator('form[action="/notes"] :is(textarea, button)').evaluate_all(
            """els => els.map(el => {
                const {x, y, width, height} = el.getBoundingClientRect();
                return [x, y, width, height];
            })""")

    page.evaluate("document.fonts.ready")
    original = positions()
    notes = page.locator("#note-list").inner_html()
    for code, reason, delay, message in (
        (503, "Service Unavailable", "1", "Please try again in a few seconds."),
        (503, "Service Unavailable", "60", "Please try again in 60 seconds."),
        (401, "Unauthorized", "", "Sign in again in a new tab, then save your note here."),
        (403, "Forbidden", "", "You can’t save this note. Copy your draft before leaving."),
        (413, "Payload Too Large", "", "This note is too large. Shorten it and save again."),
    ):
        before = len(errors)
        page.route(BASE + "/notes", lambda route: route.fulfill(
            status=code, headers={"Retry-After": delay} if delay else {}, body=""
        ), times=1)
        submit.click()
        status.get_by_text(message, exact=True).wait_for(state="visible")
        # Ignore one browser error and one htmx error for this specific POST.
        for expected in (
            f"Failed to load resource: the server responded with a status of {code} ({reason})",
            f"Response Status Error Code {code} from /notes, [object HTMLElement]",
        ):
            if expected in errors[before:]:
                del errors[errors.index(expected, before)]
        if not page.locator("#note-list").is_visible() or page.locator("#note-list").inner_html() != notes:
            problems.append(f"HTTP {code} hid or changed saved notes")
        if status.inner_text() != message or submit.is_disabled():
            problems.append(f"HTTP {code} did not leave a clear way to retry")
        if code == 401 and not status.locator('a[href="/notes"][target="_blank"]').count():
            problems.append("signing in again would leave the unsaved draft")
        if page.input_value("#note-body") != "Hello":
            problems.append(f"HTTP {code} changed the draft")
        current = positions()
        if current != original:
            problems.append(f"HTTP {code} moved the controls from {original} to {current}")

    # Start the next draft while the retry is still in flight.
    def start_next_note(route):
        if submit.is_enabled():
            problems.append("a second click can queue an unintended save")
        page.fill("#note-body", "Next note")
        route.continue_()

    page.route(BASE + "/notes", start_next_note, times=1)
    submit.click()
    page.wait_for_selector("#note-list li:has-text('Hello')")
    page.wait_for_selector("form.htmx-request", state="detached")
    if status.inner_text():
        problems.append("the busy message remained after a successful save")
    if page.input_value("#note-body") != "Next note":
        problems.append("saving the previous note cleared the new draft")
    else:
        submit.click()
        page.wait_for_selector("#note-list li:has-text('Next note')")
        page.wait_for_selector("form.htmx-request", state="detached")
        if page.input_value("#note-body"):
            problems.append("the form was not cleared after saving")
    if page.url != BASE + "/notes":
        problems.append(f"htmx did not handle the form; the page moved to {page.url}")
    # The insert succeeds but its reply is lost at the gateway. Checking
    # the saved list must not send the draft a second time, even in the URL.
    def lose_reply(route):
        if route.fetch().status != 200:
            problems.append("could not save the note before dropping its reply")
        route.fulfill(status=502, body="")

    def check_after_missing_reply(text, respond):
        before = len(errors)
        page.fill("#note-body", text)
        page.route(BASE + "/notes", respond, times=1)
        submit.click()
        check = status.get_by_role("button", name="Check saved notes")
        check.wait_for(state="visible")
        for expected in (
            "Failed to load resource: the server responded with a status of 502 (Bad Gateway)",
            "Response Status Error Code 502 from /notes, [object HTMLElement]",
        ):
            if expected in errors[before:]:
                del errors[errors.index(expected, before)]
        if submit.is_enabled():
            problems.append("the writer could repeat an unconfirmed save before checking")
        with page.expect_request("**/notes*") as checked:
            check.click()
        if checked.value.method != "GET" or checked.value.url != BASE + "/notes":
            problems.append("checking saved notes sent more than a plain GET")

    check_after_missing_reply("Check this note once", lose_reply)
    status.get_by_role("checkbox", name="Save another copy of this note").wait_for(state="visible")
    if page.input_value("#note-body") != "Check this note once":
        problems.append("checking saved notes cleared the draft")
    if page.locator("#note-list .note-body").first.inner_text() != "Check this note once":
        problems.append("checking saved notes did not show the committed note")

    # A note missing from the list could still be pending or older than the last 50.
    check_after_missing_reply("Outside the visible list", lambda route: route.fulfill(status=502, body=""))
    repeat = status.get_by_role("checkbox", name="Save again even if this adds a second copy")
    repeat.wait_for(state="visible")
    if repeat.is_checked():
        problems.append("the writer did not choose to send the same draft again")
    submit.click()
    if page.input_value("#note-body") != "Outside the visible list":
        problems.append("the writer could repeat an unconfirmed note without choosing to")
    page.fill("#note-body", "Another note")
    repeat.wait_for(state="detached")

    # Even a successful reply can be an empty response or the whole
    # page after a redirect. Neither is the result of this save.
    for code, body in ((200, '<main><section id="note-list">Older list</section></main>'), (204, "")):
        draft = f"Interrupted save {code}"
        check_after_missing_reply(draft, lambda route: route.fulfill(
            status=code, content_type="text/html", body=body
        ))
        repeat.wait_for(state="visible")
        if page.input_value("#note-body") != draft:
            problems.append(f"reply {code} lost the draft")

    # A refused note keeps its text and shows why. Spaces pass the
    # browser's required check, and the server refuses them.
    before = len(errors)
    page.fill("#note-body", "   ")
    submit.click()
    page.wait_for_selector("#note-list .error")
    # The refusal is a 422 by design; the browser and htmx both log it.
    # Any other console error during this step still fails the check.
    errors[before:] = [e for e in errors[before:] if "422" not in e]
    if page.input_value("#note-body") != "   ":
        problems.append("a refused note cleared the text box")
    if "between 1 and 2,000 characters" not in page.inner_text("#note-list .error"):
        problems.append("a refused note did not say why")
    # An emoji counts as one character, as the server counts it.
    page.fill("#note-body", "\U0001F600")
    if page.inner_text(".hint") != "1999 characters left":
        problems.append(f"an emoji counted as {page.inner_text('.hint')!r}")
    if page.is_visible(".tabbar"):
        page.click('.tabbar [popovertarget="account"]')
        menu = page.locator("#account")
    else:
        page.click(".menu-button")
        menu = page.locator(".menu")
    # The dev profile has no gateway. Capture the real form submission.
    action = BASE + "/_backbar/sign-out"
    # A 204 can leave Playwright waiting for navigation after the POST.
    # Return a document so the click can finish.
    page.route(action, lambda route: route.fulfill(
        content_type="text/html", body="<!doctype html><title>Done</title>"
    ), times=1)
    with page.expect_request(action, timeout=5000) as sent:
        menu.get_by_role("button", name="Sign out", exact=True).click()
    if sent.value.method != "POST":
        problems.append("Sign out did not submit the form")
    problems += [f"/notes form: console error: {e}" for e in errors]
    ctx.close()
    return problems


if __name__ == "__main__":
    try:
        main()
    except PlaywrightTimeout as e:
        first = str(e).splitlines()[0]
        sys.exit(f"FAIL the browser waited too long: {first}\n"
                 f"Check that the app is running at {BASE} (make run), and that every page in PAGES "
                 "and every element the checks wait for still exists.")
    except PlaywrightError as e:
        first = str(e).splitlines()[0]
        sys.exit(f"FAIL the browser could not finish: {first}\nCheck that the app is running at {BASE} (make run).")
