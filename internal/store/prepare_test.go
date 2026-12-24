package store

import (
	"context"
	"path/filepath"
	"testing"
)

func TestPrepareCreatesSchemaWithoutStartingWork(t *testing.T) {
	ctx := context.Background()
	s, err := Open(ctx, filepath.Join(t.TempDir(), "prepare.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = s.Close() })

	// Use app-independent data so this test survives retiring the starter.
	if _, err := s.db.ExecContext(ctx, `CREATE TABLE prepare_example (value TEXT);
INSERT INTO prepare_example VALUES ('unchanged');`); err != nil {
		t.Fatal(err)
	}

	for i := 0; i < 2; i++ {
		lease, queue, err := s.Prepare(ctx, nil)
		if err != nil {
			t.Fatalf("Prepare call %d: %v", i+1, err)
		}
		if lease == nil || queue == nil {
			t.Fatalf("Prepare call %d returned nil helpers", i+1)
		}
	}

	for _, want := range []struct{ typ, name string }{
		{"table", "kit_leases"},
		{"table", "kit_jobs"},
		{"index", "kit_jobs_due"},
	} {
		var found int
		if err := s.db.QueryRowContext(ctx, `SELECT count(*) FROM sqlite_master WHERE type = ? AND name = ?`, want.typ, want.name).Scan(&found); err != nil {
			t.Fatal(err)
		}
		if found != 1 {
			t.Errorf("%s %s count = %d, want 1", want.typ, want.name, found)
		}
	}

	for _, table := range []string{"kit_jobs", "kit_leases"} {
		var count int
		if err := s.db.QueryRowContext(ctx, `SELECT count(*) FROM `+table).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 0 {
			t.Errorf("%s has %d rows after Prepare, want no background records", table, count)
		}
	}

	var count int
	var value string
	if err := s.db.QueryRowContext(ctx, `SELECT count(*), min(value) FROM prepare_example`).Scan(&count, &value); err != nil {
		t.Fatal(err)
	}
	if count != 1 || value != "unchanged" {
		t.Errorf("Prepare changed existing data: %d rows, value %q", count, value)
	}
}
