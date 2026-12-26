# Self-Hosting and Persistence

`openui-godot` is a pure GDScript OpenUI Lang 1.0 engine and native Godot 4 renderer. Demo presets are deterministic local streams. **Live AI Prompt** is the mode that streams from a real model gateway when a key is configured (see [.env.example](../.env.example)).

This guide is the recommended backend persistence architecture for teams that host a gateway or API behind Live AI Prompt mode. The GDScript addon does not open a database connection and does not read `NEON_DATABASE_URL`. Your gateway stores the data and serves it back to Godot clients over the same stream those clients already use.

Use that backend when you want to keep:

- streamed UI presets, so a generated OpenUI Lang program can be replayed later
- prompt history for Live AI Prompt sessions
- shared session state across more than one Godot client

## Why Neon

[Neon](https://neon.tech) serverless Postgres fits a Godot and OpenUI Lang backend for three practical reasons:

- **Instant branching.** Create a branch of the database for development or staging without hand-copying production data.
- **Autoscaling to zero.** An idle or lightly used gateway does not need a database that stays sized for peak traffic.
- **Standard Postgres connection string.** Any Postgres client your gateway already uses can connect with `NEON_DATABASE_URL`.

## Quick setup

1. Create a free Neon project at [https://neon.tech](https://neon.tech) and open the connection details for the database.
2. Copy the connection string into `NEON_DATABASE_URL` in the `.env` file used by your gateway or API. Start from [.env.example](../.env.example). Do not commit `.env`.
3. Create tables for presets and sessions. Example schema:

```sql
CREATE TABLE ui_presets (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text NOT NULL,
  oui_source  text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE prompt_sessions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id     text NOT NULL,
  prompt        text NOT NULL,
  oui_response  text,
  shared_state  jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX prompt_sessions_client_id_idx ON prompt_sessions (client_id);
```

`ui_presets` holds streamed OpenUI Lang programs you want to replay. `prompt_sessions` holds prompt history and shared session state, keyed by `client_id`, so more than one Godot client can load the same session.

Your gateway reads `NEON_DATABASE_URL` and writes these rows. Godot clients keep using the existing gateway stream. They do not need a Postgres driver.
