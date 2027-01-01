package web

// The hosted example supplies its own introductions and links. Select it
// by configured origin, never by a request header. Setup removes this file,
// the call, its test and the template overrides from each new project.
func withHostedStarter(s *Server, partials []string) []string {
	if s.cfg.PublicURL == "https://starterapp.backbar.run" && s.site.ContactEmail == "contact@example.org" {
		return append(partials, "templates/hosted/starter.html")
	}
	return partials
}
