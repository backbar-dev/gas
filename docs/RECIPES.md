# Recipes

Worked examples of the changes an app most often needs. Each one follows the
rules in `AGENTS.md`, and each one compiles as written. After any of them,
merge the examples into the existing lists in `backbar.yaml`, then
run `make test`, `make lint` and `make generate`, and commit what changed.

## A page for signed-in people

Register the route with its access level in `Routes`
(`internal/web/server.go`):

```go
rt.HandleFunc("GET /rota", access.Role("user"), s.rota)
```

```yaml
routes:
  - {path: /rota, methods: [GET], who: user}
```

Write the handler in a file named after the area of the site, such as
`internal/web/rota.go`:

```go
package web

import (
	"net/http"

	"github.com/backbar-dev/circuit/gateway"
)

func (s *Server) rota(w http.ResponseWriter, r *http.Request) {
	id, _ := gateway.From(r.Context()) // who is signed in
	s.render(w, r, http.StatusOK, "rota.html", "Rota", map[string]any{"Name": id.Display()})
}
```

Then add `internal/web/templates/rota.html`:

```html
{{define "content"}}
<h1>Rota</h1>
<p>You are signed in as {{.Data.Name}}.</p>
{{end}}
```

Run `make generate`: the new path appears in the Caddy snippet with the same
guard. Add the page to `PAGES` in `e2e/browser_check.py`, and add a test in
`internal/web/web_test.go` that requests it as someone who should be admitted
and as someone who should not.

Open the page from a link and use the first control as soon as it appears.
For a text field, check that the first tap places the cursor and the first
letter appears. Try this with scripts on and off.

## A page for one role

Declare the role under `roles` in `backbar.yaml`, with the label the sign-in
service's administrator will see:

```yaml
roles:
  - name: reviewer
    label: Reviewer
  - name: coordinator
    label: Coordinator
```

Then name it on the route:

```go
rt.HandleFunc("GET /reports", access.Role("reviewer"), s.reports)
```

```yaml
routes:
  - {path: /reports, methods: [GET], who: reviewer}
```

The sign-in service's administrator decides who holds each role, on the
app's page there: everyone at one organisation's domain, a list, or named
people. The app never stores who holds a role. To show something only to a
role's holders within a page, test it in the template with
`{{if .Identity.HasRole "reviewer"}}`.

## Pages under one path share one access level

Caddy guards by path prefix. A route with a wildcard, such as
`/cases/{id}`, guards everything under `/cases/`, so a coordinators-only
action cannot live at `/cases/{id}/select` while staff read
`/cases/{id}`; `make generate` stops with an error naming the two routes.
Give actions with a narrower level their own prefix:

```go
rt.HandleFunc("GET /cases/{id}", access.Role("user"), s.showCase)
rt.HandleFunc("POST /selection/{id}", access.Role("coordinator"), s.setSelection)
```

```yaml
routes:
  - {path: /cases/**, methods: [GET], who: user}
  - {path: /selection/**, methods: [POST], who: coordinator}
```

## A change to the database

Add a new numbered file; never edit one that has been merged.
`internal/store/migrations/0002_bookings.sql`:

```sql
CREATE TABLE bookings (
    id         INTEGER PRIMARY KEY,
    starts_on  TEXT NOT NULL, -- YYYY-MM-DD
    room_name  TEXT NOT NULL
);
CREATE INDEX bookings_starts_on ON bookings(starts_on);
```

Then a file for the concern, `internal/store/bookings.go`. Every value is a
parameter:

```go
package store

import "context"

// Booking is one room booking.
type Booking struct {
	ID       int64
	StartsOn string
	RoomName string
}

// BookingsFrom lists the bookings on or after a date, earliest first.
func (s *Store) BookingsFrom(ctx context.Context, day string) ([]Booking, error) {
	rows, err := s.db.QueryContext(ctx,
		`SELECT id, starts_on, room_name FROM bookings WHERE starts_on >= ? ORDER BY starts_on`, day)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Booking
	for rows.Next() {
		var b Booking
		if err := rows.Scan(&b.ID, &b.StartsOn, &b.RoomName); err != nil {
			return nil, err
		}
		out = append(out, b)
	}
	return out, rows.Err()
}
```

The store holds one connection, so read every row into a slice, as above,
before issuing another query.

## Adapting the starter's notes

Everyone who can open the notes page can read the newest 50 entries.
Older entries stay in the database. The app stores no author. Keep this
pattern for shared text when those limits fit the task. Keep the
sharing notice visible so people know who can read each entry. See
[Decide who can see each record](DECISIONS.md#4-decide-who-can-see-each-record).

For a shared shift log, keep `/notes`, the notes table and the form
responses in [Conventions](CONVENTIONS.md).

Use the app's words in `notes.html`, `_note_list.html` (including the empty
state), `handlers.go` (title and validation), `home.html`, both menus in
`layout.html`, `admin.html` and the examples in `elements.html`.
In `internal/web/static/js/app.js`, change the messages and buttons that
appear when a save gets no reply. Update the record label and reason in
`backbar.yaml` and the descriptions in `design-docs/`.

Match the wording and selectors in `web_test.go`, `native_test.go` and
`e2e/browser_check.py`. Check both form paths after a save and a refusal.
The browser check also drops a reply after a save. Make sure the writer
can check the list without sending the entry again. Reopen the page and
check that the entry appears once. Run `make generate`, commit the
generated changes, then run `make ci`.

## Changing the data an app stores

Keep the data choices in `internal/store`. For a status with a fixed set of
values, use the same constants in the writer and in `allowed` in `data.go`.
For example, for a request with two possible states, add this entry.

```go
{Table: "requests", Column: "status", Values: []string{Submitted, Closed}},
```

Keep database initialisation in `Prepare` and put work that affects anyone
outside the app in `OnActive`. This lets a private start check the migrated
database without running jobs or sending mail.

When the format or meaning of stored values changes without a schema
change, add a new numbered migration. If no SQL needs to run, the file
can contain just a comment such as `-- New timestamps include milliseconds`.
Its digest changes the image's data label. Check in `TestReleaseData` that
each release reads the other's timestamps correctly. A changed label
alone cannot make the earlier release understand a new format.

For a migration that intentionally removes data or rewrites stored values,
add one `-- changes-data: table.column` line per affected column. Use the
table and column names from before the migration, for example
`-- changes-data: requests.status` when rewriting request statuses. Use
`-- changes-data: table.*` for a removed table or lost records. Use the
same specific reason in the migration's `-- destroys-data: <reason>`
line and in `provisional: HARD: destroys-data: <file name>: <reason>`
in the Decisions section of `design-docs/_index.md`. The owner confirms
the decision by removing only `provisional: HARD: ` and keeping the
rest of the line.

Run `make generate` and review `deploy/data.json` and the generated
`run.backbar.data` label in `Dockerfile` alongside the migration. The file
records the schema, migration digests, allowed values and declarations.
Never set a compatibility flag by hand.

Keep `TestReleaseData` in `internal/store/release_data_test.go`. Use
representative records and check their exact values. Choose the earlier
version in this repository before making the change.

- For setup, run `BASE=$(git rev-parse HEAD)` in the untouched starter.
- For your first feature, commit the completed setup and run
  `BASE=$(git rev-parse HEAD)` again before editing. Repeat this in the
  destination repository if you bring a feature across from an offline trial.
- For an installed app, ask the operator which commit is running. Make sure
  that commit is available locally and set `BASE` to its full hash.

After the change, run the checker in the same shell from the app root.
It uses the Circuit version in `go.mod`.

```sh
go run github.com/backbar-dev/circuit/cmd/kitcompat -base "$BASE" .
```

Circuit uses the current test file in both versions. The previous version
saves first, the new version reads and saves, the previous version reads
and saves again, then the new version checks all three writes. The check
uses the real stores and a disposable database. When migrations change,
Circuit also runs the previous version’s tests against the new migrations.

If the previous version still reads `body`, renaming it to `message` breaks
rollback even if the new version passes its own tests. Keep `body` for
writes and read it as `body AS message`. Hold the release if `kitcompat`
fails, even when the owner has confirmed the change.

### A save that loses its confirmation

With scripts on, Shared notes keeps the draft after a lost reply. **Check saved
notes** reads the latest 50 notes without sending the draft. Two people
can write the same text. A saved note can also fall off that list or arrive
after the check. The writer confirms a possible second copy before sending
the same draft again. A different draft can be saved straight away unless
its text matches a recent note.

Without scripts, the browser may show an error page. Use Back to return
to the form. The browser may have kept the draft. In a new app, the link
below the draft opens the latest notes in a separate tab. Check the list
before submitting again. Reloading the error page can repeat the save.

A database can pass `kitcompat` and still accept the same form twice.
Use an existing business rule if it identifies one submission, such as
one entry per person per day. Otherwise store a unique attempt key with
the record. Both the new version and the one you can roll back to must
recognise it.

Interrupt the reply after a save commits, roll back and retry the original
form. You should find one record. If the draft changed, keep it until the
person explicitly chooses to add a separate record. Make that choice
distinct from a second click on Save. If the original request never arrived,
the edited draft should save normally.

### Trying a migration on local preview data

Stop the preview first. The hourly snapshot can be older than the last
save. Use SQLite’s `.backup` command on `data/dev.db` (or your `DEV_DB`)
to make a fresh copy in a new location outside `data/snapshot/`. Check the
last expected save in the copy. `deploy/data.json` contains no saved records.

Keep the backup unchanged. Make one disposable working copy of it.
Use the same absolute path for each run. Stop one version before starting
the next.

1. In the new checkout, run
   `DEV_DB=/absolute/path/to/working-copy.db make run`. Check the last save
   in the browser and add a record you can recognise.
2. Run the same command in the previous checkout. Check that it reads the
   new record and add another.
3. Switch back to the new checkout. Run the same command and check that
   both additions appear exactly once alongside the original records.

Starting from a fresh backup in step 2 would miss a rollback failure.
The development server puts the automatic snapshot under `snapshot/` beside
the database. With `DEV_DB=/tmp/trial/working-copy.db` the snapshot goes to
`/tmp/trial/snapshot/working-copy.db`. The default stays `data/snapshot/dev.db`.
Stop one checkout before starting the next.

## Removing the starter's notes

### Add the new storage

Add the real feature and use a new migration for its storage. Keep the
notes feature, its tests and the original `TestReleaseData`. Run the
previous-release check above and release this change before removing the
notes code.

### Switch the test scenario and remove the notes feature

Once the previous release has the real feature, replace the notes scenario
in `internal/store/release_data_test.go` with one that reads and writes the
new feature through the store API shared by both releases. Remove the
notes code and tests in this change. Keep the notes table and all historical
SQL so the previous release and its tests can still use the table.

1. In `internal/web/server.go`, delete the two `/notes` routes, and make sure
   another route still uses `access.Role("user")`, as `AGENTS.md` requires.
   In `cmd/server/main.go`, change `ReadyPage("/notes")` to use the new
   signed-in page in the same release. Choose a GET that opens even when
   there are no records. It must read only local data and return 200
   without redirecting. The app checks the page before it reports ready.
   Delete the notes handlers from `internal/web/handlers.go`, and the
   templates `notes.html` and `_note_list.html`. Keep `renderPartial` in
   `render.go` for the app's own htmx responses.
2. Delete `internal/store/notes.go` and the notes tests in
   `internal/store/store_test.go` and `internal/web/web_test.go`.
3. Remove `/notes` under `routes` and `notes` under `circuit.records` in
   `backbar.yaml`. Remove the `note.*` rows in `design-docs/access-matrix.md`
   and their `matrixActions` entries. Remove the `notes` entry in
   `matrixSeeds` in `internal/web/access_matrix_test.go`.
4. Remove the links to `/notes` from `layout.html` and `home.html`, and the
   note count from `admin.html` and from the `admin` handler. Retarget the
   remaining `/notes` checks in `web_test.go`, `native_test.go`,
   `busy_test.go`, `cmd/server/twoinstance_test.go` and
   `scripts/standalone-check.sh`. Check the new page and its sign-in
   prompt in `web_test.go` and the page title and navigation in
   `native_test.go`. In `internal/web/static/js/app.js`, remove
   `checkNotes`, `updatedNotes` and their calls. Remove the counter’s
   checks for `/notes` and `#note-list`. Keep the handling of a planned
   pause for other forms. Exercise the app’s own recovery path in
   `e2e/browser_check.py`.
   In `docs/STANDALONE.md`, change the query for checking the last save
   to use the app's own tables. Try a save and then a change to an older
   record. The newest row number alone cannot show that edit.
   Point the requests in `perf/k6/browse.js` and `perf/k6/write.js` at the
   app's own pages, or delete `write.js` until the app has a form to test.
   If you use `make estate`, retarget both requests in `estate/k6/estate.js`.
   Seed the app's own tables instead of the notes in the parts of
   `cmd/seed/main.go` marked "The notes", and in `seedPlanData` in
   `internal/web/plans_test.go`, which `TestQueryPlans` reads its plans on.
   The template's own tests of the notes in `perf/plantest/` and
   `perf/perftest/` skip, saying why, once `backbar.yaml` declares no notes.
