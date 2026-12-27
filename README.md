# SECOP II Lakehouse: Colombia's public contracts, with every change recorded

[![CI](https://github.com/juancamil-o/secop-ii-lakehouse/actions/workflows/ci.yml/badge.svg)](https://github.com/juancamil-o/secop-ii-lakehouse/actions/workflows/ci.yml)

Every day this pipeline reads Colombia's public procurement data (SECOP II, published on
[datos.gov.co](https://www.datos.gov.co)) and keeps the history of each contract: every
extension, addition of money, suspension, transfer to a new contractor and early termination,
with its date and the values before and after.

- **History per contract**: `contrato_versiones` (one row per version, SCD type 2) and
  `historial_cambios` (one row per change, with its type).
- **Dashboard views**: the four views of the first version keep their names and columns, so the
  Metabase dashboard keeps working.
- **Data quality**: records flagged with the reason, and the share of empty values per column
  and day.
- **Alert**: contracts whose additions are above 50 % of the initial value (Ley 80 de 1993,
  art. 40), for a person to review.
- **Serverless on AWS**, all in Terraform: EventBridge Scheduler, Step Functions, Lambda, S3,
  Glue and Athena. dbt builds every table.
- **Tested** on every push: pytest, and `dbt build` on a small sample of real public data.

The data is public. People who work as contractors are not named anywhere (see
[Privacy](#privacy)).

## Architecture

```mermaid
flowchart LR
    API["datos.gov.co<br/>(Socrata API)"]
    subgraph AWS
        SCH["EventBridge Scheduler<br/>every day, 06:00 Bogotá"] --> SF["Step Functions"]
        SF -->|"Map: one call per dataset"| LX["Lambda: extraction<br/>(Python)"]
        LX --> BR[("S3 bronze<br/>NDJSON.gz")]
        LX --> SI[("S3 silver<br/>Parquet")]
        SF -->|"then"| LD["Lambda: dbt build"]
        LD --> ATH["Athena + Glue catalog"]
        SI --> ATH
        ATH --> GO[("S3 gold<br/>history, views,<br/>quality, alert")]
        SF -.->|"on failure"| SNS["SNS email"]
    end
    API --> LX
    GO --> MB["Metabase<br/>(EC2)"]
```

| Layer  | What it holds | Written by |
|--------|---------------|------------|
| bronze | The API pages, only the allowed columns, as NDJSON.gz | Python |
| silver | The same rows as Parquet, every column as text, one partition per day (`fecha_corte`) | Python |
| gold   | Typed tables, contract history, dashboard views, quality tables and the alert | dbt on Athena |

Python only moves data. Every rule (types, cleaning, history, checks) is SQL in dbt, in one
place. The same SQL runs on DuckDB (on a laptop and in CI) and on Athena (in production); the
few functions that differ live in [`dbt/macros/portabilidad.sql`](dbt/macros/portabilidad.sql).

## How changes are tracked

SECOP II has no single "history" table. The pipeline builds it from five public datasets:

| Dataset | Id | What it gives |
|---------|----|---------------|
| Contratos Electrónicos | [`jbjy-vk9h`](https://www.datos.gov.co/d/jbjy-vk9h) | The current state of each contract: value, end date, status, contractor. Read every day, so each day leaves a "photo". |
| Adiciones | [`cb9c-h8sn`](https://www.datos.gov.co/d/cb9c-h8sn) | Each change request, with its type and description, on the day it is registered. |
| Modificaciones | [`u8cx-r425`](https://www.datos.gov.co/d/u8cx-r425) | The value and end date after each approved change. Arrives one to two months late. |
| Suspensiones | [`u99c-7mfm`](https://www.datos.gov.co/d/u99c-7mfm) | Suspensions and restarts. |
| Procesos | [`p6dx-8zbt`](https://www.datos.gov.co/d/p6dx-8zbt) | The purchase process. Its base price stands in for the initial value when the signing photo is missing. |

The steps, in [`dbt/models/intermedio`](dbt/models/intermedio):

1. **States.** The daily photos and the approved modifications go on one timeline per contract.
   A new version starts only when something changes: value, end date, status or contractor.
2. **Events.** Change requests, modifications and suspensions become events. Each one gets
   flags from its source type and from words in its description ("PRÓRROGA", "ADICIÓN",
   "CESIÓN", ...). The word lists are in [`dbt/macros/reglas.sql`](dbt/macros/reglas.sql).
3. **Linking.** Each event is linked to the version it explains: by id when possible (a
   modification has the same id as its request), otherwise by time (the first new photo from
   15 minutes before to 7 days after the event).
4. **Values first.** When an event comes with values, "addition", "reduction" and "extension"
   are read from them (more money, less money, a later end date), not from the text.
5. **Result.** `contrato_versiones` has `valido_desde`, `valido_hasta` and `es_actual` for each
   version. `historial_cambios` has one row per change, with `tipo_cambio`, the values before
   and after, and the rule that gave the type (`regla`).

Change types: `adicion`, `reduccion`, `prorroga`, `reduccion_plazo`, `suspension`,
`reanudacion`, `cesion`, `terminacion_anticipada`, `terminacion` and `liquidacion`, joined with
`+` when one change does several things (`adicion+prorroga`). `firma` is the first version and
`otro` a change the rules could not classify.

### A real example

A service contract of a public hospital network in Bogotá, `CO1.PCCNTR.8861746`. The contractor
is a person, so the data shows `PERSONA NATURAL` and no name or document.

| Version | Valid from (Colombia time) | Value (COP) | End date | State taken from |
|--------:|----------------------------|------------:|----------|------------------|
| 1 | 2026-06-30 13:50 | 16,842,940 | 2026-07-31 | modification |
| 2 | 2026-07-30 17:21 | 19,405,085 | 2026-08-31 | modification |
| 3 | 2026-08-30 11:33 | 21,992,704 | 2026-09-30 | modification |
| 4 | 2026-09-30 18:35 | 27,127,188 | 2026-11-30 | modification |
| 5 | 2026-11-30 19:12 | 29,095,407 | 2026-12-23 | modification |
| 6 | 2026-12-23 23:46 | 30,293,453 | 2027-01-07 | daily photo |

All six changes are `adicion+prorroga`: one more month of work and more money, five times.
Version 6 is not in the modifications dataset yet. It comes from the daily photo of the
contract, linked to the change request registered on 2026-12-22, so the change shows the next
day instead of one or two months later.

### Numbers from a real run

A local run on 2026-12-26 (last 3 days of every dataset, plus the full change history of the
10,709 contracts that showed changes) took 132 seconds and gave:

| | |
|---|---:|
| Contracts | 17,475 |
| Events | 61,140 |
| Versions | 33,560 |
| Changes | 63,548 |
| Contracts in the 50 % alert | 1,777 |
| Records flagged by quality rules | 333 |

Most common change types: `adicion+prorroga` 22,650, `terminacion` 10,765, `otro` 9,133,
`prorroga` 3,657, `reanudacion` 3,639, `suspension` 3,614, `adicion` 2,442.

Where the values are known, they agree with the text rules: when the text says "addition",
the value went up in 99.5 % of the events (8,266 events); when it says "extension", the end
date moved later in 99.7 % (8,763 events).

## Data quality

- Types are cast with `TRY_CAST`: a bad value becomes empty instead of stopping the load, and
  a quality rule flags it.
- A missing sector becomes `SIN_SECTOR` and a missing modality `SIN_MODALIDAD`, as in the first
  version.
- [`dq_registros_marcados`](dbt/models/calidad/dq_registros_marcados.sql): one row per flagged
  record, with the rule, severity, reason and the value seen. Rules: values or dates that are
  not numbers or dates (CT01, CT03, CT08, EV02, MD01, MD02, SU02), values at zero or below
  (CT02), end before start (CT04), no sector (CT05), departments without a DANE code (CT06),
  records without a contract id (CT07, EV01, SU01), approved modifications without a value
  (MD03), and "addition" changes where the value did not go up (HI01).
- [`dq_nulos_por_dia`](dbt/models/calidad/dq_nulos_por_dia.sql): the share of empty values per
  dataset, column and day, to see when the source stops filling a column.
- dbt tests: 56 data tests (unique and not null keys, accepted values and ranges, versions
  without gaps, one current version per contract, no named persons, and a warning when a day
  has many changes the rules could not classify) and 3 unit tests for the history rules.

## The 50 % alert

Ley 80 de 1993, art. 40: additions to a contract may not go above 50 % of its initial value.
[`alerta_adiciones_50`](dbt/models/alertas/alerta_adiciones_50.sql) lists the contracts above
that line so a person can review them. It is a list to check, not a finding of wrongdoing:

- Contracts under a special regime (common in public hospitals and universities) may follow
  other rules. They get `prioridad = 'baja'` and a note.
- When the signing photo is not in the lake, the initial value is estimated from the base price
  of the process (`fuente_valor_inicial` says which one was used).
- The law counts in monthly minimum wages (SMMLV); the alert compares pesos.

In the run above, 1,709 of the 1,777 contracts were special regime.

## Privacy

- The API is asked only for an allowed list of columns ([`src/secop/config.py`](src/secop/config.py)):
  no bank accounts, and no data of legal representatives, supervisors or spending officers.
- A contractor who is a person (any document type other than NIT) becomes `PERSONA NATURAL`.
  The document is replaced by an HMAC-SHA256 hash with a secret key (`proveedor_hash`), so the
  same contractor can be followed across contracts without knowing who it is. The key lives in
  SSM Parameter Store, never in the code.
- ID numbers written inside descriptions are replaced by `[documento]` or `[número]`.
- These rules run before anything is written, so not even bronze has the original values.
- The dashboard shows no names of people and no free text.
- The test sample in `tests/fixtures` is real public data with the free text replaced by the
  change words it mentioned and contractor hashes replaced by codes
  ([`scripts/hacer_muestra.py`](scripts/hacer_muestra.py)).

## Run it locally

You need Python 3.11 or newer. No AWS account.

```bash
python -m venv .venv && source .venv/bin/activate
pip install -e ".[dev,dbt]"
```

On an Intel Mac, install pyarrow from a wheel first: `pip install --only-binary :all: "pyarrow>=17"`.

```bash
hoy=$(TZ=America/Bogota date +%F)
secop --fecha-corte "$hoy" extraer                          # last 3 days -> data/bronze, data/silver
secop --fecha-corte "$hoy" historia --desde-silver "$hoy"   # full history of contracts with changes
cd dbt && dbt deps
SECOP_DATA_DIR=../data SECOP_DUCKDB_PATH=../data/secop.duckdb dbt build
```

The result is `data/secop.duckdb`. For example:

```sql
select version, valido_desde, valor, fecha_fin, tipo_cambio
from secop_gold.contrato_versiones
where id_contrato = 'CO1.PCCNTR.8861746'
order by version;
```

Tests:

```bash
pytest          # unit tests and dbt build on the sample, about 15 seconds
pytest -m red   # checks the column lists against the real API
```

## Deploy on AWS

1. Build the two Lambda packages (needs [uv](https://docs.astral.sh/uv/); works from any OS):
   `./scripts/build_lambda.sh` writes `build/extraer.zip` (41 MB) and `build/dbt.zip` (24 MB).
2. Create the resources:

   ```bash
   cd infra
   cp terraform.tfvars.example terraform.tfvars
   terraform init
   terraform apply
   ```

   Terraform only creates new resources (bucket, databases, workgroup, functions, workflow).
   Nothing that exists today is changed or turned off.
3. Set the secrets once. The salt keys the contractor hash: keep it, because a new salt gives new
   hashes.

   ```bash
   aws ssm put-parameter --name /secop/sal --type SecureString --overwrite --value "$(openssl rand -hex 32)"
   aws ssm put-parameter --name /secop/socrata_token --type SecureString --overwrite --value "<app token>"
   ```

   The app token from datos.gov.co is optional; without it the API allows fewer requests.
4. Load the history since 2026-01-01 (one task per week of contracts and per month of events,
   then dbt):

   ```bash
   python ../scripts/backfill_entrada.py --desde 2026-01-01 > backfill.json
   aws stepfunctions start-execution --state-machine-arn "$(terraform output -raw flujo)" --input file://backfill.json
   ```

5. In Metabase, add an Athena connection with the workgroup `secop` and the database
   `secop_gold_v2`. The four views have the same names and columns as before. To replace the old
   views in place, set `base_gold = "secop_gold"` and `crear_base_gold = false`.

`terraform output siguientes_pasos` prints these commands with the right names.

## Costs

An estimate with us-east-1 list prices, without free tiers, from the sizes of the local run
(about 9.5 MB of silver per day):

| Service | Use | USD per month |
|---------|-----|--------------:|
| Lambda | 4 extraction calls (about 1 minute in total) and 1 dbt call (about 5 minutes) a day, 2 GB | 0.40 |
| Athena | dbt reads silver about 3 times per run: about 3 GB a day at first, about 13 GB a day after a year | 0.45 to 2 |
| S3 | bronze, silver and gold: about 5 GB after a year | 0.20 |
| CloudWatch | logs and 3 alarms | 0.35 |
| Step Functions, Scheduler, SNS, SSM, Glue | a few calls a day | under 0.05 |
| **Total** | | **about 1.50 to 3** |

Lambda, Step Functions and the alarms fit in the AWS free tier on accounts that have it. The
Metabase server on EC2 is not included; it was already running.

## Design decisions

- **Photos plus events.** No source is enough alone: photos show the state but not why,
  modifications have the values but come late, and change requests come on time but without
  values. Together, a change shows the next day, with values and a type.
- **Values before words.** The text rules are good, but values are better. Text decides only
  when there are no values.
- **Python lands, dbt transforms.** Python downloads and writes, nothing more. Every rule is SQL
  with tests, and the same SQL runs on DuckDB and Athena.
- **Silver as text.** The API returns text. Casting in dbt with `TRY_CAST` turns a bad value
  into a flagged record instead of a failed load.
- **Full rebuild.** The history is rebuilt from silver on every run. It is simple and always
  consistent, and cheap at this size.
- **Lambda instead of EC2.** Each dataset fits in one 15-minute Lambda call (contract pages have
  10,000 rows, about 40 MB). There is no server to start, patch or stop.
- **One Lambda call per dataset.** Datasets download in parallel, and a failure is retried for
  that dataset only.
- **Overlapping window.** Each run looks 3 days back, so a row that was late or missed is picked
  up by the next run. dbt removes the repeats.
- **Partition projection.** Glue knows the partitions from the date: no crawler, no
  `MSCK REPAIR`.
- **New resources next to the old ones.** Version 1 keeps running until you switch Metabase.

## Limitations

- **Late modifications.** `u8cx-r425` arrives one to two months late. Until then, changes come
  from photos and change requests.
- **Unclassified changes.** About 14 % of changes are `otro`. Most are change requests with no
  type and no description ("Sin Descripción"). A later photo can still link them to a version
  (up to 7 days after the event); the rest stay `otro`.
- **Time zones.** The event datasets use UTC and the contracts dataset uses Colombia time. The
  models convert everything to Colombia time (UTC−5, no daylight saving).
- **Pesos, not SMMLV.** The 50 % rule compares pesos. The law counts in monthly minimum wages,
  which can change the result for contracts that run over two years.
- **Who is a person.** Anything that is not a NIT is treated as a person. A person with a
  business has a NIT, and keeps the name the public portal shows.
- **History starts with the pipeline.** It is complete for what the pipeline has seen (the load
  since 2026-01-01 and the daily runs). Older changes of older contracts are only partly known.
- **Daily full scans.** Athena reads the whole history every day. When silver grows, raise
  `limite_gb_por_consulta` (10 GB per query) or make the largest models incremental.
- **Busy weeks.** A backfill task for a week in January can come close to the 15-minute Lambda
  limit. Use `--dias-contratos 3` if it does.

## Project layout

```text
src/secop/          Python: API client, extraction, privacy rules, Lambda handlers
dbt/                models (staging, intermedio, historial, gold, calidad, alertas), tests, macros
infra/              Terraform
scripts/            Lambda build, backfill input, test sample, Athena SQL check
tests/              pytest, and the masked public sample in tests/fixtures
.github/workflows/  CI
```

## Version 1

The first version loaded the contracts dataset on an EC2 instance started by Step Functions,
and served four views to a public Metabase dashboard. It is described in this article:
[Building a Serverless Data Lakehouse on AWS with Open Government Data](https://medium.com/@juancamilo110599/building-a-serverless-data-lakehouse-on-aws-with-open-government-data-3872355883e9).

![Version 1 architecture](./assets/Arquitectura.jpeg)

Dashboard of version 1, built on the four views that this version keeps:

![Spend map by department](./assets/MapaGasto.png)
![Spend ranking by department](./assets/RankingRegion.png)
![Contracts by sector](./assets/RankingSectores.png)
![Contracting modality](./assets/TortaModalidad.png)
![Top entities](./assets/RankingEntidades.png)

## Author

**Juan Camilo Pimienta Gómez**, data engineer.
[Medium](https://medium.com/@juancamilo110599) · [GitHub](https://github.com/juancamil-o) ·
[LinkedIn](https://www.linkedin.com/in/juan-camilo-pimienta-g/)
