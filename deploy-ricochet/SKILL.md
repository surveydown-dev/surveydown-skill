---
name: deploy-ricochet
description: Deploy a surveydown survey to a Ricochet server with the ricochet CLI, storing responses in SQLite under persistent/ or in PostgreSQL. Use when the user wants to deploy, publish, host, or update a surveydown survey on Ricochet, or download its SQLite responses.
---

# Deploy a surveydown survey to Ricochet

Deploy a surveydown survey to a [Ricochet](https://ricochet.rs) server with the `ricochet` CLI.
Ricochet runs the survey as a Shiny app from `app.R`.
We recommend storing responses in a SQLite database in the `persistent/` directory.
Ricochet keeps that directory across deploys, so there is no external database to set up.

This guide covers what is specific to surveydown.
For everything else about Ricochet, use the [`ricochet-cli` skill](https://github.com/ricochet-rs/skills/blob/main/plugins/ricochet/skills/ricochet-cli/SKILL.md).
If it is not installed, suggest `npx skills add ricochet-rs/skills`.

## Before you start

- **surveydown 1.6.0 or newer**, installed from CRAN or GitHub. `renv` cannot restore a version installed from a local checkout.
- **Quarto and `renv`** on your own computer. The server never renders the survey.
- **The `ricochet` CLI**. See the [install instructions](https://docs.ricochet.rs/latest/user/deployment/1-ricochet-cli/), and ask the user before installing it.
- **A Ricochet server**. `ricochet server list` shows the ones already set up. If there are none, ask for the address and add it:

  ```bash
  ricochet server add <profile> https://ricochet.example.com --default
  ```

  A user without a server can start a trial at [cloud.ricochet.rs](https://cloud.ricochet.rs), [host their own](https://docs.ricochet.rs), or use the [demo server](https://try.ricochet.rs).

## Step 1: Ask about the survey

Ask these together, and do not assume an answer:

1. **Where should responses be stored?**
   - **SQLite** (`mode: database`, recommended): a file in `persistent/`, with no database to set up.
   - **PostgreSQL** (`mode: database`): an external database. Follow [`connect-database/`](../connect-database/README.md) first.
   - **Preview** (`mode: preview`): a CSV for demos, which the next deploy removes.
2. **Should the survey use cookies?** With `use-cookies: true`, people can pick up where they left off after a reload.
3. **What are the name and slug?** The survey is served at `https://<server>/app/<slug>`.
4. **Who can open it?** Set `access_type` to one of these:
   - `external`: anyone with the link. A public survey needs this.
   - `internal`: everyone who can sign in to the server.
   - `private`: the owner and the collaborators they add. Use this if the user is unsure.

   The free Community Edition only serves `external` content.

Set `mode` and `use-cookies` under `survey-settings:` in `survey.qmd`.

## Step 2: Connect the storage

### SQLite (recommended)

Load RSQLite and set the path in `app.R` before connecting:

```r
library(surveydown)
library(RSQLite)

Sys.setenv(SD_URL = "sqlite://persistent/responses.sqlite3")
db <- sd_db_connect()
```

- Keep `library(RSQLite)`. surveydown only suggests RSQLite, so `renv::snapshot()` misses it otherwise.
- Keep the file in `persistent/`. A deploy replaces everything else in the app's folder.
- surveydown creates the folder, the file, and the `responses` table.
- Remove any `SD_URL` from a local `.env`, because `sd_db_connect()` loads that file and would use its value instead.
- Add `persistent/` to `.gitignore`, so responses are not committed.

### PostgreSQL

Keep `.env` out of the deploy with the `exclude` line in Step 4, because CLI 1.5.0 uploads it otherwise.
Pass the variable names on the first deploy, and the CLI reads the values from `.env` and encrypts them:

```bash
ricochet deploy . --follow -e SD_HOST -e SD_PORT -e SD_DBNAME -e SD_USER -e SD_TABLE -e SD_PASSWORD
```

`-e` only works on the first deploy.
To change the values later, run this from the survey folder:

```bash
ricochet app env-vars set SD_HOST SD_PORT SD_DBNAME SD_USER SD_TABLE SD_PASSWORD
```

Never ask the user to paste a password into the chat.

## Step 3: Build the survey and the lockfile

Run both from the survey folder:

```bash
Rscript -e 'surveydown::sd_build()'
Rscript -e 'renv::snapshot()'
```

- `sd_build()` writes `_survey/`, which has to be deployed. Run it after every edit to `survey.qmd`, or the deployed survey will not start.
- `renv::snapshot()` writes `renv.lock`. Run it again whenever the survey's packages change.
- The surveydown templates list `_survey` in `.gitignore`. That does not affect `ricochet deploy`, but remove the line if you deploy from Git.

## Step 4: Write `_ricochet.toml`

Put this file next to `app.R`:

```toml
[content]
name = "My survey"
slug = "my-survey"
entrypoint = "app.R"
access_type = "private"
content_type = "shiny"
exclude = [".env", ".Renviron", "persistent/**"]

[language]
name = "r"
packages = "renv.lock"

[repositories]
r = { CRAN = "https://cran.rpkgs.com" }

[serve]
min_instances = 0
max_instances = 5
spawn_threshold = 80
max_connections = 10
```

- Always use `app.R` with `content_type = "shiny"`. `ricochet detect` also offers `survey.qmd` as `quarto-r`, which would render a document instead of running the survey.
- Keep `exclude`. It leaves out your credentials and your local test responses.
- With `min_instances = 0`, the first person to open an idle survey waits for it to start. Set it to `1` to keep one instance running.
- Leave out `id`. The first deploy adds it, and later deploys use it to update the same survey, so keep it in the file.

## Step 5: Deploy

Check the file list, then deploy:

```bash
ricochet deploy . --dry-run
ricochet deploy . --follow
```

The list must include `app.R`, `survey.qmd`, `renv.lock`, and `_survey/`, and must not include `.env` or anything from `persistent/`.
Add `-S <profile>` to use a server other than the default.

If the CLI says the credentials are missing or expired, run `ricochet login` and deploy again.
It opens the user's browser, and the key lasts 8 hours.

For PostgreSQL, use the first deploy command from Step 2 instead.

## Step 6: Check that it works

Give the user the link that `deploy` prints, and ask them to submit a test response.
For SQLite, `responses.sqlite3` then appears under `persistent/` in the survey's **Files** tab.

## Download SQLite responses

New responses are written to `responses.sqlite3-wal` first, so the main file can look empty even though nothing is lost.

1. Download `responses.sqlite3` and `responses.sqlite3-wal` from the **Files** tab, ideally while nobody is taking the survey. If there is no `-wal` file, the main file has everything.
2. Put them in the same folder with exactly those names. SQLite ignores the `-wal` file if the browser renames either one, such as to `responses (1).sqlite3`.
3. Read the responses:

   ```r
   con <- DBI::dbConnect(RSQLite::SQLite(), "responses.sqlite3")
   responses <- DBI::dbReadTable(con, "responses")
   DBI::dbDisconnect(con)
   ```

`responses.sqlite3-shm` is not needed.

## Update a survey

After editing `survey.qmd`, rebuild and deploy again:

```bash
Rscript -e 'surveydown::sd_build()'
ricochet deploy . --follow
```

Saved responses stay in `persistent/`.

A deploy does not apply changes to `_ricochet.toml`.
Compare the file with the server first, so you do not undo a change someone made in the web UI, then apply it:

```bash
ricochet app settings
ricochet app settings update
```

## Fix common problems

| Problem                                         | Fix                                                                                                                              |
| ----------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| The page says the survey has to be built        | `_survey/` is missing or older than `survey.qmd`. Run `sd_build()` and deploy again.                                             |
| ``Required package file `renv.lock` not found`` | Run `renv::snapshot()` in the survey folder.                                                                                     |
| surveydown fails to install                     | It was installed from a local checkout. Install it from CRAN or GitHub, then run `renv::snapshot()` again.                       |
| `The RSQLite package is required`               | Add `library(RSQLite)` to `app.R`, run `renv::snapshot()`, and deploy again.                                                     |
| `dbListTables()` returns nothing                | Download the `-wal` file too. Also check the path, because `dbConnect()` creates an empty database when the file does not exist. |
| Responses disappear after a deploy              | The survey uses `preview` or `local` mode, or the SQLite file is outside `persistent/`.                                          |
| The survey never opens                          | Read its **Logs** tab in the web UI.                                                                                             |

For anything else, see the [Ricochet skills](https://github.com/ricochet-rs/skills) and the [Ricochet docs](https://docs.ricochet.rs).
