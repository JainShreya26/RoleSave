# deploy

Everything needed to run RoleSave yourself with Docker Compose.

```sh
./rolesave setup
```

Press Enter at each question to run it on this computer at
`http://localhost:8080`. See the [self-hosting guide](../docs/SELF_HOSTING.md)
for servers, email, backups, and upgrades.

| File | What it is |
| --- | --- |
| `rolesave` | Sets up, starts, backs up, restores, and upgrades RoleSave. `./rolesave help` lists the commands. |
| `compose.yaml` | The services: RoleSave, a trimmed Supabase, the PDF converter, and Caddy. |
| `Caddyfile` | Serves the web app and Supabase on one address. |
| `db/roles.sql` | Sets the database passwords when the database is first created. |
| `migrate/` | The image that applies database migrations on each start. |
| `test-mail.yaml` | Only for CI: adds a mail catcher so the tests can open sign-up emails. |
| `.env` | Written by setup. Your secrets: keep it private. |
| `backups/` | Written by `./rolesave backup`. |
