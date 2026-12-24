package store

import (
	"context"
	"log/slog"

	"github.com/backbar-dev/circuit/jobs"
	"github.com/backbar-dev/circuit/lease"
)

// Prepare creates the database-backed helpers used by the server without
// starting their background work.
func (s *Store) Prepare(ctx context.Context, log *slog.Logger) (*lease.Lease, *jobs.Queue, error) {
	snapLease, err := s.Lease(ctx, "snapshot", lease.Options{Log: log})
	if err != nil {
		return nil, nil, err
	}
	queue, err := s.Jobs(ctx, jobs.Options{Log: log})
	if err != nil {
		return nil, nil, err
	}
	return snapLease, queue, nil
}
