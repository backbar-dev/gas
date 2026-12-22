package config

import (
	"strings"
	"testing"
)

func TestSignOutURL(t *testing.T) {
	const origin = "https://starter.example.org"
	const action = origin + "/_backbar/sign-out"
	t.Setenv("PUBLIC_URL", origin+"/")
	t.Setenv("SIGN_OUT_URL", "")
	t.Setenv("GATEWAY_ASSERTION", "")
	t.Setenv("STANDALONE_PROVIDER", "")
	if c, err := Load(); err != nil || c.StandaloneAuthelia {
		t.Fatal("the default profile must use the app's sign-out form")
	}
	t.Setenv("STANDALONE_PROVIDER", "authelia")
	if c, err := Load(); err != nil || !c.StandaloneAuthelia {
		t.Fatal("the standalone profile must retain the Authelia link")
	}
	t.Setenv("STANDALONE_PROVIDER", "")
	t.Setenv("GATEWAY_ASSERTION", "warn")
	for _, value := range []string{"", action} {
		t.Setenv("SIGN_OUT_URL", value)
		if cfg, err := Load(); err != nil || cfg.SignOutURL != value {
			t.Errorf("SIGN_OUT_URL = %q, got %q, %v", value, cfg.SignOutURL, err)
		}
	}
	for _, value := range []string{origin + "/logout", "https://auth.example.org/_backbar/sign-out"} {
		t.Setenv("SIGN_OUT_URL", value)
		if _, err := Load(); err == nil || !strings.Contains(err.Error(), "SIGN_OUT_URL") {
			t.Errorf("SIGN_OUT_URL = %q, want a configuration error, got %v", value, err)
		}
	}
}

func TestStandaloneSettings(t *testing.T) {
	const origin = "https://starter.example.org"
	t.Setenv("PUBLIC_URL", origin)
	for _, tc := range []struct{ provider, action, assertion, want string }{
		{"authelia", "", "off", ""},
		{"", origin + "/_backbar/sign-out", "enforce", ""},
		{"other", "", "", "STANDALONE_PROVIDER"},
		{"authelia", origin + "/_backbar/sign-out", "", "SIGN_OUT_URL"},
		{"authelia", "", "warn", "GATEWAY_ASSERTION"},
		{"authelia", "", "enforce", "GATEWAY_ASSERTION"},
	} {
		t.Setenv("STANDALONE_PROVIDER", tc.provider)
		t.Setenv("SIGN_OUT_URL", tc.action)
		t.Setenv("GATEWAY_ASSERTION", tc.assertion)
		_, err := Load()
		if (tc.want == "" && err != nil) || (tc.want != "" && (err == nil || !strings.Contains(err.Error(), tc.want))) {
			t.Errorf("settings %+v: %v", tc, err)
		}
	}
}

func TestLoad(t *testing.T) {
	t.Setenv("PUBLIC_URL", "https://starter.example.org/")
	t.Setenv("TIME_ZONE", "")
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if c.PublicURL != "https://starter.example.org" || c.AuthURL != "https://auth.example.org" {
		t.Fatalf("%+v", c)
	}
	if c.Zone.String() != "UTC" {
		t.Fatalf("the zone without TIME_ZONE is %v, want UTC", c.Zone)
	}
	t.Setenv("TIME_ZONE", "Australia/Melbourne")
	if c, err := Load(); err != nil || c.Zone.String() != "Australia/Melbourne" {
		t.Fatalf("TIME_ZONE: %v %v", c.Zone, err)
	}
}

func TestZone(t *testing.T) {
	for _, name := range []string{"UTC", "Australia/Melbourne", "Europe/London", " Pacific/Auckland "} {
		if z, err := Zone(name); err != nil || z.String() != strings.TrimSpace(name) {
			t.Errorf("Zone(%q) = %v, %v", name, z, err)
		}
	}
	for _, name := range []string{"", "Local", "Australia/Nowhere", "Melbourne", "AEST", "../../etc/passwd"} {
		if _, err := Zone(name); err == nil {
			t.Errorf("Zone(%q) accepted", name)
		} else if !strings.Contains(err.Error(), "Australia/Melbourne") {
			t.Errorf("Zone(%q): the refusal gives no example: %v", name, err)
		}
	}
}

// Without TIME_ZONE the app runs in UTC and logs exactly one warning, which
// names the setting; with it, the app logs none.
func TestZoneUnsetWarning(t *testing.T) {
	t.Setenv("PUBLIC_URL", "https://starter.example.org")
	for _, v := range []string{"", "   "} {
		t.Setenv("TIME_ZONE", v)
		c, err := Load()
		if err != nil {
			t.Fatal(err)
		}
		if c.Zone.String() != "UTC" || !c.ZoneUnset {
			t.Fatalf("TIME_ZONE=%q: zone %v, unset %v", v, c.Zone, c.ZoneUnset)
		}
		if w := c.Warnings(); len(w) != 1 || w[0] != ZoneUnsetWarning || !strings.Contains(w[0], "TIME_ZONE") {
			t.Fatalf("TIME_ZONE=%q: warnings %q", v, w)
		}
	}
	for _, v := range []string{"UTC", "Australia/Melbourne"} {
		t.Setenv("TIME_ZONE", v)
		c, err := Load()
		if err != nil {
			t.Fatal(err)
		}
		if c.ZoneUnset || len(c.Warnings()) != 0 {
			t.Fatalf("TIME_ZONE=%s: unset %v, warnings %q", v, c.ZoneUnset, c.Warnings())
		}
	}
}

