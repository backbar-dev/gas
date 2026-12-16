perl -0pi -e 's{^  class: none$}{  class: health}m' backbar.yaml
# The declaration carries the data class, so an author regenerates it.
go run ./cmd/server -declaration > deploy/declaration.json
