package store

import (
	"context"
	"log/slog"
	"os"
	"path/filepath"

	"github.com/backbar-dev/circuit/sqlitex"
)

// Notes contain free text. When the app stores a finite vocabulary such
// as a request status, list the permitted values next to the writer and
// use the same constants here.
var allowed = []sqlitex.AllowedValues{}

// CheckValues checks the actual rows in a migrated copy or a test fixture.
func (s *Store) CheckValues(ctx context.Context) error {
	return sqlitex.CheckValues(ctx, s.db, allowed)
}

// DataDefinition uses the same constructors as normal startup. It never
// opens SQLITE_PATH, starts workers or includes a person's records.
func DataDefinition(ctx context.Context) (sqlitex.Definition, error) {
	dir, err := os.MkdirTemp("", "gas-definition-")
	if err != nil {
		return sqlitex.Definition{}, err
	}
	defer os.RemoveAll(dir)
	s, err := Open(ctx, filepath.Join(dir, "app.db"))
	if err != nil {
		return sqlitex.Definition{}, err
	}
	defer s.Close()
	if _, _, err := s.Prepare(ctx, slog.Default()); err != nil {
		return sqlitex.Definition{}, err
	}
	return sqlitex.Describe(ctx, s.db, Migrations(), allowed)
}
