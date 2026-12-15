package perftest

// make perf measures the app where it listens: k6 is pointed at the
// address the app was started on, and at no other.

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func (r *repo) fakeFile(name string) string {
	b, _ := os.ReadFile(filepath.Join(r.fake, name))
	return string(b)
}

var baseRe = regexp.MustCompile(`-e BASE=(\S+)`)

// k6Bases lists the BASE addresses k6 was given for its runs.
func (r *repo) k6Bases() []string {
	var out []string
	for _, m := range baseRe.FindAllStringSubmatch(r.k6Log(), -1) {
		out = append(out, m[1])
	}
	return out
}

func TestPerfPointsK6AtTheAppsOwnAddress(t *testing.T) {
	r := newRepo(t)
	res := r.run()
	r.expect(res, "pass")
	addr := strings.TrimSpace(r.fakeFile("server.addr"))
	if addr == "" {
		t.Fatal("the app was not started, or the fake server did not record its address")
	}
	bases := r.k6Bases()
	if len(bases) == 0 {
		t.Fatalf("k6 was never given a BASE address:\n%s", r.k6Log())
	}
	for _, b := range bases {
		if b != "http://"+addr {
			t.Errorf("k6 was pointed at %s, not the app at %s", b, addr)
		}
	}
}