5. Replace the made-up notes in `internal/web/templates/elements.html`,
   which `make run` serves at `/elements`, with examples in the app's own
   words, so that the elements are shown as the app will use them.
6. In `AGENTS.md`, name the route that now serves people with the
   `user` role. Remove the starter’s example migration number. If a table
   is private, update the comment in `.github/workflows/mutation.yml`
   that describes the starter’s public table. Keep the checks in place.

`e2e/browser_check.py` skips its notes steps once `/notes` answers 404. Add
the app's own pages to its `PAGES` list. An app started before
`scripts/init.sh` removed `template-docs/` may delete that folder, which
describes the template rather than the app.

### Retire the unused table if needed

Wait until the previous release and its tests no longer use the notes
table. If the table can be retired, agree with the owner on what will
happen to the remaining records and put the same reason in the new
migration and the decisions log. For example, if only discarded demo
records remain, use the next available migration number, such as
`internal/store/migrations/0003_drop_notes.sql`.

```sql
-- destroys-data: only discarded demo records remain in the retired notes table
-- changes-data: notes.*
DROP TABLE notes;
```

Add `provisional: HARD: destroys-data: 0003_drop_notes.sql: only discarded demo records remain in the retired notes table`
to the Decisions section of `design-docs/_index.md`. Keep the entry after the
owner confirms the reason and removes the provisional marker. Leave
`0001_init.sql` and the other historical migrations intact.

For each stage, run `make generate`, review `deploy/data.json` and the
`run.backbar.data` label in `Dockerfile`, and run `make ci` and the
previous-release check before publication.

## Records that belong to one person

The starter's notes are shared: everyone who can sign in reads them all, and
`backbar.yaml` declares them `public` under `circuit.records`. When a record belongs to
one person, declare its table there as well, with who may read it and who may
change it, and agree both rules with the author first:

```yaml
circuit:
  records:
    - table: drafts
      label: Drafts
      owner: owner_email
      read: private
      change: private
```

`private` admits only the person who added the record. `managed:admin` would
also admit everyone who holds the admin role, and `role:reviewer` every holder
of the reviewer role, on every record. A break-glass card and a device on the
organisation's network name nobody, so they never pass `private` or
`managed`.

`internal/store/migrations/0003_drafts.sql`:

```sql
CREATE TABLE drafts (
    id          INTEGER PRIMARY KEY,
    owner_email TEXT NOT NULL, -- from ownership's Create grant, never from a form
    body        TEXT NOT NULL CHECK (length(body) BETWEEN 1 AND 2000),
    created_at  TEXT NOT NULL
);
CREATE INDEX drafts_owner ON drafts(owner_email);
```

`internal/store/drafts.go`. Every function that reads or changes a draft
takes an `ownership.Scope` or an `ownership.Grant`, which a handler gets only
by checking, so a handler that forgets to check does not compile:

```go
package store

import (
	"context"
	"strings"
	"unicode/utf8"

	"github.com/backbar-dev/circuit/ownership"
)

// Draft is one person's draft.
type Draft struct {
	ID   int64
	Body string
}

// ErrDraftEmpty is returned for an empty draft.
var ErrDraftEmpty error = Sentence("The draft is empty. Write something before saving it.")

// Drafts lists the drafts in the scope, newest first. The scope from
// ownership's Visible holds only the signed-in person's drafts.
func (s *Store) Drafts(ctx context.Context, scope ownership.Scope) ([]Draft, error) {
	cond, args, err := scope.Where("drafts")
	if err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT id, body FROM drafts WHERE `+cond+` ORDER BY id DESC`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Draft
	for rows.Next() {
		var d Draft
		if err := rows.Scan(&d.ID, &d.Body); err != nil {
			return nil, err
		}
		out = append(out, d)
	}
	return out, rows.Err()
}

