package web

import (
	"strings"
	"testing"

	"github.com/backbar-dev/gas/internal/config"
)

func TestPublicStarter(t *testing.T) {
	site := Site{Title: "Starter app", Organisation: "Your organisation", ContactEmail: "contact@example.org", DataClass: "none"}
	h := configuredServer(t, site, config.Config{PublicURL: "https://starterapp.backbar.run"}).Handler()
	for _, path := range []string{"/", "/privacy"} {
		body := get(h, path, "", "").Body.String()
		for _, unwanted := range []string{"Replace this page", "example.org", "Your organisation", "htmx.min.js", "alpine-csp.min.js"} {
			if strings.Contains(body, unwanted) {
				t.Errorf("%s includes %q", path, unwanted)
			}
		}
		for _, want := range []string{`href="https://backbar.run/start/creator/"`, `href="/privacy"`} {
			if !strings.Contains(body, want) {
				t.Errorf("%s is missing %q", path, want)
			}
		}
	}
	body := get(h, "/", "", "").Body.String()
	if !strings.Contains(body, `href="https://southbay.backbar.run/">Try the demo`) || !strings.Contains(body, `href="/notes"`) {
		t.Error("demo or team link missing")
	}
	if got := get(h, "/notes", "", "").Code; got != 401 {
		t.Errorf("anonymous notes returned %d", got)
	}
	signed := get(h, "/notes", "ann@example.org", "user")
	if signed.Code != 200 || !strings.Contains(signed.Body.String(), "alpine-csp.min.js") || strings.Contains(signed.Body.String(), "docs/RECIPES.md") {
		t.Error("signed-in notes lost their controls")
	}
	regular := get(newServer(t, site), "/", "", "").Body.String()
	if strings.Contains(regular, "southbay.backbar.run") {
		t.Error("the public demo leaked into another installation")
	}
}
