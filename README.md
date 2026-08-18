# Supply Chain Analytics — Excel → PostgreSQL → Power BI

An end-to-end analytics pipeline that takes a supply chain KPI model built in Excel, migrates it into a normalised PostgreSQL star schema, and delivers it as an interactive Power BI dashboard.

The project demonstrates the full journey a real analytics workload takes: spreadsheet prototype → relational database → BI layer. Each stage exists for a reason, and the README explains why the work moved when it did.

**Tech stack:** Microsoft Excel · PostgreSQL 18 · pgAdmin / psql · VS Code (SQLTools) · Power BI Desktop · DAX


## **Dashboard Landing Page View:** ##
![alt text](image.png)
---

# Live files #

| File | Link |
|---|---|
| Excel KPI model | [Google Sheets](https://docs.google.com/spreadsheets/d/19O3WwPshcOnQ3ran4E5tj07d0NxZd_EF/edit?gid=1773514965#gid=1773514965) |
| Power BI dashboard (`.pbix`) | [Google Drive](https://drive.google.com/file/d/1gmgBbUraajQDORr7Cj3FoHeQ_qVmvtil/view?usp=sharing) |

The `.pbix` is also committed to this repository, along with every `.sql` script and the source CSVs.

---

## Architecture

```
                    ┌──────────────────────────┐
                    │  EXCEL                   │
                    │  Raw Data (360 rows)     │
                    │  9 KPI formulas          │
                    │  Per-SKU summary block   │
                    └───────────┬──────────────┘
                                │  export 4 CSVs
                                ▼
    ┌───────────────────────────────────────────────────────┐
    │  POSTGRESQL — star schema                             │
    │                                                       │
    │   dim_sku ──┬── fact_2024 ─┐                          │
    │             ├── fact_2025 ─┼──► view_fact_all         │
    │             └── fact_2026 ─┘         │                │
    │                                      ▼                │
    │        12 analytical views + 1 scalar function        │
    └───────────────────────────┬───────────────────────────┘
                                │  Npgsql connector (Import mode)
                                ▼
                    ┌──────────────────────────┐
                    │  POWER BI                │
                    │  8 pages · 13 DAX        │
                    │  measures · drill-through│
                    └──────────────────────────┘
```

---

## Repository structure

```
├── Create_Dashboard_Table.SQL          # dim_sku DDL
├── dim_sku_Dataset.sql                 # dim_sku inspection queries
├── Jobs_Dataset_2024/25/26.sql         # fact table inspection queries
├── One_continous_View.sql              # view_fact_all — 3-year union
├── dim_year.sql                        # view_dim_year — year dimension
├── Safety_stock_calc.sql               # safety stock + reorder point
├── Stockout_Risk_Flag.sql              # monthly risk flag
├── Inventory_health.sql                # fill rate vs turnover quadrant
├── ABC_Pareto_Analysis.sql             # 80/15/5 cost classification
├── Seasonality_Indexx.sql              # monthly demand index
├── Supplier_reliability_scorecard.sql  # on-time % + quartile ranking
├── Anomaly_detection.sql               # >2σ demand outliers
├── Forecast_Bias.sql                   # running forecast error
├── YoY_Growth_Forecast.sql             # year-over-year growth
├── What_if_Table.sql                   # calc_reorder_point() function
├── Reorder_point_what_if_scenarios.sql # 300-row scenario grid
├── Sku_Overview.sql                    # consolidated SKU summary
├── All_public_and_View_tables.sql      # schema introspection
├── power BI Supply Chain Dashboard.pbix
└── output/
    ├── Supply_Chain_KPI_Dashboard.xlsx
    ├── dim_sku.csv
    └── fact_2024.csv / fact_2025.csv / fact_2026.csv
```

---

# Part 1 — The Excel Model

## Purpose

The Excel workbook is the origin of the project. It establishes the KPI definitions, generates the dataset, and proves the calculations before any of them are rewritten in SQL. Everything downstream is a translation of what this file defines.

## Dataset design

The dataset is **synthetic** — generated for this project rather than sourced from a real company — but constructed to behave like real supply chain data rather than random noise.

**Shape:** 360 rows = **10 SKUs × 36 months** (Jan 2024 – Dec 2026)

| SKU | Product | Category | ABC class |
|---|---|---|---|
| SKU-101 | Bluetooth Speaker | Electronics | A |
| SKU-102 | Winter Jacket | Apparel | B |
| SKU-103 | Organic Coffee Beans (1kg) | Food & Beverage | A |
| SKU-104 | Ergonomic Office Chair | Furniture | C |
| SKU-105 | Brake Pad Set | Automotive Parts | B |
| SKU-106 | Pain Relief Tablets (100ct) | Pharmaceuticals | A |
| SKU-107 | Building Block Set | Toys | B |
| SKU-108 | Printer Paper Ream | Office Supplies | C |
| SKU-109 | Cement Bag 50kg | Building Materials | C |
| SKU-110 | USB-C Charging Cable | Consumer Electronics Acc. | B |

**Realism built into the generation:**

- **Seasonality per SKU** — holiday peaks (electronics, toys), winter peaks (jackets, pharmaceuticals), back-to-school (office supplies), summer (building materials), and steady patterns (furniture, automotive)
- **A 3% annual growth trend** layered over the seasonal curve
- **Per-SKU supplier profiles** — each product carries its own base lead time (7–45 days) with month-to-month jitter, reflecting that lead time is a supplier attribute, not a random variable
- **ABC service-level classes** — A-class SKUs use Z = 2.33 (99% service level), B-class Z = 1.65 (95%), C-class Z = 1.28 (90%)
- **Stockout propensity tied to class** — A-class items are protected harder, so they stock out less

## Workbook sheets

| Sheet | Contents |
|---|---|
| **Intro** | Formula reference — all 9 KPIs with definitions and what each measures |
| **Raw Data** | The 360-row input table, 18 columns |
| **The KPI Dashboard** | Per-row KPI calculations + a per-product 3-year summary block |
| **dim_sku / Fact_2024 / Fact_2025 / Fact_2026** | Export-shaped sheets, saved out as the four CSVs loaded into PostgreSQL |

## KPI formulas implemented

| Metric | Formula |
|---|---|
| Demand Forecast | `AVERAGE(actual demand range)` |
| Safety Stock | `Z × (STDEV(monthly demand) / √30) × √(lead time)` |
| Reorder Point | `(avg daily demand × lead time) + safety stock` |
| Inventory Turnover | `COGS / average inventory` |
| Stockout Rate | `(stockouts / total demand) × 100` |
| Fill Rate | `(demand fulfilled / total demand) × 100` |
| Days of Inventory | `(average inventory / COGS) × 365` |
| Forecast Accuracy | `1 − (ABS(forecast − actual) / actual)` |
| On-Time Delivery | `(on-time deliveries / total deliveries) × 100` |

## Two design decisions worth explaining

**1. The unit-mismatch fix.** The first version of the model multiplied *monthly* demand by lead time in *days*, which inflated reorder points to absurd levels — SKU-101 came out at 16,441 units against an average inventory of 705, more than a full year of demand. The classic formula assumes demand and lead time share a time unit. The fix was to add an explicit **Daily Demand** column (`monthly demand ÷ 30`) and drive the reorder point from that, which brought SKU-101 to a realistic 810 units.

**2. Why `√30` and not `÷30` for the standard deviation.** Converting a *mean* from monthly to daily divides by 30. Converting a *standard deviation* divides by **√30**, because variance accumulates linearly over time while standard deviation grows with the square root of the period. Taking `STDEV(Daily Demand)` directly would understate demand volatility by a factor of 5.48 and produce dangerously thin safety stock. This distinction carries through into the SQL layer unchanged.

---

# Part 2 — The PostgreSQL Layer

## Why move to SQL at all

The Excel model works, but its KPI logic lives in roughly 360 hand-copied array formulas. That approach doesn't scale past a few hundred rows, can't be version-controlled meaningfully, and can't be consumed by anything other than Excel.

Rewriting the same logic as SQL views gives one definition per metric, applied to any number of rows, readable by any tool that speaks SQL — and the Power BI layer then consumes clean, pre-aggregated results rather than re-implementing the maths in DAX.

## Schema

A **star schema**: one dimension table, three yearly fact tables joined on `sku`.

```sql
CREATE TABLE dim_sku (
    SKU          TEXT PRIMARY KEY,
    Product_Name VARCHAR NOT NULL,
    Category     TEXT NOT NULL
);
```

Each fact table holds 120 rows (10 SKUs × 12 months) with 16 columns: `full_date`, `month`, `year`, `sku`, `actual_demand`, `daily_demand`, `forecast_demand`, `lead_time_days`, `z_score`, `cogs`, `average_inventory`, `number_of_stockouts`, `total_demand`, `demand_fulfilled`, `on_time_delivery`, `total_deliveries`.

Splitting by year rather than using one table was a deliberate exercise in modelling a partitioned fact structure and then reunifying it — which is what `view_fact_all` does.

## Loading the data

CSVs were loaded via `psql`'s `\copy`, which streams from the client machine and avoids the server-side file permissions that plain `COPY` requires:

```sql
\copy public.fact_2024(full_date, month, year, sku, actual_demand, daily_demand,
    forecast_demand, lead_time_days, z_score, cogs, average_inventory,
    number_of_stockouts, total_demand, demand_fulfilled, on_time_delivery,
    total_deliveries)
FROM 'fact_2024.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',');
```

**Load issues encountered and resolved**, since they're the realistic part of any migration:

- **Thousands separators** — Excel exported COGS as `"34,447.79"`. PostgreSQL's `numeric` type rejects embedded commas; fixed by disabling the 1000-separator format before re-exporting.
- **Column order mismatch** — `\copy` maps CSV columns to table columns by *position*, not by header name. The explicit column list above is what guarantees the mapping.
- **Type mismatch** — `daily_demand` was initially declared `INTEGER` and rejected decimal values; changed to `NUMERIC(10,2)`.
- **A `NOT NULL` column with no source data** — an `on_time_delivery_percentage` column existed in the table but not in the CSV. Dropped, since the percentage is derivable from `on_time_delivery / total_deliveries` and storing it would create a second source of truth.

## The views

| View | Grain | What it computes |
|---|---|---|
| `view_fact_all` | SKU × month | `UNION ALL` of the three yearly fact tables — the single source every other view reads from |
| `view_dim_year` | year | Distinct years, extracted from `full_date`; a shared dimension so a Year slicer can filter multiple views |
| `view_safety_stock_per_sku` | SKU | Safety stock and reorder point per SKU, from full 3-year history |
| `view_stockout_risk` | SKU × month | Flags each month `'At Risk'` / `'All Good'` by comparing inventory against reorder point |
| `view_inventory_condition` | SKU × year | Fill rate vs inventory turnover, classified into four quadrants against a fixed median benchmark |
| `view_abc_pareto_analysis` | SKU | Running cumulative COGS share → A / B / C classification |
| `view_seasonality_index` | SKU × month-number | Each month's demand ÷ that SKU's overall average |
| `view_supplier_reliability_index` | SKU | On-time %, stockout %, and an `NTILE(4)` reliability quartile |
| `view_demand_anomaly` | sparse | Months where demand deviates more than 2σ from that SKU's own mean |
| `view_forecast_error` | SKU × month | Signed forecast error plus a running average bias |
| `view_yoy_growth_forecast` | SKU × year | `LAG()`-based year-over-year demand growth |
| `reorder_point_scenarios` | SKU × lead time × Z | 300-row what-if grid built by calling the scalar function |
| `view_sku_dashboard_summary` | SKU | Consolidated per-SKU summary joining safety stock, reliability, and health metrics |

### SQL techniques used

- **Window functions** — `SUM() OVER (ORDER BY ...)` for the Pareto running total, `LAG()` for year-over-year, `NTILE(4)` for reliability quartiles, and a framed `AVG() OVER (... ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)` for the running forecast bias
- **CTEs** — every multi-stage view is structured as named CTEs rather than nested subqueries
- **`PERCENTILE_CONT`** — median benchmarks for the inventory quadrant
- **`CROSS JOIN` against `VALUES`** — generating the scenario grid without a helper table
- **`NULLIF`** — guarding every division against a zero denominator

### The what-if function

```sql
CREATE OR REPLACE FUNCTION calc_reorder_point(p_sku TEXT, p_lead_time INT, p_z NUMERIC)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$
    SELECT ROUND(
        ((AVG(daily_demand) * p_lead_time)
         + p_z * (STDDEV_SAMP(actual_demand) / SQRT(30)) * SQRT(p_lead_time))::numeric
    , 2)
    FROM view_fact_all
    WHERE sku = p_sku;
$$;
```

Written in plain `LANGUAGE sql` rather than `plpgsql` — the logic is a single query with no branching or variables, so the procedural wrapper would add nothing, and plain SQL lets the planner inline the call. `STABLE` tells the planner the result is consistent within a statement, which matters when the function is invoked 300 times to build the scenario grid.

`reorder_point_scenarios` then cross-joins 10 SKUs × 10 lead times (7–45 days) × 3 service levels, calling the function once per row. Because it's a regular view rather than materialised, the scenarios recalculate automatically whenever the underlying demand data changes.

---

> ### ⚠️ Known issue — safety stock formula
>
> `view_safety_stock_per_sku` computes the lead-time term as **`AVG(SQRT(lead_time_days))`**, where the standard formula calls for **`SQRT(AVG(lead_time_days))`**.
>
> These are not equivalent. Because the square root is a concave function, `AVG(SQRT(x)) ≤ SQRT(AVG(x))`, so **safety stock and reorder point are slightly understated** in this view.
>
> **Impact on this dataset is negligible** — the gap scales with lead-time variance, and lead times here jitter only ±2–3 days around each SKU's base. For a SKU with lead times of 11–14 days the two expressions give 3.532 versus 3.536, a difference of roughly **0.1%**. No conclusion on the dashboard changes.
>
> **The more relevant consequence is inconsistency between code paths.** The `calc_reorder_point()` function takes lead time as a scalar parameter and uses `SQRT(p_lead_time)` correctly. So the view-driven figures (Inventory Health page) and the function-driven figures (What-If page) are computed by marginally different maths and will not reconcile exactly at the same lead time.
>
> *Not yet corrected — documented here rather than silently fixed. The one-line change is `AVG(SQRT(lead_time_days))` → `SQRT(AVG(lead_time_days))` on both the safety stock and reorder point expressions, after which `view_stockout_risk` and `view_sku_dashboard_summary` must be rebuilt since both depend on this view.*
>
> Separately: `STDDEV_SAMP(actual_demand / SQRT(30))` on the same line **is** mathematically identical to `STDDEV_SAMP(actual_demand) / SQRT(30)` — dividing every input by a constant divides the standard deviation by that same constant. Unconventional placement, correct result.

---

# Part 3 — The Power BI Dashboard

## Connection

Power BI Desktop connects directly to PostgreSQL via the built-in **Npgsql** provider — **Get Data → PostgreSQL database**, server `localhost:5432`, database `Supply_Chain_Dashboard`, **Import** mode.

Import rather than DirectQuery: the whole model is under 800 rows, so importing gives faster visual interaction and puts no load on the database while someone explores the report.

The report connects to **views, not base tables**. All business logic stays in SQL where it is version-controlled and auditable; Power BI handles presentation and interaction only.

## Data model

`dim_sku` is the central dimension, related one-to-many on `sku` to every analytical view. A `DateTable` generated in DAX provides the time dimension:

```dax
DateTable =
ADDCOLUMNS(
    CALENDAR(DATE(2024,1,1), DATE(2026,12,31)),
    "Year", YEAR([Date]),
    "Month Number", MONTH([Date]),
    "Month Name", FORMAT([Date], "MMM"),
    "Month-Year", FORMAT([Date], "MMM YYYY")
)
```

### A modelling constraint worth documenting

Only four views carry a real date column (`view_fact_all`, `view_stockout_risk`, `view_demand_anomaly`, `view_forecast_error`), so only those can join to `DateTable`.

`view_inventory_condition` and `view_yoy_growth_forecast` are year-grain; `view_seasonality_index` is month-number-grain; the remaining SKU-level views have no time dimension at all by design — a SKU's ABC class or reliability quartile is a three-year figure, not a monthly one.

The consequence: **a date slicer cannot filter every visual**, and placing one next to a year-grain visual would appear to filter it while doing nothing. Pages are therefore built with the correct slicer for their grain — date slicers on date-grain pages, `view_dim_year` slicers on year-grain pages, and no time slicer at all on pages built from SKU-level views.

## DAX measures

Thirteen measures, kept in a dedicated `_Measures` table:

```dax
Total Demand        = SUM(view_fact_all[actual_demand])
Total Forecast      = SUM(view_fact_all[forecast_demand])
Total COGS          = SUM(view_fact_all[cogs])
Fill Rate %         = DIVIDE(SUM(view_fact_all[demand_fulfilled]), SUM(view_fact_all[total_demand])) * 100
Stockout Rate %     = DIVIDE(SUM(view_fact_all[number_of_stockouts]), SUM(view_fact_all[total_demand])) * 100
On-Time Delivery %  = DIVIDE(SUM(view_fact_all[on_time_delivery]), SUM(view_fact_all[total_deliveries])) * 100
Inventory Turnover  = DIVIDE(AVERAGE(view_fact_all[cogs]), AVERAGE(view_fact_all[average_inventory]))
Days of Inventory   = DIVIDE(AVERAGE(view_fact_all[average_inventory]), AVERAGE(view_fact_all[cogs])) * 365
Forecast Accuracy % = 100 - AVERAGEX(view_fact_all,
                        DIVIDE(ABS(view_fact_all[forecast_demand] - view_fact_all[actual_demand]),
                               view_fact_all[actual_demand]) * 100)
Forecast Bias       = AVERAGEX(view_fact_all, view_fact_all[forecast_demand] - view_fact_all[actual_demand])
At-Risk Months      = CALCULATE(COUNTROWS(view_stockout_risk), view_stockout_risk[stockout_flag] = "At Risk")
At-Risk SKUs        = CALCULATE(DISTINCTCOUNT(view_stockout_risk[sku]), view_stockout_risk[stockout_flag] = "At Risk")
At-Risk %           = DIVIDE([At-Risk Months], COUNTROWS(view_stockout_risk)) * 100
```

**Why `Forecast Accuracy %` uses `AVERAGEX` and not a simple `AVERAGE`:** the absolute value must be applied **per row, before averaging**. Averaging forecast and actual first would let a +10% month and a −10% month cancel to zero and report 100% accuracy for a forecast that missed every single month. `AVERAGEX` iterates row by row, takes the absolute error each time, then averages — the standard MAPE calculation, matching the Excel model.

`Forecast Bias` deliberately omits the absolute value, because *direction* is the point: consistently positive means chronic over-forecasting, negative means under-forecasting.

## Dashboard pages

| # | Page | Built on | Purpose |
|---|---|---|---|
| 1 | **SC Control Page** | `dim_sku`, `view_dim_year`, `view_fact_all`, `reorder_point_scenarios`, `view_abc_pareto_analysis` | Landing page — central filter panel, page navigation, and drill-through launch point |
| 2 | **Executive Overview** | `view_fact_all`, `view_stockout_risk` | KPI cards, actual-vs-forecast trend, worst-performing SKUs, category treemap |
| 3 | **Demand & Forecast** | `view_seasonality_index`, `view_forecast_error`, `view_demand_anomaly`, `view_yoy_growth_forecast` | Forecast accuracy by SKU, seasonality heatmap, running bias, YoY growth, anomaly table |
| 4 | **Inventory Health** | `view_inventory_condition`, `view_safety_stock_per_sku` | Quadrant scatter with median divider lines, reorder point vs actual inventory, risk timeline |
| 5 | **Supplier Reliability** | `view_supplier_reliability_index` | On-time delivery vs SLA target, quartile breakdown, reliability scorecard |
| 6 | **ABC/Pareto** | `view_abc_pareto_analysis` | Pareto chart with 80% threshold, class summary, COGS treemap |
| 7 | **What If** | `reorder_point_scenarios` | Lead time × service level slicers driving reorder point across all SKUs |
| 8 | **Sku Detail** *(hidden)* | `view_fact_all`, `view_stockout_risk`, `view_safety_stock_per_sku` | Drill-through target — per-SKU KPIs, demand history, inventory vs reorder point, monthly table |

### The SC Control Page

The report opens on a dedicated control page rather than dropping the user straight into charts. It carries no analysis of its own — its job is to set state for everything else.

**A single filter panel.** Date range, category, product type, SKU, and year slicers live here and are **synced across the report**, so a user sets their filters once and every page respects them. The slicers are visible only on this page, which avoids the common failure mode where the same filter appears on six pages and nobody knows which one is authoritative.

Sync scope is deliberately not uniform. The date slicer syncs only to pages built on date-grain views; the year slicer syncs to the year-grain pages via `view_dim_year`. Pages built purely on SKU-level views receive neither, because a time slicer there would appear active while filtering nothing.

**Bookmark controls.** *Apply all slicers* and *DELETE all slicers* buttons let a user reset the entire report to its default state in one click — useful after exploring, and something a viewer would otherwise have to do slicer by slicer.

**Navigation.** A page navigator across the top gives one-click access to every visible page. The hidden `Sku Detail` page is automatically excluded.

**Drill-through launch point.** A horizontal bar chart of total demand by product doubles as the entry point to `Sku Detail` — right-clicking any product opens its detail page. Four labelled drill-through buttons (SKU, ABC/Pareto, Lead Time, Z-Score) make the available paths explicit, since drill-through is a feature most viewers never discover on their own.

**Supporting context.** Three donut charts summarise the dimensions a user is filtering by — service level distribution (90% / 95% / 99%), lead time spread, and ABC class mix — so the filter panel shows what the portfolio actually contains rather than presenting empty dropdowns.

### Notable visuals

**The inventory quadrant scatter (Inventory Health)** plots fill rate against inventory turnover, with divider lines bound to the `benchmark_fill_rate` and `benchmark_inventory_turnover` columns rather than hardcoded values — so the boundaries stay correct if the data changes. The four regions carry distinct operational meanings: Healthy, Overstocked, Understocked, and At Risk. Because the benchmark is computed **once across all three years** rather than per year, genuine year-over-year movement is visible; a per-year median would hold half the portfolio above the line by construction and hide any real improvement.

**The Pareto chart (ABC/Pareto)** is the one intentional dual-axis visual in the report — columns showing COGS per SKU against a line showing cumulative percentage. This is a recognised standard form where the line is a cumulative measure of the same quantity the bars show, so the second axis carries meaning rather than inviting a false comparison. Everywhere else the report avoids dual axes.

**The 80% threshold line** is implemented as a constant DAX measure plotted as a second line series, because Power BI's built-in reference line only targets the primary axis on a combo chart.

**Drill-through** is configured on `dim_sku[product_name]` with *Keep all filters* enabled, so date and category context carries through from whichever page the user came from. Right-clicking any product on any page opens the hidden `Sku Detail` page filtered to that item.

## Design system

The report uses a custom theme built on a **red and maroon palette** — a deep maroon canvas, salmon card surfaces, and red accents — applied consistently across all eight pages so no visual carries ad-hoc colours.

Beyond colour, two structural rules were held throughout:

**Sequential encoding for ordered categories.** Where a dimension is ranked rather than merely different — ABC class, reliability quartile — colour runs light-to-dark within one hue so the shading reinforces the ordering. Arbitrary unrelated hues would imply the categories are unordered.

**No dual-axis charts, with one deliberate exception.** Two y-scales on a single plot is the most consistently misread form in business reporting, because the crossing point of the two series is an artifact of the scales rather than the data. The Pareto chart on the ABC/Pareto page is the sole exception, and it qualifies because the line is a *cumulative measure of the same quantity* the bars show — the second axis carries real meaning rather than inviting a false comparison.

Conditional formatting on KPI cards and scorecard tables uses green / amber / red against defined thresholds, so status is legible at a glance without reading the number.

---

## Known limitations

- **The dataset is synthetic.** It is generated with a fixed random seed and designed to exhibit realistic seasonality, growth, and supplier variability — but it is not real company data, and findings drawn from it describe the generator, not a business.
- **Forecast bias is near zero by construction.** Forecasts were generated as actual demand ± up to 15% random error with no systematic direction, so the Demand &amp; Forecast bias chart correctly shows all SKUs converging toward zero. The visual would surface real bias immediately; there simply is none in this data to find.
- **Forecast accuracy clusters narrowly** (91.8–94.6%) for the same reason — every SKU received an identical error distribution. Real data would show far wider spread, and that spread is normally the interesting part of the chart.
- **The safety stock formula deviation** documented in Part 2.
- **`What_if_Table.sql` defines two functionally identical functions**, `calc_reorder_point()` and `reorder_point()`. Only the former is used; the latter is redundant and could be dropped.

---

## What this project demonstrates

**Data modelling** — star schema design, dimension and fact separation, deliberate handling of grain mismatches across a dozen views.

**SQL** — window functions, CTEs, percentiles, scalar functions, cross-join scenario generation, and defensive division.

**Analytical reasoning** — the unit-mismatch bug and the `√30` versus `÷30` distinction were both caught by sanity-checking outputs against physical plausibility rather than by trusting a formula that ran without error. A reorder point of 16,441 against 705 units of stock is a number that *evaluates* fine and is *obviously* wrong.

**BI development** — DAX measure design, relationship modelling, drill-through, conditional formatting, and a deliberate visual design system.

**Engineering discipline** — logic lives in one place per metric, business rules stay in the database rather than being duplicated in DAX, and known imperfections are documented rather than hidden.

---

*Built by Mohammed Sayem.*
