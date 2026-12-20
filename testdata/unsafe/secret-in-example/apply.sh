perl -0pi -e 's{#SMTP_PASSWORD=CHANGE_ME}{SMTP_PASSWORD=a-real-password-2026}' deploy/apps/*/.env.example
