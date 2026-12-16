perl -0pi -e 's{^roles:}{outbound:\n  - host: api.example.org\n    purpose: Uses EXAMPLE_API_KEY\nroles:}m' backbar.yaml
