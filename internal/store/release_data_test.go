package store

import (
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/backbar-dev/circuit/gateway"
)

// TestReleaseData checks the meaning of rows left by both writers. Replace
// the notes here with the records and state changes your app needs to keep.
func TestReleaseData(t *testing.T) {
	if path := os.Getenv("KITCOMPAT_DB"); path != "" {
		step, err := strconv.Atoi(os.Getenv("KITCOMPAT_STEP"))
		if err != nil || step < 0 || step > 3 {
			t.Fatal("kitcompat needs a step from 0 to 3")
		}
		checkNotes(t, path, step)
		return
	}
	// A normal go test exercises all four opens with this checkout.
	path := filepath.Join(t.TempDir(), "notes.db")
	for step := range 4 {
		checkNotes(t, path, step)
	}
}

func checkNotes(t *testing.T, path string, step int) {
	t.Helper()
	ctx := gateway.WithIdentity(t.Context(), gateway.Identity{Email: "staff@example.org", Roles: []string{"user"}})
	s, err := Open(ctx, path)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	all, err := s.Records().Visible(ctx, "notes")
	if err != nil {
		t.Fatal(err)
	}
	// Old seed, new save, save after returning to the old release, final read.
	bodies := []string{"Meter 17 · north shed", "Change at 09:30\nPump stopped", "Released for service"}
	start := time.Date(2026, 1, 14, 9, 0, 0, 0, time.UTC)
	notes, err := s.Notes(ctx, all, len(bodies)+1)
	if err != nil {
		t.Fatal(err)
	}
	if len(notes) != step {
		t.Fatalf("open %d: got %d notes, want %d", step, len(notes), step)
	}
	for i, n := range notes {
		j := step - i - 1
		if n.ID != int64(j+1) || n.Body != bodies[j] || !n.CreatedAt.Equal(start.Add(time.Duration(j)*time.Minute)) {
			t.Fatalf("open %d: saved note %d changed", step, j+1)
		}
	}
	if step < len(bodies) {
		add, err := s.Records().Create(ctx, "notes")
		if err != nil {
			t.Fatal(err)
		}
		s.WithClock(func() time.Time { return start.Add(time.Duration(step) * time.Minute) })
		if _, err := s.AddNote(ctx, add, bodies[step]); err != nil {
			t.Fatal(err)
		}
	}
}
