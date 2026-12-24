package store

import (
	"context"
	"path/filepath"
	"testing"
)

func open(t *testing.T) *Store {
	t.Helper()
	s, err := Open(context.Background(), filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

func TestReadyOnceOpened(t *testing.T) {
	s := open(t)
	if err := s.Ready(context.Background()); err != nil {
		t.Fatalf("Ready after Open: %v", err)
	}
	if _, err := s.db.Exec(`DELETE FROM kit_migrations`); err != nil {
		t.Fatal(err)
	}
	if err := s.Ready(context.Background()); err == nil {
		t.Fatal("Ready passed with migrations missing from kit_migrations")
	}
}
