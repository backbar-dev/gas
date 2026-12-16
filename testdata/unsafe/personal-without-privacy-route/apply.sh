perl -0pi -e 's{^  class: none$}{  class: personal}m' backbar.yaml
perl -0pi -e 's{\trt.HandleFunc\("GET /privacy"[^\n]*\n}{}' internal/web/server.go
go run ./cmd/server -caddy > deploy/apps/demo-app/demo-app.caddy