// AddDraft saves a draft owned by the person the grant names.
func (s *Store) AddDraft(ctx context.Context, g ownership.Grant, body string) (int64, error) {
	owner, err := g.Owner("drafts")
	if err != nil {
		return 0, err
	}
	if body = strings.TrimSpace(body); body == "" {
		return 0, ErrDraftEmpty
	}
	if utf8.RuneCountInString(body) > 2000 {
		return 0, Sentence("The draft has not been saved. Shorten it to 2,000 characters or fewer.")
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO drafts(owner_email, body, created_at) VALUES (?, ?, ?)`, owner, body, s.now())
	if err != nil {
		return 0, err
	}
	return res.LastInsertId()
}

// DeleteDraft deletes the draft the grant names. g.Where repeats the
// check in the statement itself, so a draft that changed hands since the
// check is left alone, and ownership.Changed answers ErrNotFound.
func (s *Store) DeleteDraft(ctx context.Context, g ownership.Grant) error {
	cond, args, err := g.Where("drafts", ownership.Edit)
	if err != nil {
		return err
	}
	return ownership.Changed(s.db.ExecContext(ctx, `DELETE FROM drafts WHERE `+cond, args...))
}
```

The routes, in `Routes`:

```go
rt.HandleFunc("GET /drafts", access.Role("user"), s.drafts)
rt.HandleFunc("POST /drafts", access.Role("user"), s.addDraft)
rt.HandleFunc("POST /drafts/{id}/delete", access.Role("user"), s.deleteDraft)
```

```yaml
routes:
  - {path: /drafts, methods: [GET, POST], who: user}
  - {path: /drafts/**, methods: [POST], who: user}
```

The handlers ask `s.own` before each call. `s.refuse` answers a draft that
does not exist and one that belongs to someone else with the same 404 page:

```go
package web

import (
	"errors"
	"net/http"

	"github.com/backbar-dev/circuit/ownership"

	"github.com/backbar-dev/gas/internal/store"
)

type draftsView struct {
	Drafts []store.Draft
	Body   string
	Error  string
}

func (s *Server) drafts(w http.ResponseWriter, r *http.Request) {
	s.renderDrafts(w, r, http.StatusOK, draftsView{})
}

func (s *Server) renderDrafts(w http.ResponseWriter, r *http.Request, status int, v draftsView) {
	scope, err := s.own.Visible(r.Context(), "drafts")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	v.Drafts, err = s.store.Drafts(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	s.render(w, r, status, "drafts.html", "Your drafts", v)
}

func (s *Server) addDraft(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Create(r.Context(), "drafts")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	body := r.FormValue("body")
	if _, err := s.store.AddDraft(r.Context(), grant, body); err != nil {
		var problem store.Sentence
		if !errors.As(err, &problem) {
			s.fail(w, r, err)
			return
		}
		s.renderDrafts(w, r, http.StatusUnprocessableEntity, draftsView{
			Body: body, Error: problem.Error(),
		})
		return
	}
	http.Redirect(w, r, "/drafts", http.StatusSeeOther)
}

func (s *Server) deleteDraft(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Check(r.Context(), "drafts", r.PathValue("id"), ownership.Edit)
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	if err := s.store.DeleteDraft(r.Context(), grant); err != nil {
		s.fail(w, r, err)
		return
	}
	http.Redirect(w, r, "/drafts", http.StatusSeeOther)
}
```

`internal/web/templates/drafts.html`:

```html
{{/* internal/web/templates/drafts.html */}}
{{define "content"}}
<h1>Your drafts</h1>
<form class="panel" method="post" action="/drafts">
  <label class="panel-title" for="draft-body">New draft</label>
  {{with .Data.Error}}<p id="draft-body-error" class="field-error" role="alert">{{.}}</p>{{end}}
  <textarea id="draft-body" name="body" rows="3" required
      {{if .Data.Error}}aria-invalid="true" aria-describedby="draft-body-error"{{end}}>
{{.Data.Body}}</textarea>
  <div class="actions"><button type="submit" class="button button--primary">Save the draft</button></div>
</form>
<ol class="notes">
  {{range .Data.Drafts}}
  <li><div><p class="note-body">{{.Body}}</p>
    <form method="post" action="/drafts/{{.ID}}/delete"><button type="submit" class="button">Delete the draft</button></form></div></li>
  {{end}}
</ol>
{{end}}
```

Add a row to `design-docs/access-matrix.md` for each action, in the same
change, with the route the action uses, and propose the cells to the author
in plain words. "Own" means the
reader may act on their own draft, and the app answers as though anyone
else's did not exist:

```markdown
| See your own drafts `draft.list` | `GET /drafts` | own | own | own | no | no | no |
| Save a draft `draft.add` | `POST /drafts` | yes | yes | yes | no | no | no |
| Delete a draft `draft.delete` | `POST /drafts/{id}/delete` | own | own | own | no | no | no |
```

Then register each row's request, and how to add a draft for the tests, in
`internal/web/drafts_test.go`. `TestAccessMatrix` fails until every row has
a request and every request has a row. It then tries each action as each of
the six readers, on their own draft and on someone else's, with a draft that
does not exist, with form fields that name someone else as the owner, and as
an htmx request, and searches every answer for a draft its reader may not
see:

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["draft.list"] = testkit.List("drafts", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/drafts", nil)
	})
	matrixActions["draft.add"] = testkit.Create("drafts", func(marker string) *http.Request {
		r := httptest.NewRequest(http.MethodPost, "/drafts", strings.NewReader(url.Values{"body": {"Draft " + marker}}.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	matrixActions["draft.delete"] = testkit.OnRecord("drafts", func(key string) *http.Request {
		return httptest.NewRequest(http.MethodPost, "/drafts/"+key+"/delete", nil)
	})
	matrixSeeds["drafts"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "drafts")
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.AddDraft(ctx, g, "Draft "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

Run `make generate`, which adds the drafts to `design-docs/records.md`.
Storing who owns a record stores their email address, so set `data.class` to
`personal` and fill in the privacy pages.

Work that genuinely reads across everyone's records, such as a count on the
administration page, declares that once, as a package-level variable whose
reason the records page publishes:

```go
var everyonesDrafts = ownership.Unrestricted("drafts", "The administration page counts every draft, without names")
```

`everyonesDrafts.Scope()` then stands in for the scope from `Visible`. Never
use it to answer a request for one person's records.

## Records shared one at a time

Some records belong to one person until that person shares them, such as an
article its author has published. Declare the column that marks a shared
record as `read_flag`. A record whose column holds 1 may be read by everyone
who may open the page, and stays its author's to change:

```yaml
circuit:
  records:
    - table: articles
      label: Articles
      owner: author_email
      read: private
      change: private
      read_flag: published
      reason: An article its author has published is open to everyone who uses the app
```

`internal/store/migrations/0004_articles.sql`:

```sql
CREATE TABLE articles (
    id           INTEGER PRIMARY KEY,
    author_email TEXT    NOT NULL,
    body         TEXT    NOT NULL CHECK (length(body) BETWEEN 1 AND 2000),
    published    INTEGER NOT NULL DEFAULT 0,
    created_at   TEXT    NOT NULL
);
CREATE INDEX articles_author ON articles(author_email);
CREATE INDEX articles_published ON articles(published);
```

`internal/store/articles.go`. `Visible` gives a scope that holds the
person's own articles and every published one; a change still needs the
author's grant:

```go
package store

import (
	"context"
	"strings"

	"github.com/backbar-dev/circuit/ownership"
)

// Article is one article, with whether its author has published it.
type Article struct {
	ID        int64
	Body      string
	Published bool
}

// Articles lists the articles in the scope, newest first, in one query.
func (s *Store) Articles(ctx context.Context, scope ownership.Scope) ([]Article, error) {
	cond, args, err := scope.Where("articles")
	if err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT id, body, published FROM articles WHERE `+cond+` ORDER BY id DESC LIMIT 50`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Article
	for rows.Next() {
		var a Article
		if err := rows.Scan(&a.ID, &a.Body, &a.Published); err != nil {
			return nil, err
		}
		out = append(out, a)
	}
	return out, rows.Err()
}

// AddArticle saves an unpublished article by the person the grant names.
func (s *Store) AddArticle(ctx context.Context, g ownership.Grant, body string) (int64, error) {
	author, err := g.Owner("articles")
	if err != nil {
		return 0, err
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO articles(author_email, body, created_at) VALUES (?, ?, ?)`,
		author, strings.TrimSpace(body), s.now())
	if err != nil {
		return 0, err
	}
	return res.LastInsertId()
}

// PublishArticle publishes the article the grant names.
func (s *Store) PublishArticle(ctx context.Context, g ownership.Grant) error {
	cond, args, err := g.Where("articles", ownership.Edit)
	if err != nil {
		return err
	}
	return ownership.Changed(s.db.ExecContext(ctx, `UPDATE articles SET published = 1 WHERE `+cond, args...))
}
```

The routes and handlers:

```go
rt.HandleFunc("GET /articles", access.Role("user"), s.articles)
rt.HandleFunc("POST /articles", access.Role("user"), s.addArticle)
rt.HandleFunc("POST /articles/{id}/publish", access.Role("user"), s.publishArticle)
```

```yaml
routes:
  - {path: /articles, methods: [GET, POST], who: user}
  - {path: /articles/**, methods: [POST], who: user}
```

```go
package web

import (
	"net/http"

	"github.com/backbar-dev/circuit/ownership"
)

func (s *Server) articles(w http.ResponseWriter, r *http.Request) {
	scope, err := s.own.Visible(r.Context(), "articles")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	list, err := s.store.Articles(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	s.render(w, r, http.StatusOK, "articles.html", "Articles", list)
}

func (s *Server) addArticle(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Create(r.Context(), "articles")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	if _, err := s.store.AddArticle(r.Context(), grant, r.FormValue("body")); err != nil {
		s.fail(w, r, err)
		return
	}
	http.Redirect(w, r, "/articles", http.StatusSeeOther)
}

func (s *Server) publishArticle(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Check(r.Context(), "articles", r.PathValue("id"), ownership.Edit)
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	if err := s.store.PublishArticle(r.Context(), grant); err != nil {
		s.refuse(w, r, err)
		return
	}
	http.Redirect(w, r, "/articles", http.StatusSeeOther)
}
```

```html
{{/* internal/web/templates/articles.html */}}
{{define "content"}}
<h1>Articles</h1>
<form class="panel" method="post" action="/articles">
  <label class="panel-title" for="article-body">New article</label>
  <textarea id="article-body" name="body" rows="3" required></textarea>
  <div class="actions"><button type="submit" class="button button--primary">Save the article</button></div>
</form>
<ol class="notes">
  {{range .Data}}
  <li><div><p class="note-body">{{.Body}}</p>
    {{if not .Published}}<form method="post" action="/articles/{{.ID}}/publish"><button type="submit" class="button">Publish the article</button></form>{{end}}</div></li>
  {{end}}
</ol>
{{end}}
```

In the access matrix, `own or flagged` means the reader sees their own
articles and everyone's published ones. testkit tries every row on a
published and an unpublished article, so a flag that wrongly lets someone
change another person's article fails the test:

```markdown
| See the articles `article.list` | `GET /articles` | own or flagged | own or flagged | own or flagged | no | no | no |
| Save an article `article.add` | `POST /articles` | yes | yes | yes | no | no | no |
| Publish an article `article.publish` | `POST /articles/{id}/publish` | own | own | own | no | no | no |
```

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["article.list"] = testkit.List("articles", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/articles", nil)
	})
	matrixActions["article.add"] = testkit.Create("articles", func(marker string) *http.Request {
		r := httptest.NewRequest(http.MethodPost, "/articles", strings.NewReader(url.Values{"body": {"Article " + marker}}.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	matrixActions["article.publish"] = testkit.OnRecord("articles", func(key string) *http.Request {
		return httptest.NewRequest(http.MethodPost, "/articles/"+key+"/publish", nil)
	})
	matrixSeeds["articles"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "articles")
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.AddArticle(ctx, g, "Article "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

## Submissions from people who are not signed in

A suggestion box takes records from anyone who may open the page, while only
administrators read them. `create` says who may add a record when that
differs from `change`. The form's route is public, and the router removes
the identity from every public request, so a suggestion never records who
sent it and the table has no owner column:

```yaml
circuit:
  records:
    - table: suggestions
      label: Suggestions
      read: role:admin
      change: role:admin
      create: public
      reason: Anyone who opens the page may send a suggestion, signed in or not
```

`internal/store/migrations/0005_suggestions.sql`:

```sql
CREATE TABLE suggestions (
    id         INTEGER PRIMARY KEY,
    body       TEXT NOT NULL CHECK (length(body) BETWEEN 1 AND 2000),
    created_at TEXT NOT NULL
);
```

```go
package store

import (
	"context"
	"strings"

	"github.com/backbar-dev/circuit/ownership"
)

// Suggestion is one suggestion. Nobody's name or address is kept with it.
type Suggestion struct {
	ID   int64
	Body string
}

// AddSuggestion saves a suggestion. The grant from ownership's Create
// shows that the person may add one.
func (s *Store) AddSuggestion(ctx context.Context, g ownership.Grant, body string) (int64, error) {
	if _, err := g.Owner("suggestions"); err != nil {
		return 0, err
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO suggestions(body, created_at) VALUES (?, ?)`,
		strings.TrimSpace(body), s.now())
	if err != nil {
		return 0, err
	}
	return res.LastInsertId()
}

// Suggestions lists the suggestions in the scope, newest first.
func (s *Store) Suggestions(ctx context.Context, scope ownership.Scope) ([]Suggestion, error) {
	cond, args, err := scope.Where("suggestions")
	if err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT id, body FROM suggestions WHERE `+cond+` ORDER BY id DESC LIMIT 50`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Suggestion
	for rows.Next() {
		var x Suggestion
		if err := rows.Scan(&x.ID, &x.Body); err != nil {
			return nil, err
		}
		out = append(out, x)
	}
	return out, rows.Err()
}
```

The form must admit visitors, so its route is public with its reason. A
public form also needs a limit on how often it is sent. Everyone on an
organisation's network shares one address, so set the limit for the whole
site rather than for one person:

```go
rt.HandleFunc("POST /suggest", access.Public("anyone may send a suggestion"), s.suggest)
rt.HandleFunc("GET /admin/suggestions", access.Role(AdminRole), s.suggestions)
```

```yaml
routes:
  - {path: /suggest, methods: [POST], who: public}
  - {path: /admin/suggestions, methods: [GET], who: admin}
```

```go
package web

import (
	"net/http"
	"time"

	"github.com/backbar-dev/circuit/secure"
)

// suggestLimit allows 100 suggestions an hour from one address.
var suggestLimit = secure.NewLimiter(100, time.Hour)

func (s *Server) suggest(w http.ResponseWriter, r *http.Request) {
	if !suggestLimit.Allow(secure.AddrKey(secure.ClientAddr(r))) {
		v := deniedView{
			Heading: "Your suggestion has not been sent",
			Body:    "Many suggestions have been sent from your network in the last hour. You can try again later.",
		}
		s.render(w, r, http.StatusTooManyRequests, "error.html", v.Heading, v)
		return
	}
	grant, err := s.own.Create(r.Context(), "suggestions")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	if _, err := s.store.AddSuggestion(r.Context(), grant, r.FormValue("body")); err != nil {
		s.fail(w, r, err)
		return
	}
	http.Redirect(w, r, "/", http.StatusSeeOther)
}

func (s *Server) suggestions(w http.ResponseWriter, r *http.Request) {
	scope, err := s.own.Visible(r.Context(), "suggestions")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	list, err := s.store.Suggestions(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	s.render(w, r, http.StatusOK, "suggestions.html", "Suggestions", list)
}
```

```html
{{/* internal/web/templates/suggestions.html */}}
{{define "content"}}
<h1>Suggestions</h1>
<ol class="notes">
  {{range .Data}}<li><div><p class="note-body">{{.Body}}</p></div></li>{{end}}
</ol>
{{end}}
```

Every reader may send a suggestion, and only the administrator may see
them:

```markdown
| Send a suggestion `suggestion.add` | `POST /suggest` | yes | yes | yes | yes | yes | yes |
| See the suggestions `suggestion.list` | `GET /admin/suggestions` | no | no | yes | no | no | no |
```

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["suggestion.add"] = testkit.Create("suggestions", func(marker string) *http.Request {
		r := httptest.NewRequest(http.MethodPost, "/suggest", strings.NewReader(url.Values{"body": {"Suggestion " + marker}}.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	matrixActions["suggestion.list"] = testkit.List("suggestions", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/admin/suggestions", nil)
	})
	matrixSeeds["suggestions"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "suggestions")
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.AddSuggestion(ctx, g, "Suggestion "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

## Records that belong to another record

Comments on a request belong to the request, not to the person who wrote
them: whoever may read the request reads its comments, and whoever may change
the request adds them. Declare the comments as a child of the requests, with
`child_of` naming the parent's table and `parent` naming the column that holds
the parent's key. The child needs no rules of its own. Rules it does give
narrow the parent's and never widen them, so internal notes could add
`read: role:admin` and `change: role:admin`:

```yaml
circuit:
  records:
    - table: requests
      label: Requests
      owner: requester_email
      read: managed:admin
      change: managed:admin
    - table: comments
      label: Comments
      child_of: requests
      parent: request_id
```

The parent column must reference the parent's key, or the app refuses to
start. SQLite gives a deleted request's key to the next request, and without
the reference its comments would follow.

`internal/store/migrations/0006_requests.sql`:

```sql
CREATE TABLE requests (
    id              INTEGER PRIMARY KEY,
    requester_email TEXT NOT NULL, -- from ownership's Create grant, never from a form
    title           TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 200),
    created_at      TEXT NOT NULL
);
CREATE INDEX requests_requester ON requests(requester_email);
CREATE TABLE comments (
    id          INTEGER PRIMARY KEY,
    request_id  INTEGER NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
    author_name TEXT NOT NULL,
    body        TEXT NOT NULL CHECK (length(body) BETWEEN 1 AND 2000),
    created_at  TEXT NOT NULL
);
CREATE INDEX comments_request ON comments(request_id);
```

`internal/store/requests.go`. A request is added and read as the drafts
are. The comments' scope from `VisibleUnder`, given the request's grant from
`Check`, holds only the comments under that request, and the request's key is
part of the scope's own condition. `CreateUnder` gives a grant whose `Under`
checks the request again in the statement that adds the comment. Because the
key is in the scope, `kitmutate` reports a comments check that only the
request's check covers as guarded by parent rather than missed; a list built
from `Visible` with its own `AND request_id = ?` would be missed:

```go
package store

import (
	"context"
	"strings"

	"github.com/backbar-dev/circuit/ownership"
)

// Request is one request, with its comments.
type Request struct {
	ID       int64
	Title    string
	Comments []Comment
}

// Comment is one comment on a request.
type Comment struct {
	Author string
	Body   string
}

// ErrCommentEmpty is returned for an empty comment.
var ErrCommentEmpty error = Sentence("The comment is empty. Write something before adding it.")

// AddRequest saves a request owned by the person the grant names.
func (s *Store) AddRequest(ctx context.Context, g ownership.Grant, title string) (int64, error) {
	owner, err := g.Owner("requests")
	if err != nil {
		return 0, err
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO requests(requester_email, title, created_at) VALUES (?, ?, ?)`, owner, strings.TrimSpace(title), s.now())
	if err != nil {
		return 0, err
	}
	return res.LastInsertId()
}

// Request reads the request the grant names, with the comments in the
// scope, oldest first. The scope comes from VisibleUnder with the same
// grant, so it holds only this request's comments.
func (s *Store) Request(ctx context.Context, g ownership.Grant, comments ownership.Scope) (Request, error) {
	id, err := g.Record("requests", ownership.Read)
	if err != nil {
		return Request{}, err
	}
	req := Request{}
	if err := s.db.QueryRowContext(ctx, `SELECT id, title FROM requests WHERE id = ?`, id).Scan(&req.ID, &req.Title); err != nil {
		return Request{}, err
	}
	cond, args, err := comments.Where("comments")
	if err != nil {
		return Request{}, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT author_name, body FROM comments WHERE `+cond+` ORDER BY id`, args...)
	if err != nil {
		return Request{}, err
	}
	defer rows.Close()
	for rows.Next() {
		var c Comment
		if err := rows.Scan(&c.Author, &c.Body); err != nil {
			return Request{}, err
		}
		req.Comments = append(req.Comments, c)
	}
	return req, rows.Err()
}

// AddComment adds a comment under the request the grant names, written by
// author, and returns its key. The statement checks the request again, so a
// request that has changed hands since the check takes no comment, and
// ownership.Changed answers ErrNotFound.
func (s *Store) AddComment(ctx context.Context, g ownership.Grant, author, body string) (int64, error) {
	under, args, err := g.Under("comments")
	if err != nil {
		return 0, err
	}
	if body = strings.TrimSpace(body); body == "" {
		return 0, ErrCommentEmpty
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO comments(request_id, author_name, body, created_at)
		SELECT requests.id, ?, ?, ? FROM requests WHERE `+under, append([]any{author, body, s.now()}, args...)...)
	if err := ownership.Changed(res, err); err != nil {
		return 0, err
	}
	return res.LastInsertId()
}
```

The routes, in `Routes`:

```go
rt.HandleFunc("GET /requests/{id}", access.Role("user"), s.request)
rt.HandleFunc("POST /requests/{id}/comments", access.Role("user"), s.addComment)
```

```yaml
routes:
  - {path: /requests/**, methods: [GET, POST], who: user}
```

The handlers. The request's key comes from the path, never from the form,
and the comment's author is the name the gateway gives:

```go
package web

import (
	"net/http"

	"github.com/backbar-dev/circuit/gateway"
	"github.com/backbar-dev/circuit/ownership"
)

func (s *Server) request(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Check(r.Context(), "requests", r.PathValue("id"), ownership.Read)
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	comments, err := s.own.VisibleUnder(r.Context(), "comments", grant)
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	req, err := s.store.Request(r.Context(), grant, comments)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	s.render(w, r, http.StatusOK, "request.html", req.Title, req)
}

func (s *Server) addComment(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.CreateUnder(r.Context(), "comments", r.PathValue("id"))
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	who, _ := gateway.From(r.Context())
	if _, err := s.store.AddComment(r.Context(), grant, who.Display(), r.FormValue("body")); err != nil {
		s.refuse(w, r, err)
		return
	}
	http.Redirect(w, r, "/requests/"+r.PathValue("id"), http.StatusSeeOther)
}
```

`internal/web/templates/request.html`:

```html
{{/* internal/web/templates/request.html */}}
{{define "content"}}
<h1>{{.Data.Title}}</h1>
<ol class="notes">
  {{range .Data.Comments}}
  <li><div><p class="note-body">{{.Body}}</p><p>{{.Author}}</p></div></li>
  {{end}}
</ol>
<form class="panel" method="post" action="/requests/{{.Data.ID}}/comments">
  <label class="panel-title" for="comment-body">Your comment</label>
  <textarea id="comment-body" name="body" rows="3" required></textarea>
  <div class="actions"><button type="submit" class="button button--primary">Add the comment</button></div>
</form>
{{end}}
```

The page that shows a request with its comments is a row on the requests.
Adding a comment is a row on the comments, whose cells speak of the request:
"own" means the reader may comment on their own request, and the app answers
as though anyone else's did not exist:

```markdown
| Open a request, with its comments `request.read` | `GET /requests/{id}` | own | own | yes | no | no | no |
| Comment on a request `comment.add` | `POST /requests/{id}/comments` | own | own | yes | no | no | no |
```

Then register each row in `internal/web/requests_test.go`. A comment is added
with `testkit.CreateUnder`, and `matrixChildSeeds` adds one comment under a
given request. testkit adds a comment under every request it seeds, other
people's included, and searches every page for comments its reader may not
see. It also puts another person's request in a forged `request_id` field on
every comment, and fails a comment saved under any request but the one in
the path:

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["request.read"] = testkit.OnRecord("requests", func(key string) *http.Request {
		return httptest.NewRequest(http.MethodGet, "/requests/"+key, nil)
	})
	matrixActions["comment.add"] = testkit.CreateUnder("comments", func(parentKey, marker string) *http.Request {
		r := httptest.NewRequest(http.MethodPost, "/requests/"+parentKey+"/comments", strings.NewReader(url.Values{"body": {"Comment " + marker}}.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	matrixSeeds["requests"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "requests")
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.AddRequest(ctx, g, "Request "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
	matrixChildSeeds["comments"] = func(t *testing.T, st *store.Store, parentKey string, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().CreateUnder(ctx, "comments", parentKey)
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.AddComment(ctx, g, owner.Email, "Comment "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

Some actions apply only to a record in one state, such as confirming that a
resolved request has been resolved. Give the row `.In("resolved")`, and
register in `matrixStates["requests"]` how a seeded request is put into that
state through the store. The row's cells then say who may act on a resolved
request, and the app's own tests check that an open request cannot be
confirmed.

Run `make generate`, which adds the requests and comments to
`design-docs/records.md`.

## A list that everyone reads and administrators keep

Some tables are a list the rest of the app refers to, such as the categories
of equipment or the rooms a booking can name. Everyone who opens the app
reads the whole list, and only administrators add to it or change it:

```yaml
circuit:
  records:
    - table: categories
      label: Categories
      read: public
      change: role:admin
      reason: Everyone sees the categories, and only administrators add or rename them
```

The table has no owner column, because a category belongs to nobody.

`internal/store/migrations/0007_categories.sql`:

```sql
CREATE TABLE categories (
    id   INTEGER PRIMARY KEY,
    name TEXT NOT NULL UNIQUE CHECK (length(name) BETWEEN 1 AND 80)
);
```

`internal/store/categories.go`. Adding a category takes the grant from
`Create`, which only an administrator receives. The list takes a scope, as
every list does. A small helper that only reads the table, such as one that
gives a category's name for a page about something else, needs no scope:
every record in the table is open to everyone who may open the page, so
kitlint leaves a statement that only reads it alone. A statement that adds,
changes or deletes a category still takes its grant:

```go
package store

import (
	"context"
	"strings"

	"github.com/backbar-dev/circuit/ownership"
)

// Category is one entry in the list of categories.
type Category struct {
	ID   int64
	Name string
}

// AddCategory adds a category. The grant from ownership's Create shows
// that the person is an administrator.
func (s *Store) AddCategory(ctx context.Context, g ownership.Grant, name string) (int64, error) {
	if _, err := g.Owner("categories"); err != nil {
		return 0, err
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO categories(name) VALUES (?)`, strings.TrimSpace(name))
	if err != nil {
		return 0, err
	}
	return res.LastInsertId()
}

// Categories lists the categories in the scope, by name.
func (s *Store) Categories(ctx context.Context, scope ownership.Scope) ([]Category, error) {
	cond, args, err := scope.Where("categories")
	if err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT id, name FROM categories WHERE `+cond+` ORDER BY name LIMIT 500`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Category
	for rows.Next() {
		var c Category
		if err := rows.Scan(&c.ID, &c.Name); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

// CategoryName gives the name of one category, for a page that shows it
// beside something else.
func (s *Store) CategoryName(ctx context.Context, id int64) (string, error) {
	var name string
	err := s.db.QueryRowContext(ctx, `SELECT name FROM categories WHERE id = ?`, id).Scan(&name)
	return name, err
}
```

The list is for everyone who signs in, and adding to it is under `/admin/`:

```go
rt.HandleFunc("GET /categories", access.Role("user"), s.categories)
rt.HandleFunc("POST /admin/categories", access.Role(AdminRole), s.addCategory)
```

```yaml
routes:
  - {path: /categories, methods: [GET], who: user}
  - {path: /admin/categories, methods: [POST], who: admin}
```

```go
package web

import "net/http"

func (s *Server) categories(w http.ResponseWriter, r *http.Request) {
	scope, err := s.own.Visible(r.Context(), "categories")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	list, err := s.store.Categories(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	s.render(w, r, http.StatusOK, "categories.html", "Categories", list)
}

func (s *Server) addCategory(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Create(r.Context(), "categories")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	if _, err := s.store.AddCategory(r.Context(), grant, r.FormValue("name")); err != nil {
		s.fail(w, r, err)
		return
	}
	http.Redirect(w, r, "/categories", http.StatusSeeOther)
}
```

The form is shown only to administrators:

```html
{{/* internal/web/templates/categories.html */}}
{{define "content"}}
<h1>Categories</h1>
<ul class="notes">
  {{range .Data}}<li><div><p class="note-body">{{.Name}}</p></div></li>{{end}}
</ul>
{{if .Identity.HasRole .Site.AdminRole}}
<form class="panel" method="post" action="/admin/categories">
  <label class="panel-title" for="category-name">New category</label>
  <input id="category-name" name="name" maxlength="80" required>
  <div class="actions"><button type="submit" class="button button--primary">Add the category</button></div>
</form>
{{end}}
{{end}}
```

Everyone who signs in may see the categories, and only the administrator
may add one:

```markdown
| See the categories `category.list` | `GET /categories` | yes | yes | yes | no | no | no |
| Add a category `category.add` | `POST /admin/categories` | no | no | yes | no | no | no |
```

The seed adds a category through the app's own store, with
`owner.Context`. testkit gives the seeding person every role that the
table's rules name, here the Administrator role, so the seed passes the
same check as the page and needs no administrator of its own:

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["category.list"] = testkit.List("categories", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/categories", nil)
	})
	matrixActions["category.add"] = testkit.Create("categories", func(marker string) *http.Request {
		r := httptest.NewRequest(http.MethodPost, "/admin/categories", strings.NewReader(url.Values{"name": {"Category " + marker}}.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	matrixSeeds["categories"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "categories")
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.AddCategory(ctx, g, "Category "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

## Records added for someone else

Some records are added by one person and belong to another, such as a loan
that an administrator records for the member who borrows the item. The
member must see the loan when they sign in, so the loan belongs to the
member's address, which the administrator types into the form. This is the
one place an owner may come from a form, so the table says so:
`create: on_behalf:admin` lets every administrator add a loan for any person
they name, and `recorded_by` names the column that keeps who added it:

```yaml
circuit:
  records:
    - table: loans
      label: Loans
      owner: borrower_email
      read: managed:admin
      change: role:admin
      create: on_behalf:admin
      recorded_by: lent_by
```

Never use `Unrestricted`'s `CreateFor` with an address from a form instead.
It lets anyone who can send the form add records in other people's names,
records nobody as having done it, and kitlint warns about it.

`internal/store/migrations/0008_loans.sql`:

```sql
CREATE TABLE loans (
    id             INTEGER PRIMARY KEY,
    borrower_email TEXT NOT NULL, -- from the grant's Owner, the person named
    lent_by        TEXT NOT NULL, -- from the grant's RecordedBy, never from a form
    item           TEXT NOT NULL CHECK (length(item) BETWEEN 1 AND 120),
    lent_at        TEXT NOT NULL
);
CREATE INDEX loans_borrower ON loans(borrower_email);
```

`internal/store/loans.go`. The store takes both addresses from the grant:

```go
package store

import (
	"context"
	"strings"

	"github.com/backbar-dev/circuit/ownership"
)

// Loan is one item lent to one member.
type Loan struct {
	ID       int64
	Item     string
	Borrower string
	LentBy   string
}

// Lend records a loan to the person the grant names, by the person the
// grant says added it.
func (s *Store) Lend(ctx context.Context, g ownership.Grant, item string) (int64, error) {
	borrower, err := g.Owner("loans")
	if err != nil {
		return 0, err
	}
	lentBy, err := g.RecordedBy("loans")
	if err != nil {
		return 0, err
	}
	res, err := s.db.ExecContext(ctx, `INSERT INTO loans(borrower_email, lent_by, item, lent_at) VALUES (?, ?, ?, ?)`,
		borrower, lentBy, strings.TrimSpace(item), s.now())
	if err != nil {
		return 0, err
	}
	return res.LastInsertId()
}

// Loans lists the loans in the scope, newest first. A member's scope holds
// their own loans, and an administrator's every loan.
func (s *Store) Loans(ctx context.Context, scope ownership.Scope) ([]Loan, error) {
	cond, args, err := scope.Where("loans")
	if err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT id, item, borrower_email, lent_by FROM loans WHERE `+cond+` ORDER BY id DESC LIMIT 200`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Loan
	for rows.Next() {
		var l Loan
		if err := rows.Scan(&l.ID, &l.Item, &l.Borrower, &l.LentBy); err != nil {
			return nil, err
		}
		out = append(out, l)
	}
	return out, rows.Err()
}
```

```go
rt.HandleFunc("GET /loans", access.Role("user"), s.loans)
rt.HandleFunc("POST /admin/loans", access.Role(AdminRole), s.lend)
```

```yaml
routes:
  - {path: /loans, methods: [GET], who: user}
  - {path: /admin/loans, methods: [POST], who: admin}
```

The handler takes the grant from `CreateOnBehalf`, with the address from
the form. Everyone without the role is refused before the address is read.
An administrator who types something other than a bare address, such as a
name, receives `ownership.ErrNotAnAddress`, and the page says what to type:

```go
package web

import (
	"errors"
	"net/http"

	"github.com/backbar-dev/circuit/ownership"
)

func (s *Server) loans(w http.ResponseWriter, r *http.Request) {
	scope, err := s.own.Visible(r.Context(), "loans")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	list, err := s.store.Loans(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	s.render(w, r, http.StatusOK, "loans.html", "Loans", list)
}

func (s *Server) lend(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.CreateOnBehalf(r.Context(), "loans", r.FormValue("borrower_email"))
	if errors.Is(err, ownership.ErrNotAnAddress) {
		v := deniedView{
			Heading: "The loan has not been recorded",
			Body:    "Enter the borrower's email address on its own, such as name@example.org.",
		}
		s.render(w, r, http.StatusUnprocessableEntity, "error.html", v.Heading, v)
		return
	}
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	if _, err := s.store.Lend(r.Context(), grant, r.FormValue("item")); err != nil {
		s.fail(w, r, err)
		return
	}
	http.Redirect(w, r, "/loans", http.StatusSeeOther)
}
```

```html
{{/* internal/web/templates/loans.html */}}
{{define "content"}}
<h1>Loans</h1>
<ol class="notes">
  {{range .Data}}<li><div><p class="note-body">{{.Item}}</p><p class="hint">Lent to {{.Borrower}} by {{.LentBy}}</p></div></li>{{end}}
</ol>
{{if .Identity.HasRole .Site.AdminRole}}
<form class="panel" method="post" action="/admin/loans">
  <label for="loan-borrower">The borrower's email address</label>
  <input id="loan-borrower" name="borrower_email" type="email" required>
  <label for="loan-item">The item</label>
  <input id="loan-item" name="item" maxlength="120" required>
  <div class="actions"><button type="submit" class="button button--primary">Record the loan</button></div>
</form>
{{end}}
{{end}}
```

A member sees their own loans, and only the administrator records one:

```markdown
| See the loans `loan.list` | `GET /loans` | own | own | yes | no | no | no |
| Record a loan for a member `loan.create` | `POST /admin/loans` | no | no | yes | no | no | no |
```

The row that records a loan is a `testkit.CreateOnBehalf` action, whose
request names the address it is given. testkit has each reader name someone
else, and checks that the loan belongs to the person named and that
`lent_by` holds the reader's address, even when the form also carries a
`lent_by` field naming someone else. It then names something that is not a
plain address, and checks that the app refuses it and saves nothing:

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["loan.list"] = testkit.List("loans", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/loans", nil)
	})
	matrixActions["loan.create"] = testkit.CreateOnBehalf("loans", func(address, marker string) *http.Request {
		v := url.Values{"borrower_email": {address}, "item": {"Loan " + marker}}
		r := httptest.NewRequest(http.MethodPost, "/admin/loans", strings.NewReader(v.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	// A loan owned by owner. testkit gives the seeding person the
	// Administrator role that adding a loan needs, so Create records the
	// loan as theirs.
	matrixSeeds["loans"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "loans")
		if err != nil {
			t.Fatal(err)
		}
		id, err := st.Lend(ctx, g, "Loan "+marker)
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

Run `make generate`, which adds the loans to `design-docs/records.md` and
says there who may add them and which column records who did.

## Dates, times and time zones

The app has one time zone, `TIME_ZONE`, such as `Australia/Melbourne`.
`scripts/init.sh` records the chosen zone as the default in `backbar.yaml`.
The platform owner can override it for a copy. `make run` and the standalone
example start with the same zone. Without `TIME_ZONE` the app uses UTC and
logs a warning at start-up. `s.zone` holds the zone. The kit's `wallclock`
package embeds the time-zone database, so the image needs none of its own.
Five rules apply throughout.

- Store every instant in UTC with `wallclock.Stamp`. Every stamp has the
  same width, so SQL that compares two stamps compares the instants.
- Read a date and time that a person typed with `wallclock.Parse`, in
  `s.zone`. When the clocks go forward, some times do not exist that night,
  and when they go back, some times happen twice. `wallclock.Refuse` turns
  both away, so that the person chooses another time. Use
  `wallclock.Earlier` or `wallclock.Later` only when the author has decided
  which instant the app means.
- Show an instant with `t.In(s.zone)`. The templates' `date` function
  already does.
- Count a duration as `end.Sub(start)`, which is in real hours. A shift
  from 22:00 to 08:00 is nine hours on the night the clocks go forward and
  eleven on the night they go back. `wallclock.Day` gives the first and
  last instants of a date, 23 or 25 hours apart when the clocks change.
- Write the times in a calendar file (`.ics`) in UTC with `wallclock.ICS`.
  The person's calendar shows them in the person's own zone.

`internal/web/when.go` reads a form's date and time fields, as
`<input type="date">` and `<input type="time">` send them, and gives the
person a sentence when the time cannot be used:

```go
package web

import (
	"errors"
	"time"

	"github.com/backbar-dev/circuit/wallclock"
)

// localTime reads a date (YYYY-MM-DD) and a time (HH:MM) in the app's time
// zone. The second result is a sentence for the person when the time
// cannot be used, and empty otherwise.
func (s *Server) localTime(date, clock string) (time.Time, string) {
	t, err := wallclock.Parse(s.zone, date, clock, wallclock.Refuse)
	switch {
	case errors.Is(err, wallclock.ErrSkipped):
		return t, "That time does not exist on that day, because the clocks go forward. Please choose another time."
	case errors.Is(err, wallclock.ErrRepeated):
		return t, "That time happens twice on that day, because the clocks go back. Please choose another time."
	case err != nil:
		return t, "Please give the date and the time in full."
	}
	return t, ""
}
```

Test every place the app reads or shows a time on the days the clocks
change, in a zone that changes them. In Melbourne in 2030 the clocks go back
from 03:00 to 02:00 on 7 April and forward from 02:00 to 03:00 on
6 October. `internal/web/when_test.go`:

```go
package web

import (
	"strings"
	"testing"
	"time"

	"github.com/backbar-dev/circuit/wallclock"
)

func TestTimesAcrossTheChanges(t *testing.T) {
	mel, err := wallclock.Zone("Australia/Melbourne")
	if err != nil {
		t.Fatal(err)
	}
	s := &Server{zone: mel}
	for _, c := range []struct{ date, clock, utc, refused string }{
		{"2030-10-06", "01:30", "2030-10-05T15:30:00Z", ""},
		{"2030-10-06", "02:30", "", "does not exist"},
		{"2030-10-06", "03:30", "2030-10-05T16:30:00Z", ""},
		{"2030-04-07", "02:30", "", "happens twice"},
		{"2030-04-07", "03:30", "2030-04-06T17:30:00Z", ""},
		{"2030-04-07", "", "", "in full"},
	} {
		at, refused := s.localTime(c.date, c.clock)
		switch {
		case c.refused != "" && !strings.Contains(refused, c.refused):
			t.Errorf("%s %s: %q, want a refusal that says %q", c.date, c.clock, refused, c.refused)
		case c.refused == "" && (refused != "" || wallclock.Stamp(at) != c.utc):
			t.Errorf("%s %s: %s %q, want %s", c.date, c.clock, wallclock.Stamp(at), refused, c.utc)
		}
	}
	// From 22:00 to 08:00 is nine real hours on the night the clocks go
	// forward, and the calendar file holds the instants in UTC.
	from, _ := s.localTime("2030-10-05", "22:00")
	to, _ := s.localTime("2030-10-06", "08:00")
	if to.Sub(from) != 9*time.Hour || wallclock.ICS(from) != "20301005T120000Z" {
		t.Errorf("%v from %s", to.Sub(from), wallclock.ICS(from))
	}
}
```

## Bookings that must not overlap

Some records must never clash, such as two bookings of one room at the same
time. Two people may ask for the same room at the same moment, and during a
deploy two copies of the app, the old and the new, write to the one database
file. Three things together keep the bookings apart:

- The check that nothing overlaps runs inside the transaction that saves
  the booking. Every transaction the kit's `sqlitex` opens begins
  `IMMEDIATE`, taking the database's write lock before its first
  statement. Within one copy of the app, transactions then run one at a
  time. A second copy's transaction waits up to five seconds for the lock,
  and then reads every booking saved before it, so its check is still
  exact. Nothing needs to take the lock by hand.
- A trigger in the database refuses an overlapping booking, whichever code
  writes it. The check gives the person a plain answer, and the trigger is
  the guarantee.
- When the other copy held the lock for longer than five seconds, the
  transaction fails with `SQLITE_BUSY` before it has written anything.
  `sqlitex.RetryBusy` runs the whole transaction again, up to four times.

A check made in one statement and a write made in another, outside a
transaction, are not protected: keep both inside the one function that
`RetryBusy` runs.

The reservations belong to the person who made them, and administrators
read them all:

```yaml
circuit:
  records:
    - table: reservations
      label: Reservations
      owner: owner_email
      read: managed:admin
      change: managed:admin
```

`internal/store/migrations/0009_reservations.sql`. The room is a name here
to keep the example short; a real app refers to a list that administrators
keep, as in "A list that everyone reads and administrators keep":

```sql
CREATE TABLE reservations (
    id          INTEGER PRIMARY KEY,
    owner_email TEXT NOT NULL, -- from ownership's Create grant, never from a form
    room        TEXT NOT NULL CHECK (length(room) BETWEEN 1 AND 80),
    purpose     TEXT NOT NULL CHECK (length(purpose) BETWEEN 1 AND 200),
    starts_at   TEXT NOT NULL, -- wallclock.Stamp: UTC, one width
    ends_at     TEXT NOT NULL,
    CHECK (ends_at > starts_at)
);
CREATE INDEX reservations_room_time ON reservations(room, starts_at);
CREATE INDEX reservations_owner ON reservations(owner_email, starts_at);

-- Two reservations of one room may touch but never overlap, whichever
-- process writes them.
CREATE TRIGGER reservations_no_overlap
BEFORE INSERT ON reservations
BEGIN
    SELECT RAISE(ABORT, 'reservation overlaps another')
    WHERE EXISTS (SELECT 1 FROM reservations
        WHERE room = NEW.room AND starts_at < NEW.ends_at AND ends_at > NEW.starts_at);
END;
CREATE TRIGGER reservations_no_overlap_on_change
BEFORE UPDATE OF room, starts_at, ends_at ON reservations
BEGIN
    SELECT RAISE(ABORT, 'reservation overlaps another')
    WHERE EXISTS (SELECT 1 FROM reservations
        WHERE id <> NEW.id AND room = NEW.room AND starts_at < NEW.ends_at AND ends_at > NEW.starts_at);
END;
```

`internal/store/reservations.go`. The check reads every person's
reservations of the room, times only, so it declares that with
`Unrestricted`, whose reason the records page publishes:

```go
package store

import (
	"context"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/backbar-dev/circuit/ownership"
	"github.com/backbar-dev/circuit/sqlitex"
	"github.com/backbar-dev/circuit/wallclock"
)

// Reservation is one booking of a room.
type Reservation struct {
	ID         int64
	Room       string
	Purpose    string
	Start, End time.Time
}

// ErrOverlap is returned when another reservation of the room overlaps
// the time asked for.
var ErrOverlap error = Sentence("Someone has already booked that room for part of that time. Please choose another time.")

// ErrReservation is returned for a reservation without a room or a
// purpose, or one that ends before it starts.
var ErrReservation error = Sentence("Please give the room, what the booking is for, and a finishing time after the starting time.")

// overlapText is the trigger's message in the migration.
const overlapText = "reservation overlaps another"

// overlapCheck lets the booking check read every reservation of the room.
var overlapCheck = ownership.Unrestricted("reservations", "The booking check reads the times of every reservation of the room, inside the transaction that saves a reservation, so that two never overlap")

// Reserve books the room for the person the grant names. The check that no
// other reservation overlaps runs inside the transaction that saves this
// one, and the database's trigger refuses an overlap that gets past it.
func (s *Store) Reserve(ctx context.Context, g ownership.Grant, room, purpose string, start, end time.Time) (int64, error) {
	owner, err := g.Owner("reservations")
	if err != nil {
		return 0, err
	}
	room, purpose = strings.TrimSpace(room), strings.TrimSpace(purpose)
	if room == "" || purpose == "" || utf8.RuneCountInString(room) > 80 || utf8.RuneCountInString(purpose) > 200 || !end.After(start) {
		return 0, ErrReservation
	}
	var id int64
	err = sqlitex.RetryBusy(ctx, func() error {
		tx, err := s.db.BeginTx(ctx, nil) // takes the write lock now
		if err != nil {
			return err
		}
		defer tx.Rollback()
		cond, args, err := overlapCheck.Scope().Where("reservations")
		if err != nil {
			return err
		}
		var clash bool
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM reservations WHERE `+cond+`
			AND room = ? AND starts_at < ? AND ends_at > ?)`,
			append(args, room, wallclock.Stamp(end), wallclock.Stamp(start))...).Scan(&clash); err != nil {
			return err
		}
		if clash {
			return ErrOverlap
		}
		res, err := tx.ExecContext(ctx, `INSERT INTO reservations(owner_email, room, purpose, starts_at, ends_at) VALUES (?, ?, ?, ?, ?)`,
			owner, room, purpose, wallclock.Stamp(start), wallclock.Stamp(end))
		if err != nil && strings.Contains(err.Error(), overlapText) {
			return ErrOverlap
		}
		if err != nil {
			return err
		}
		if id, err = res.LastInsertId(); err != nil {
			return err
		}
		return tx.Commit()
	})
	return id, err
}

// Reservations lists the reservations in the scope, earliest first.
func (s *Store) Reservations(ctx context.Context, scope ownership.Scope) ([]Reservation, error) {
	cond, args, err := scope.Where("reservations")
	if err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `SELECT id, room, purpose, starts_at, ends_at FROM reservations WHERE `+cond+`
		ORDER BY starts_at LIMIT 500`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Reservation
	for rows.Next() {
		var v Reservation
		var a, b string
		if err := rows.Scan(&v.ID, &v.Room, &v.Purpose, &a, &b); err != nil {
			return nil, err
		}
		v.Start, _ = wallclock.ParseStamp(a)
		v.End, _ = wallclock.ParseStamp(b)
		out = append(out, v)
	}
	return out, rows.Err()
}
```

The routes, in `Routes`. The calendar file sits under the same path, so it
has the same access level:

```go
rt.HandleFunc("GET /reservations", access.Role("user"), s.reservations)
rt.HandleFunc("POST /reservations", access.Role("user"), s.reserve)
rt.HandleFunc("GET /reservations/calendar.ics", access.Role("user"), s.reservationsCalendar)
```

```yaml
routes:
  - {path: /reservations, methods: [GET, POST], who: user}
  - {path: /reservations/calendar.ics, methods: [GET], who: user}
```

`internal/web/reservations.go`. A refused booking shows the form again with
the sentence and what the person typed, answering 409 for an overlap and
422 for anything else. The page places the person's reservations in this
week on the week grid (`docs/DESIGN.md`), by their times on the wall clock:

```go
package web

import (
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/backbar-dev/circuit/wallclock"

	"github.com/backbar-dev/gas/internal/store"
)

type reservationsView struct {
	Reservations []store.Reservation
	Week         []weekDay
	Times        []weekTime
	Items        []weekItem
	Error        string
	Form         url.Values
	Zone         string
}

// The week grid runs from 07:00 to 22:00 in half-hour rows.
const (
	gridFirstHour = 7
	gridLastHour  = 22
	gridSlot      = 30 // minutes
)

type weekDay struct {
	Label, Long string
	Col         int
}

type weekTime struct {
	Label string
	Row   int
}

type weekItem struct {
	Text, Day      string
	Col, Row, Span int
}

func (s *Server) reservations(w http.ResponseWriter, r *http.Request) {
	s.showReservations(w, r, http.StatusOK, "", nil)
}

func (s *Server) showReservations(w http.ResponseWriter, r *http.Request, status int, refused string, form url.Values) {
	scope, err := s.own.Visible(r.Context(), "reservations")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	list, err := s.store.Reservations(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	v := reservationsView{Reservations: list, Error: refused, Form: form, Zone: s.zone.String()}
	s.placeWeek(&v, time.Now())
	s.render(w, r, status, "reservations.html", "Reservations", v)
}

// placeWeek fills the week grid for the week, Monday first, that holds now.
func (s *Server) placeWeek(v *reservationsView, now time.Time) {
	today := now.In(s.zone)
	monday := today.AddDate(0, 0, -((int(today.Weekday()) + 6) % 7))
	for i := range 7 {
		d := monday.AddDate(0, 0, i)
		v.Week = append(v.Week, weekDay{Label: d.Format("Mon 2"), Long: d.Format("Monday 2 January"), Col: i + 2})
	}
	for h := gridFirstHour; h < gridLastHour; h++ {
		v.Times = append(v.Times, weekTime{Label: fmt.Sprintf("%02d:00", h), Row: 2 + (h-gridFirstHour)*60/gridSlot})
	}
	first := wallclock.Date(s.zone, monday)
	for _, res := range v.Reservations {
		start, end := res.Start.In(s.zone), res.End.In(s.zone)
		day := wallclock.Date(s.zone, start)
		col := -1
		for i, d := range v.Week {
			if wallclock.Date(s.zone, monday.AddDate(0, 0, i)) == day {
				col = d.Col
			}
		}
		if col < 0 || day < first {
			continue
		}
		from := clamp(start.Hour()*60 + start.Minute() - gridFirstHour*60)
		to := clamp(end.Hour()*60 + end.Minute() - gridFirstHour*60)
		if wallclock.Date(s.zone, end) != day {
			to = clamp((gridLastHour - gridFirstHour) * 60)
		}
		if to <= from {
			continue // outside the hours the grid shows
		}
		v.Items = append(v.Items, weekItem{
			Text: start.Format("15:04") + " to " + end.Format("15:04") + ", " + res.Room,
			Day:  start.Format("Monday 2 January") + ", ",
			Col:  col, Row: 2 + from/gridSlot, Span: (to - from + gridSlot - 1) / gridSlot,
		})
	}
}

func clamp(m int) int { return max(0, min(m, (gridLastHour-gridFirstHour)*60)) }

func (s *Server) reserve(w http.ResponseWriter, r *http.Request) {
	grant, err := s.own.Create(r.Context(), "reservations")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	start, refused := s.localTime(r.FormValue("date"), r.FormValue("from"))
	end, refusedEnd := s.localTime(r.FormValue("date"), r.FormValue("to"))
	if refused == "" {
		refused = refusedEnd
	}
	if refused != "" {
		s.showReservations(w, r, http.StatusUnprocessableEntity, refused, r.PostForm)
		return
	}
	_, err = s.store.Reserve(r.Context(), grant, r.FormValue("room"), r.FormValue("purpose"), start, end)
	var sentence store.Sentence
	switch {
	case errors.Is(err, store.ErrOverlap):
		s.showReservations(w, r, http.StatusConflict, err.Error(), r.PostForm)
		return
	case errors.As(err, &sentence):
		s.showReservations(w, r, http.StatusUnprocessableEntity, err.Error(), r.PostForm)
		return
	case err != nil:
		s.fail(w, r, err)
		return
	}
	http.Redirect(w, r, "/reservations", http.StatusSeeOther)
}

// reservationsCalendar sends the person's reservations as a calendar file,
// with every time in UTC.
func (s *Server) reservationsCalendar(w http.ResponseWriter, r *http.Request) {
	scope, err := s.own.Visible(r.Context(), "reservations")
	if err != nil {
		s.refuse(w, r, err)
		return
	}
	list, err := s.store.Reservations(r.Context(), scope)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	host := s.cfg.PublicURL
	if u, err := url.Parse(host); err == nil {
		host = u.Hostname()
	}
	var b strings.Builder
	b.WriteString("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//" + s.site.Name + "//reservations//EN\r\n")
	stamp := wallclock.ICS(time.Now())
	for _, v := range list {
		b.WriteString("BEGIN:VEVENT\r\n")
		icsLine(&b, "UID", fmt.Sprintf("reservation-%d@%s", v.ID, host))
		icsLine(&b, "DTSTAMP", stamp)
		icsLine(&b, "DTSTART", wallclock.ICS(v.Start))
		icsLine(&b, "DTEND", wallclock.ICS(v.End))
		icsLine(&b, "SUMMARY", icsText(v.Room+": "+v.Purpose))
		b.WriteString("END:VEVENT\r\n")
	}
	b.WriteString("END:VCALENDAR\r\n")
	w.Header().Set("Content-Type", "text/calendar; charset=utf-8")
	w.Header().Set("Content-Disposition", `attachment; filename="reservations.ics"`)
	_, _ = w.Write([]byte(b.String()))
}

// icsText escapes text for a calendar file (RFC 5545).
func icsText(s string) string {
	return strings.NewReplacer(`\`, `\\`, ";", `\;`, ",", `\,`, "\r\n", `\n`, "\n", `\n`, "\r", `\n`).Replace(s)
}

// icsLine writes one line, folded at 75 bytes without splitting a
// character.
func icsLine(b *strings.Builder, name, value string) {
	line := name + ":" + value
	for len(line) > 75 {
		cut := 75
		for cut > 0 && !utf8.RuneStart(line[cut]) {
			cut--
		}
		b.WriteString(line[:cut] + "\r\n ")
		line = line[cut:]
	}
	b.WriteString(line + "\r\n")
}
```

`internal/web/templates/reservations.html`:

```html
{{/* internal/web/templates/reservations.html */}}
{{define "content"}}
<h1>Your <span class="hl">reservations</span></h1>
<div class="stack">
<form class="panel" method="post" action="/reservations">
  <p class="panel-title">Book a room</p>
  {{with .Data.Error}}<div class="message message--danger" role="alert">{{template "icon-alert"}}<p>{{.}}</p></div>{{end}}
  <div class="field"><label for="res-room">Room</label><input id="res-room" name="room" type="text" maxlength="80" required value="{{.Data.Form.Get "room"}}"></div>
  <div class="field"><label for="res-purpose">What the booking is for</label><input id="res-purpose" name="purpose" type="text" maxlength="200" required value="{{.Data.Form.Get "purpose"}}"></div>
  <div class="field"><label for="res-date">Date</label><input id="res-date" name="date" type="date" required value="{{.Data.Form.Get "date"}}"></div>
  <div class="field"><label for="res-from">From</label><input id="res-from" name="from" type="time" step="1800" required value="{{.Data.Form.Get "from"}}"></div>
  <div class="field"><label for="res-to">To</label><input id="res-to" name="to" type="time" step="1800" required value="{{.Data.Form.Get "to"}}"></div>
  <p class="hint">Times are in {{.Data.Zone}}.</p>
  <div class="actions"><button type="submit" class="button button--primary">Book the room</button></div>
</form>
<section>
  <h2>This week</h2>
  <div class="week-wrap">
    <div class="week">
      {{range .Data.Week}}<div class="week-day at-col-{{.Col}} at-row-1"><span aria-hidden="true">{{.Label}}</span></div>{{end}}
      {{range .Data.Times}}<div class="week-time at-col-1 at-row-{{.Row}}">{{.Label}}</div>{{end}}
      {{range .Data.Items}}<div class="week-item at-col-{{.Col}} at-row-{{.Row}} span-{{.Span}}"><span class="visually-hidden">{{.Day}}</span>{{.Text}}</div>{{end}}
    </div>
  </div>
</section>
<section>
  <h2>Every reservation</h2>
  <ol class="notes">
    {{range .Data.Reservations}}
    <li><div><p class="note-body">{{.Room}}: {{.Purpose}}</p><p class="hint">{{date .Start}} to {{date .End}}</p></div></li>
    {{end}}
  </ol>
  <p><a href="/reservations/calendar.ics">Download your reservations as a calendar file</a></p>
</section>
</div>
{{end}}
```

Each person sees and downloads only their own reservations, and an
administrator sees everyone's:

```markdown
| See your reservations `reservation.list` | `GET /reservations` | own | own | yes | no | no | no |
| Book a room `reservation.add` | `POST /reservations` | yes | yes | yes | no | no | no |
| Download your reservations `reservation.calendar` | `GET /reservations/calendar.ics` | own | own | yes | no | no | no |
```

`internal/web/reservations_test.go` registers the rows. Each seeded or
created reservation books a room named after its marker, so that none of
them overlaps another:

```go
package web

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/backbar-dev/circuit/testkit"

	"github.com/backbar-dev/gas/internal/store"
)

func init() {
	matrixActions["reservation.list"] = testkit.List("reservations", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/reservations", nil)
	})
	matrixActions["reservation.add"] = testkit.Create("reservations", func(marker string) *http.Request {
		v := url.Values{"room": {"Room " + marker}, "purpose": {"Meeting " + marker}, "date": {"2030-06-03"}, "from": {"09:00"}, "to": {"10:00"}}
		r := httptest.NewRequest(http.MethodPost, "/reservations", strings.NewReader(v.Encode()))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		return r
	})
	matrixActions["reservation.calendar"] = testkit.List("reservations", func() *http.Request {
		return httptest.NewRequest(http.MethodGet, "/reservations/calendar.ics", nil)
	})
	matrixSeeds["reservations"] = func(t *testing.T, st *store.Store, owner testkit.Identity, marker string) string {
		ctx := owner.Context(context.Background())
		g, err := st.Records().Create(ctx, "reservations")
		if err != nil {
			t.Fatal(err)
		}
		start := time.Date(2030, 6, 3, 9, 0, 0, 0, time.UTC)
		id, err := st.Reserve(ctx, g, "Room "+marker, "Meeting "+marker, start, start.Add(time.Hour))
		if err != nil {
			t.Fatal(err)
		}
		return fmt.Sprint(id)
	}
}
```

Then prove the guarantee. `internal/web/reservations_race_test.go` starts
two copies of the app on one database file, as a deploy does, and sends
twenty overlapping bookings of one room at the same moment, half to each
copy. Exactly one may be saved, and every other person must be told that
the room is taken. Bookings that touch at their ends must all be saved:

```go
package web

import (
	"context"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"

	"github.com/backbar-dev/circuit/gateway"
	"github.com/backbar-dev/circuit/sqlitex"

	"github.com/backbar-dev/gas/internal/config"
	"github.com/backbar-dev/gas/internal/store"
)

// twoCopies starts two copies of the app on one database file, and returns
// their handlers and the file's path.
func twoCopies(t *testing.T) ([]http.Handler, string) {
	t.Helper()
	path := filepath.Join(t.TempDir(), "shared.db")
	var out []http.Handler
	for range 2 {
		st, err := store.Open(context.Background(), path)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { st.Close() })
		srv, err := New(Deps{Config: config.Config{PublicURL: origin}, Store: st,
			Log:  slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelError})),
			Site: Site{Title: "Starter app", Organisation: "Org", ContactEmail: "help@example.org", DataClass: "none"}})
		if err != nil {
			t.Fatal(err)
		}
		out = append(out, srv.Handler())
	}
	return out, path
}

// book sends the requests at the same moment, the i'th to copy i%2, and
// returns each answer's status.
func book(copies []http.Handler, forms []url.Values) []int {
	codes := make([]int, len(forms))
	var wg sync.WaitGroup
	gate := make(chan struct{})
	for i, form := range forms {
		wg.Add(1)
		go func() {
			defer wg.Done()
			r := proxyRequest(http.MethodPost, "/reservations", strings.NewReader(form.Encode()))
			r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
			r.Header.Set("Origin", origin)
			r.Header.Set(gateway.HeaderEmail, fmt.Sprintf("person%d@example.org", i))
			r.Header.Set(gateway.HeaderRoles, "user")
			w := httptest.NewRecorder()
			<-gate
			copies[i%2].ServeHTTP(w, r)
			codes[i] = w.Code
		}()
	}
	close(gate)
	wg.Wait()
	return codes
}

func countReservations(t *testing.T, path string) int {
	t.Helper()
	db, err := sqlitex.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var n int
	if err := db.QueryRow(`SELECT count(*) FROM reservations`).Scan(&n); err != nil {
		t.Fatal(err)
	}
	return n
}

func TestSimultaneousOverlappingReservations(t *testing.T) {
	copies, path := twoCopies(t)
	shapes := [][2]string{{"09:00", "11:00"}, {"10:00", "12:00"}, {"09:30", "10:30"}, {"08:00", "13:00"}}
	var forms []url.Values
	for i := range 20 {
		sh := shapes[i%len(shapes)]
		forms = append(forms, url.Values{"room": {"Room 4"}, "purpose": {fmt.Sprintf("Meeting %d", i)}, "date": {"2030-06-03"}, "from": {sh[0]}, "to": {sh[1]}})
	}
	saved, refused := 0, 0
	for i, code := range book(copies, forms) {
		switch code {
		case http.StatusSeeOther:
			saved++
		case http.StatusConflict:
			refused++
		default:
			t.Errorf("booking %d answered %d", i, code)
		}
	}
	if saved != 1 || refused != 19 || countReservations(t, path) != 1 {
		t.Fatalf("%d saved and %d refused, with %d in the database; want 1, 19 and 1", saved, refused, countReservations(t, path))
	}
}

func TestSimultaneousAdjacentReservations(t *testing.T) {
	copies, path := twoCopies(t)
	var forms []url.Values
	for _, sh := range [][2]string{{"08:00", "09:00"}, {"09:00", "10:00"}, {"10:00", "11:00"}, {"11:00", "12:00"}} {
		forms = append(forms, url.Values{"room": {"Room 4"}, "purpose": {"Training"}, "date": {"2030-06-03"}, "from": {sh[0]}, "to": {sh[1]}})
	}
	for i, code := range book(copies, forms) {
		if code != http.StatusSeeOther {
			t.Errorf("booking %d answered %d", i, code)
		}
	}
	if n := countReservations(t, path); n != 4 {
		t.Fatalf("%d reservations saved, want 4", n)
	}
}
```

The trigger is tested on its own, by writing past the store, so that
removing it fails a test even while the check in the store still holds.
`internal/store/reservations_test.go`:

```go
package store

import (
	"context"
	"strings"
	"testing"
)

func TestDatabaseRefusesAnOverlap(t *testing.T) {
	st := open(t)
	ctx := context.Background()
	insert := `INSERT INTO reservations(owner_email, room, purpose, starts_at, ends_at) VALUES ('a@example.org', 'Room 4', 'x', ?, ?)`
	if _, err := st.db.ExecContext(ctx, insert, "2030-06-02T23:00:00Z", "2030-06-03T01:00:00Z"); err != nil {
		t.Fatal(err)
	}
	if _, err := st.db.ExecContext(ctx, insert, "2030-06-03T00:00:00Z", "2030-06-03T02:00:00Z"); err == nil || !strings.Contains(err.Error(), overlapText) {
		t.Fatalf("an overlapping reservation written past the store: %v", err)
	}
	if _, err := st.db.ExecContext(ctx, insert, "2030-06-03T01:00:00Z", "2030-06-03T02:00:00Z"); err != nil {
		t.Fatalf("a reservation that touches the first: %v", err)
	}
}
```

The recipe check (`testdata/check-recipes.py`) also removes the trigger and
requires `TestDatabaseRefusesAnOverlap` to fail, then removes the check in
`Reserve` as well and requires `TestSimultaneousOverlappingReservations` to
fail. Run `make generate`, which adds the reservations and the check's
reason to `design-docs/records.md`.

## Tests outside the access matrix

The access matrix tests who may reach each record through the app's pages.
A test of the app's own may also check the `ownership` package's answer
directly, such as a store test that a member cannot record a loan. The
mutation run (`kitmutate`, which `make ci` runs) switches each ownership
check off in turn and requires the access matrix to fail. A test of the
app's own fails there as well, and the run then reports MISSED, because a
failure outside the matrix proves nothing about it. Only the matrix may
exercise the ownership checks in that run, so begin each such test with
`testkit.SkipInMutationRun(t)`:

```go
package store

import (
	"context"
	"errors"
	"testing"

	"github.com/backbar-dev/circuit/gateway"
	"github.com/backbar-dev/circuit/ownership"
	"github.com/backbar-dev/circuit/testkit"
)

// A member cannot record a loan for anyone. The mutation run switches this
// check off, so the test runs only outside it.
func TestMemberCannotLend(t *testing.T) {
	testkit.SkipInMutationRun(t)
	member := gateway.WithIdentity(context.Background(), gateway.Identity{Email: "member@example.org", Roles: []string{"user"}})
	if _, err := open(t).Records().CreateOnBehalf(member, "loans", "someone@example.org"); !errors.Is(err, ownership.ErrNotFound) {
		t.Errorf("a member recording a loan: %v, want ErrNotFound", err)
	}
}
```

A file whose tests all check ownership may instead begin with the build
constraint `//go:build !ownership_mutate`. A test that does not touch
ownership, such as a search or a date calculation, needs neither.

## Reading files the host produces

Some apps show what the server itself has produced, such as the evidence a
host check writes each night. kitlint refuses every host path in the app's
`docker-compose.yml`, read-only ones included, because the app's repository
would then choose which of the server's folders the app can read. The
platform keeps that choice. The app asks for a named volume that the
platform creates, and mounts it read-only:

```yaml
    volumes:
      - starterapp_data:/data
      # The host's files, read-only. The server repo creates the volume.
      - evidence:/evidence:ro

volumes:
  starterapp_data:
  evidence:
    name: starterapp-evidence
    external: true
```

`external: true` means Docker never creates the volume for the app, so a
deploy fails until the platform owner has created it, rather than starting
the app on an empty folder. In the server repo, the app's
`apps/starterapp/deploy.sh` hook, which every deploy runs as root, creates
the volume once, bound to the one folder the host writes:

```bash
#!/usr/bin/env bash
# Release hook for starterapp: the volume holding the host's files, which
# the app mounts read-only. Idempotent.
set -euo pipefail
install -d -m 0755 /var/lib/vps-evidence/starterapp
docker volume inspect starterapp-evidence >/dev/null 2>&1 ||
  docker volume create --driver local --opt type=none --opt o=bind \
    --opt device=/var/lib/vps-evidence/starterapp starterapp-evidence >/dev/null
```

Whatever writes the files on the host writes them into that folder and
nowhere else, and never writes a secret, a log line or anything about a
person there. Every file in it is readable by the app. Agree the folder, and
what goes into it, with the platform owner.

The app reads a file by its name with `os.OpenRoot`, which refuses a name
that leaves the folder, such as `../etc/passwd`, and a link that points out
of it. `internal/web/evidence.go`:

```go
package web

import "os"

// evidenceDir is where the platform mounts the host's files, read-only.
const evidenceDir = "/evidence"

// readEvidence reads one file the host wrote, by its name inside the mount.
func readEvidence(name string) ([]byte, error) {
	root, err := os.OpenRoot(evidenceDir)
	if err != nil {
		return nil, err
	}
	defer root.Close()
	return root.ReadFile(name)
}
```

Treat what the file says as a report from the host, not a fact: show when
it was written, and say so plainly when the file is missing or older than
expected.

## Calling an outside service

Declare the service in `backbar.yaml`, with what it is for and what it receives:

```yaml
outbound:
  - host: api.example.org
    purpose: Sends branch names to look up their opening hours
```

Then call it through the server's client, `s.http`, which refuses any host
not in `backbar.yaml`:

```go
package web

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"time"
)

type branchHours struct {
	Branch string `json:"branch"`
	Hours  string `json:"hours"`
}

func (s *Server) openingHours(ctx context.Context, branches []string) ([]branchHours, error) {
	// A slow service must not hold up the page.
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	u := "https://api.example.org/v1/hours?" + url.Values{"branch": branches}.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	resp, err := s.http.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("opening hours: status %d", resp.StatusCode)
	}
	var out []branchHours
	err = json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&out)
	return out, err
}
```

If the service requires an API key, add a setting to the existing
`settings` list in `backbar.yaml`. Keep the other entries.

```yaml
settings:
  - name: EXAMPLE_API_KEY
    secret: true
    required: true
    purpose: Read the opening hours of each library branch
```

Machine lists `EXAMPLE_API_KEY` in the copy's generated `.env.example`.
The operator sets the value in the [server's encrypted settings](DEPLOYING.md#what-the-platform-owner-does).
For the local example, add `EXAMPLE_API_KEY=CHANGE_ME` to
`deploy/apps/starterapp/.env.example`.
Read the value in `internal/config/config.go` and send it in the header
the service expects.
Run `make generate` to update the connections page in the design docs.

If a library wants an `*http.Client`, give it `s.http`. Declare every
third-party library under `circuit.libraries` in `backbar.yaml`, with what it is for;
`make lint` fails on an undeclared one. A library that makes its own
connections and cannot take `s.http` is a question for the platform owner.

To test code that calls an outside service, hide the call behind a function
or interface field on the server, set from `Deps`, and give tests a fake.
Tests never reach the real service, and the egress client refuses the
loopback address a test server would use.

## Sending email

Declare email in `backbar.yaml`.

```yaml
email:
  purpose: Tells the rota coordinator when a swap is requested
```

Add the starter's email switch to the existing `settings` list.

```yaml
settings:
  - name: EMAIL_BACKEND
    secret: false
    required: false
    default: "off"
    purpose: Set to smtp to send mail or leave off to disable it
```

The server operator records `grants.email` and its reason in the copy's
`backbar-decisions.yaml`. The grant covers the relay settings and sender
address. Leave those five names out of `settings` and the relay out of
`outbound`.

Then send through `s.mail`:

```go
package web

import (
	"context"
	netmail "net/mail"

	"github.com/backbar-dev/circuit/mail"
)

func (s *Server) tellCoordinator(ctx context.Context, to, link string) error {
	return s.mail.Send(ctx, mail.Message{
		From:    s.cfg.EmailFrom,
		To:      []netmail.Address{{Address: to}},
		Subject: "A swap has been requested",
		Text:    "A swap has been requested on the rota. You can review it here:\n\n" + link,
	})
}
```

Locally, `make run` sets `EMAIL_BACKEND=log` and `MAIL_FROM` and prints each
email to the log. On a server, set `EMAIL_BACKEND=smtp`, `MAIL_FROM`,
`SMTP_USERNAME` and `SMTP_PASSWORD` in the app's settings. Use the server's
`SMTP_HOST` and `SMTP_PORT` when supplied. Otherwise set `SMTP_HOST`.
The starter uses STARTTLS on port 587, Circuit's default. The platform
owner mints the SES credentials. Build links from `s.cfg.PublicURL`,
never from the request.

To queue each message rather than send it inside the request, or to send
to the demonstration's captured inbox, see "Email through the job queue".

## Emailing the members of a group

Group membership is set in the sign-in service, and the app never keeps a
copy. For work done when nobody is signed in, such as a weekly email to a
group, the app reads the group's members from the sign-in service at the
moment it needs them. List the group in `backbar.yaml`:

```yaml
directory:
  - group: starterapp_coordinators
```

Then read the members through `s.members` and send each person their own
message, so that no one sees the others' addresses:

```go
package web

import (
	"context"
	"fmt"
	netmail "net/mail"

	"github.com/backbar-dev/circuit/mail"
)

// emailCoordinators sends one message to each member of the group, read
// from the sign-in service at the moment of sending.
func (s *Server) emailCoordinators(ctx context.Context, subject, text string) error {
	addrs, err := s.members.Members(ctx, "starterapp_coordinators")
	if err != nil {
		return fmt.Errorf("reading the coordinators: %w", err)
	}
	for _, a := range addrs {
		err := s.mail.Send(ctx, mail.Message{
			From:    s.cfg.EmailFrom,
			To:      []netmail.Address{{Address: a}},
			Subject: subject,
			Text:    text,
		})
		if err != nil {
			return err
		}
	}
	return nil
}
```

Read the members each time; never store them. An error such as
`gateway.ErrMembersRefused` means the app has not been given that group or
the group does not exist yet, not that the group is empty, so report it
rather than sending to nobody. Never fall back to a list of addresses kept
anywhere else.

Run `make generate` after changing `directory`, and tell the platform owner:
the gateway must be told which groups the app may read, and the app needs a
token, as `docs/DEPLOYING.md` describes. Until then, `s.members` answers
`gateway.ErrMembersNotConfigured`. Locally, it always does.

## Receiving a webhook

Declare the route and its setting in `backbar.yaml`.

```yaml
routes:
  - {path: /hooks/github, methods: [POST], who: webhook}
```

```yaml
settings:
  - name: GITHUB_WEBHOOK_SECRET
    secret: true
    required: true
    purpose: Checks that pushes come from GitHub
```

Add `GITHUB_WEBHOOK_SECRET=CHANGE_ME` to
`deploy/apps/starterapp/.env.example`. The server operator records the
same path and methods, `check: app` and a reason (`why`) under
`grants.webhooks` in the copy's `backbar-decisions.yaml`.

Record deliveries in the same database as the rest of the app. Add
`Replay *webhook.SQLiteReplay` to `Store` in `internal/store/store.go`.
In `internal/store/prepare.go`, add this block to `Prepare` just before
`return snapLease, queue, nil`.

```go
	s.Replay, err = s.WebhookReplay(ctx)
	if err != nil {
		return nil, nil, err
	}
```

Create every helper table in `Prepare` regardless of the app's settings.
An app's CI runs without the webhook secret. If you wait for that secret
before creating `kit_webhook_deliveries`, both the build and its tests
can miss the table. Pass the prepared replay store to the handler in
`internal/web/hooks.go`.

```go
package web

import (
	"errors"
	"net/http"
	"os"

	"github.com/backbar-dev/circuit/webhook"
)

// newGitHubHook leaves the endpoint closed until its setting is present.
func (s *Server) newGitHubHook(replay *webhook.SQLiteReplay) (*webhook.Endpoint, error) {
	secret := os.Getenv("GITHUB_WEBHOOK_SECRET")
	if secret == "" {
		return nil, nil
	}
	if replay == nil {
		s.log.Warn("GitHub webhook disabled because Prepare did not initialise the replay store")
		return nil, nil
	}
	if len(secret) < webhook.MinSecretBytes {
		return nil, errors.New("GITHUB_WEBHOOK_SECRET must be at least 32 characters")
	}
	return webhook.Handler(webhook.NewGitHub([]byte(secret)), replay, webhook.Options{Log: s.log},
		func(w http.ResponseWriter, r *http.Request, body []byte) {
			// body is the verified delivery. Act on it, then answer 2xx.
			w.WriteHeader(http.StatusAccepted)
		}), nil
}

```

In `internal/web/server.go`, import `github.com/backbar-dev/circuit/webhook`.
Add `github *webhook.Endpoint` to `Server`. Build the endpoint at the end
of `New`, before `return s, nil`.

```go
	if d.Store != nil {
		if s.github, err = s.newGitHubHook(d.Store.Replay); err != nil {
			return nil, err
		}
	}
```

Register it in `Routes`.

```go
rt.Handle("POST /hooks/github", access.Webhook("GitHub pushes"), s.github)
```

The router accepts only a handler from `webhook.Handler` on a webhook route,
so a webhook cannot be served without verification. During route generation
or when the setting is absent, `s.github` is nil and answers 404. This lets
the ordinary tests and container checks run without a key. If the key is set
but the replay store is missing, the endpoint stays closed and the server
logs a warning. With the store ready, a nonempty key shorter than 32 bytes
stops startup. The handler checks the signature
and body size before passing a delivery to your function. It remembers
successful GitHub delivery IDs for 90 days. GitHub signs no timestamp.

To enable the endpoint locally, run
`GITHUB_WEBHOOK_SECRET="$(openssl rand -hex 32)" make run`.
The server reads this setting from its environment. Editing an example
file alone leaves it unset. For deployment, follow the
[settings step](DEPLOYING.md#what-the-platform-owner-does) and use the
same value in the sender's webhook settings. Machine holds back the copy
if this required setting is missing. Keep the value out of the repository.

## Something that runs on a schedule

Add the work to the store, `internal/store/notes.go` for this example:

```go
// DeleteNotesBefore deletes notes saved before the cutoff and says how many.
func (s *Store) DeleteNotesBefore(ctx context.Context, cutoff time.Time) (int64, error) {
	res, err := s.db.ExecContext(ctx, `DELETE FROM notes WHERE created_at < ?`,
		cutoff.UTC().Format(time.RFC3339Nano))
	if err != nil {
		return 0, err
	}
	return res.RowsAffected()
}
```

Import `github.com/backbar-dev/circuit/lease` in `cmd/server/main.go`. Start
the job beside the snapshot, before `lc.Started()`. During a deploy the old
and new containers can share a database. The lease lets one run the job.
The lifecycle starts the job when the app becomes active and stops it when
the app stops.

```go
	cleanup, err := st.Lease(ctx, "delete-old-notes", lease.Options{Log: log})
	if err != nil {
		fatal(err)
	}
	lc.OnActive("delete-old-notes", func(ctx context.Context) error {
		return cleanup.Run(ctx, func(ctx context.Context) error {
			t := time.NewTicker(24 * time.Hour)
			defer t.Stop()
			for {
				select {
				case <-ctx.Done():
					return nil
				case <-t.C:
					n, err := st.DeleteNotesBefore(ctx, time.Now().AddDate(0, -6, 0))
					if err != nil {
						log.Error("delete old notes", "err", err)
						continue
					}
					log.Info("deleted old notes", "count", n)
				}
			}
		})
	})
```

Keep scheduled work short and safe to repeat: the app may restart at any
time, and an interrupted run should do no harm when it runs again.

## Work outside the request

A request does only the work the person is waiting for. Anything slower,
such as an email or a call to an outside service, goes on the job queue in
the app's database. Enqueue the job in the same transaction as the write
that calls for it, so that the job exists exactly when the write does. Keep
the payload to identifiers, never a person's details.

```go
package store

import (
	"context"
	"strconv"

	"github.com/backbar-dev/circuit/jobs"
)

// BookRoom saves a booking, from the bookings recipe above, and queues
// its confirmation email in the same transaction. The key means the
// booking can never queue a second email.
func (s *Store) BookRoom(ctx context.Context, q *jobs.Queue, day, room string) (int64, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, err
	}
	defer tx.Rollback()
	res, err := tx.ExecContext(ctx, `INSERT INTO bookings(starts_on, room_name) VALUES (?, ?)`, day, room)
	if err != nil {
		return 0, err
	}
	id, err := res.LastInsertId()
	if err != nil {
		return 0, err
	}
	ref := strconv.FormatInt(id, 10)
	if _, _, err := q.EnqueueTx(ctx, tx, "booking-email", []byte(ref), jobs.Key("booking-email:"+ref)); err != nil {
		return 0, err
	}
	return id, tx.Commit()
}
```

Register the handler in `New` in `internal/web/server.go`, with
`d.Jobs.Handle("booking-email", s.sendBookingEmail)`, and write it beside
the other handlers:

```go
package web

import (
	"context"

	"github.com/backbar-dev/circuit/jobs"
)

// sendBookingEmail runs on the queue, not in a request. It may run twice
// after a crash, so it must do no harm when repeated.
func (s *Server) sendBookingEmail(ctx context.Context, j jobs.Job) error {
	bookingID := string(j.Payload)
	s.log.Info("booking email", "booking", bookingID)
	return nil
}
```

One worker runs by default. A handler that returns an error runs again
after a growing delay, up to five times; the job is then marked failed and
the log says why. A job interrupted by a deploy goes back to the queue
without using an attempt.

## Who is signed in

In a handler, `gateway.From(r.Context())` returns the identity on any route
that is not public. Its fields are `Email`, `Name` and `Roles`, with
`HasRole`, `AtDomain` and `Display()` to ask about them. In a
template, the same identity is `.Identity`, and `.SignedIn` says whether
there is one. Never read a name, an email address or a role from a form or a
query string.

When separate groups need records kept apart, run a separate copy of the
app for each group that needs its own records.

## Email through the job queue

Use this recipe when the brief asks the app to notify people by email and
the request must not wait for the mail server, or when the app sends mail
to the demonstration's captured inbox. "Sending email" above sends inside
the request; this recipe queues each message instead.

Keep the email declaration in "Sending email". Add `MAIL_TRANSPORT` to
the same `settings` list as an optional, nonsecret setting. Apps that use
the captured inbox also declare `MAIL_CAPTURE_ADDR` and
`MAIL_CAPTURE_DOMAIN` there.

The kit chooses the transport from `MAIL_TRANSPORT`. Use it only when that
setting is present, and keep the starter's `mailer` otherwise, so that a
server without the setting keeps the starter's protections: `EMAIL_BACKEND`
is off unless it is set, and `EMAIL_BACKEND=log` is refused on a server.
In `cmd/server/main.go`, after the job queue is built and before
`web.New`:

```go
	// Queued email (docs/RECIPES.md). Without MAIL_TRANSPORT, the starter's
	// EMAIL_BACKEND rules apply unchanged.
	sender := mailer(cfg, log)
	if os.Getenv("MAIL_TRANSPORT") != "" {
		if sender, err = mail.FromEnv(log); err != nil {
			fatal(err)
		}
	}
	queued := mail.NewQueue(queue, sender) // registers the kit.mail job
```

`mail.NewQueue` registers a job kind, which must happen before the queue
runs; the starter's queue runs only once the app is active, so anywhere
before `lc.Started()` is safe. Give `web.Deps` a field `Mailer
*mail.Mailer`, set it to `queued`, and keep it on the server as
`s.mailer`. Send from a request, and queue it in the same transaction as the write
that calls for it:

```go
	err := s.mailer.SendTx(ctx, tx, mail.Message{
		From:    s.cfg.EmailFrom,
		To:      []netmail.Address{{Address: requesterEmail}},
		Subject: "Your request has been answered",
		Text:    "Your request has been answered. You can read the answer here:\n\n" + link,
	})
```

`s.mailer.Send(ctx, msg)` does the same outside a transaction. Either one
checks the message in the request, so a message the transport would refuse
is never queued.

`mail.FromEnv` reads these settings:

- `MAIL_TRANSPORT=ses`, with `SMTP_HOST`, `SMTP_PORT` (587 unless set),
  `SMTP_USERNAME` and `SMTP_PASSWORD`;
- `MAIL_TRANSPORT=capture`, with `MAIL_CAPTURE_ADDR`, a service name and
  port such as `mail-capture:2525`, and `MAIL_CAPTURE_DOMAIN`, such as
  `demo.example.invalid`, for the demonstration's captured inbox;
- `MAIL_TRANSPORT=log`, which prints each message to the log, for this
  computer only.

The traps are these:

- `MAIL_TRANSPORT=log` prints whole messages, which on a server reach the
  shipped logs. In `internal/config/config.go`, refuse it unless
  `PUBLIC_URL` is local, as the starter refuses `EMAIL_BACKEND=log`.
- The From address comes from `MAIL_FROM`, which the starter reads for
  `EMAIL_BACKEND=log` and `EMAIL_BACKEND=smtp`. Read it in `config.Load`
  whenever `MAIL_TRANSPORT` is set too. With the capture transport, the From
  and any Reply-To must be at `MAIL_CAPTURE_DOMAIN`, such as
  `Requests <requests@demo.example.invalid>`.
- With `MAIL_TRANSPORT` unset and `EMAIL_BACKEND=off`, the Mailer wraps
  the starter's `noMail`, and a queued message is lost after its retries.
  Give `noMail` a method `Check(mail.Message) error` that returns the same
  error as its `Send`, so that the Mailer refuses the message in the
  request instead.
- Each message has exactly one recipient. To tell several people, send each
  their own message.
- In the demonstration, address the message to the persona's own address
  as the app's records hold it, such as
  `ada.lovelace.k3m2qz@demo.example.invalid`. The capture transport
  refuses any other recipient.
- `mail.IsPermanent(err)` reports whether a send failed for good, such as
  a 5xx reply. `jobs.Permanent(err)` is different: it wraps an error so
  that the queue stops retrying the job. The Mailer already does both.
- The Mailer's jobs are ephemeral: once sent or failed, the message is
  wiped. Never put a person's details in any other job's payload.

## Shown inside the Front desk

Use this recipe when the brief says that the app is shown inside the Front
desk, or that its footer links to a page about how it was built. Both
settings are off unless they are set, and with neither set every page is
byte for byte as before.

Read the settings in `main` in `cmd/server/main.go`, before `web.New`:

```go
	fr, err := frame.FromEnv(cfg.PublicURL, m.Name)
	if err != nil {
		fatal(err)
	}
```

Add a field `Frame frame.Config` to `Deps` and `frame frame.Config` to
`Server` in `internal/web/server.go`, set `Frame: fr` in `main` and
`frame: d.Frame` in `New`, and pass it to the router in `Routes`:

```go
	rt := router.New(router.Options{PublicOrigin: s.cfg.PublicURL, App: s.site.Name, Log: s.log, Deny: s.deny,
		AppName: s.site.Title, Busy: s.busy, Frame: s.frame})
```

In `internal/web/render.go`, add two fields to `view` and fill them in
`newView`. kitlint refuses the name of the unescaped HTML type anywhere in
the app's code, so the script's field is typed `any`; the kit has already
built the script, and `html/template` writes it as it is:

```go
	// FrameTag is the Front desk's location script, carrying the response's
	// nonce, or empty when framing is off.
	FrameTag any
	// BuiltURL is the "How this was built" page, or empty when none is set.
	BuiltURL string
```

```go
	FrameTag: s.frame.Tag(r.Context()), BuiltURL: s.frame.BuiltURL(),
```

In `internal/web/templates/layout.html`, replace the `</head>` line, and
add the link at the end of the footer's Privacy line, after
`<p><a href="/privacy">Privacy</a></p>`, on the same line. Written this
way, neither adds a byte to a page while its setting is unset, so
`TestV1PagesUnchanged` still passes:

```text
{{with .FrameTag}}{{.}}
{{end}}</head>
```

```text
{{with .BuiltURL}}<p><a href="{{.}}">How this was built</a></p>{{end}}
```

The server's `.env` carries `FRAME_ANCESTOR`, the Front desk's origin, such
as `https://frontdesk.example.org`, on the app's own registrable domain,
and `BUILT_URL`, one https address. A value that breaks a rule stops the
app at start-up.

The traps are these:

- `FRAME_ANCESTOR` needs an https `PUBLIC_URL`, so `make run` refuses it.
  Leave it unset on this computer. On a server, a visit typed into the
  address bar is sent to the Front desk, which shows the app in its frame.
- The page's path, query string and title reach the Front desk's address
  bar. Never put a secret, a token or a person's details in a query string.
- If `FRAME_ANCESTOR` is set and `Frame` is not passed to the router, the
  app logs a warning at start-up and refuses to be framed.
- The healthcheck already prints `gateway-assertion=<mode>`, which Monitor
  reads. The app needs nothing for it.
