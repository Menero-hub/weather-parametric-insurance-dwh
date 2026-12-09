# Parametric Weather Insurance Data Warehouse & Idempotent ETL Pipeline

An end-to-end **Kimball Star Schema Data Warehouse**, **5-layer Idempotent ETL pipeline**, and **Analytical Data Mart & BI Dashboard** built for parametric weather insurance payout automation, claims reconciliation, actuarial risk pricing, and data quality monitoring across Northern Vietnam.

> **Disclaimer:** Insurance contracts and payout rules are simulated based on a parametric weather insurance case study (PJICO scenario). Weather & administrative datasets are sourced from **Open-Meteo** (CC BY 4.0), **NASA POWER (MERRA-2)**, **AviationWeather.gov (AWC METAR)**, **Iowa Environmental Mesonet (IEM)**, and **provinces.open-api.vn** (Vietnam GSO v1/v2 administrative merger catalog).

---

## Key Engineering Highlights

- **Kimball Dimensional Modeling (Star Schema on SQL Server):**
  - **7 Dimensions:** `DimDate` (2020–2030 + VN holidays + 6 Role-Playing Views), `DimHour`, `DimLocation` (flat hierarchy + Haversine 50 km airport representativeness + combined **SCD Type 1 / 2 / 3** across the July 2025 Vietnam provincial merger), `DimSource`, `DimDataFlag` (Junk Dimension), `DimContract` (SCD Type 1 & 2 for coverage amendments), and `DimPayoutTier` (rule-driven payout engine).
  - **5 Fact Tables:** `FactWeatherHourly` & `FactWeatherDaily` (Periodic Snapshot), `FactPayoutEvent` (Accumulating Snapshot with 100% annual SumInsured cap), `FactMetarReport` (Transactional Fact), and `FactContractCoverage` (Factless Fact).
- **5-Layer Idempotent ETL Architecture (Pentaho PDI 9.x + T-SQL):**
  1. **File-level SHA-1 deduplication** via `etl.FileLog` (`UNIQUE (SourceCode, FileHash)`) with persistent staging (`inbox` / `processed` / `duplicate` / `error`).
  2. **Intra-batch deduplication** prioritizing minute `:00` over `:30` and latest `COR` (corrected METAR) reports.
  3. **Rule-aware Fact Upsert** + Unique Grain Indexes (NULL-safe `COALESCE` protection, late-arriving NASA POWER updates, Periodic channel protected from Historical overwrites).
  4. **Non-NULL Watermark + Lookback Windows** (`OM 72h`, `AWC 24h`, `NP 7d`).
  5. **Transactional Batch Recovery** (`etl.BatchLog` + `ROLLBACK` on mid-batch failure, verified via `TC01`–`TC11` and `CHECKSUM_AGG` fingerprint checks).
- **Performance Optimization & Analytical Data Marts:**
  - **Nonclustered Columnstore Index (`NCCI_FactWeatherHourly`)** + Filtered Unique Indexes (`WHERE IsCurrent = 1`).
  - **8 Access-Layer Views (`mart.vw_*`):** Window-function YTD payouts (`SUM() OVER`), SQL **Gaps-and-Islands** heatwave detection, Kimball **Drill-Across** annual statistics, 5-year monthly anomaly analysis, and ODS-like real-time weather monitoring.

---

## Tech Stack

`SQL Server Express (T-SQL)` · `Pentaho Data Integration (PDI 9.x)` · `Kimball Star Schema` · `Columnstore Index` · `PowerShell` · `REST APIs (JSON / XML / CSV / Excel)` · `Power BI / Excel PivotTable` · `HTML/SVG Interactive Dashboard`

---

## Repository Structure

```text
.
├─ N02/
│  ├─ 01_baocao.pdf            Full Architecture, Kimball Design Decisions, 50-Item DWH Matrix & Acceptance Tests (TC01–TC11)
│  ├─ 02_sql/                  DDL (DB, Dims, 5 Facts), Idempotent ETL Procedures, 8 Mart Views, Columnstore Indexes, Test Suite
│  ├─ 03_pentaho/              6 PDI Jobs (.kjb), 12 Transformations (.ktr), kettle.properties.sample, Task Scheduler scripts
│  ├─ 04_staging_mau/          Real & sample payloads from 5 APIs (OM, AWC, IEM, NP, GSO v1/v2) + locations.csv + contracts Excel
│  ├─ 05_dashboard/            Interactive BI Dashboard (HTML) + Power BI / Excel OLAP guide + verification screenshots
│  └─ 06_video_demo.mp4        Full HD 1080p End-to-End Demo Video (ETL x2, TC01/TC02/TC08, Dashboard & Bonus Facts)
├─ HUONG_DAN_THAO_TAC.md       Step-by-step Local Deployment & Operations Guide
└─ GIAI_THICH_CODE.md          Detailed Code & Algorithm Walkthrough
```

---

## Quick Verification (Idempotency Fingerprint)

Running the ETL pipeline twice back-to-back (`TC01`) and testing mid-batch transaction rollback (`TC08`) yields **0 duplicate grain keys** and an **identical `CHECKSUM_AGG` fingerprint** across runs (`RowsInserted = 0`, `RowsUpdated = 0` on re-run).