func TestRefusals(t *testing.T) {
	cases := map[string]map[string]string{
		"no public url":        {"PUBLIC_URL": ""},
		"placeholder":          {"PUBLIC_URL": "https://x.example.org", "EMAIL_BACKEND": "smtp", "SMTP_HOST": "smtp.example.invalid", "SMTP_USERNAME": "test-user", "SMTP_PASSWORD": "CHANGE_ME", "MAIL_FROM": "test@example.invalid"},
		"smtp missing":         {"PUBLIC_URL": "https://x.example.org", "EMAIL_BACKEND": "smtp"},
		"bad backend":          {"PUBLIC_URL": "https://x.example.org", "EMAIL_BACKEND": "carrier-pigeon"},
		"bad from":             {"PUBLIC_URL": "http://127.0.0.1:8080", "EMAIL_BACKEND": "log", "MAIL_FROM": "not an address"},
		"http on a server":     {"PUBLIC_URL": "http://starter.example.org"},
		"path":                 {"PUBLIC_URL": "https://starter.example.org/app"},
		"credentials":          {"PUBLIC_URL": "https://u:p@starter.example.org"},
		"query":                {"PUBLIC_URL": "https://starter.example.org/?x=1"},
		"log mail on a server": {"PUBLIC_URL": "https://starter.example.org", "EMAIL_BACKEND": "log", "MAIL_FROM": "A <a@example.org>"},
		"unknown zone":         {"PUBLIC_URL": "https://starter.example.org", "TIME_ZONE": "Australia/Nowhere"},
		"server's own zone":    {"PUBLIC_URL": "https://starter.example.org", "TIME_ZONE": "Local"},
	}
	for name, env := range cases {
		t.Run(name, func(t *testing.T) {
			for k, v := range env {
				t.Setenv(k, v)
			}
			if _, err := Load(); err == nil {
				t.Fatal("accepted")
			} else if name == "placeholder" && !strings.Contains(err.Error(), "SMTP_PASSWORD still holds") {
				t.Fatalf("error does not name the setting: %v", err)
			}
		})
	}
}

func TestSMTP(t *testing.T) {
	t.Setenv("PUBLIC_URL", "https://starter.example.org")
	t.Setenv("EMAIL_BACKEND", "")
	t.Setenv("SMTP_HOST", "smtp.example.invalid")
	t.Setenv("SMTP_PORT", "587")
	t.Setenv("SMTP_USERNAME", "test-user")
	t.Setenv("SMTP_PASSWORD", "test-password")
	t.Setenv("MAIL_FROM", "Test <test@example.invalid>")

	c, err := Load()
	if err != nil || c.EmailBackend != "off" || c.EmailFrom.Address != "" {
		t.Fatalf("SMTP settings without an opt-in: backend %q, error %v", c.EmailBackend, err)
	}

	t.Setenv("EMAIL_BACKEND", "smtp")
	for _, port := range []string{"", "587"} {
		t.Setenv("SMTP_PORT", port)
		c, err := Load()
		if err != nil {
			t.Fatal(err)
		}
		if c.EmailBackend != "smtp" || c.SMTPHost != "smtp.example.invalid" ||
			c.SMTPUser != "test-user" || c.SMTPPass != "test-password" || c.EmailFrom.Address != "test@example.invalid" || c.EmailFrom.Name != "Test" {
			t.Fatal("SMTP settings were not loaded")
		}
	}

	for _, tc := range []struct {
		setting string
		value   string
	}{
		{"SMTP_PORT", "465"},
		{"SMTP_PORT", "invalid"},
		{"SMTP_USERNAME", ""},
		{"SMTP_PASSWORD", ""},
		{"MAIL_FROM", ""},
	} {
		t.Run(tc.setting+"/"+tc.value, func(t *testing.T) {
			t.Setenv(tc.setting, tc.value)
			if _, err := Load(); err == nil || !strings.Contains(err.Error(), tc.setting) {
				t.Fatalf("expected error naming %s, got %v", tc.setting, err)
			}
		})
	}
}

func TestLocalDevelopment(t *testing.T) {
	t.Setenv("PUBLIC_URL", "http://127.0.0.1:8080")
	t.Setenv("EMAIL_BACKEND", "log")
	t.Setenv("MAIL_FROM", "Dev <dev@example.org>")
	c, err := Load()
	if err != nil {
		t.Fatalf("local development settings refused: %v", err)
	}
	if c.EmailFrom.Address != "dev@example.org" || c.EmailFrom.Name != "Dev" {
		t.Fatal("local logging did not use MAIL_FROM")
	}
}
