# Supply Chain Dashboard — Power BI Build Guide

Six pages, built on your PostgreSQL views. Every visual below lists the exact fields to drop into each well.

**Your fact columns:** `full_date, month, year, sku, actual_demand, daily_demand, forecast_demand, lead_time_days, z_score, cogs, average_inventory, number_of_stockouts, total_demand, demand_fulfilled, on_time_delivery, total_deliveries`

---

## Step A — Wrap the missing queries as views

Steps 8, 10, 11, 12 in the SQL script were written as one-off `SELECT` statements. Power BI can only import **views and tables**, so run these in psql first. (Skip any you already wrapped yourself.)

```sql
-- Step 8: ABC / Pareto classification
CREATE VIEW view_abc_classification AS
WITH sku_cogs AS (
    SELECT sku, SUM(cogs) AS total_cogs FROM view_fact_all GROUP BY sku
),
ranked AS (
    SELECT sku, total_cogs,
           SUM(total_cogs) OVER (ORDER BY total_cogs DESC) AS running_total,
           SUM(total_cogs) OVER () AS grand_total
    FROM sku_cogs
)
SELECT sku, total_cogs,
       ROUND(running_total / grand_total * 100, 2) AS cumulative_pct,
       CASE WHEN running_total / grand_total <= 0.80 THEN 'A'
            WHEN running_total / grand_total <= 0.95 THEN 'B'
            ELSE 'C' END AS abc_class
FROM ranked;

-- Step 10: Seasonality index
CREATE VIEW view_seasonality AS
WITH monthly_avg AS (
    SELECT sku, EXTRACT(MONTH FROM full_date) AS month_num,
           AVG(actual_demand) AS avg_month_demand
    FROM view_fact_all GROUP BY sku, EXTRACT(MONTH FROM full_date)
),
overall_avg AS (
    SELECT sku, AVG(actual_demand) AS avg_overall_demand
    FROM view_fact_all GROUP BY sku
)
SELECT m.sku, m.month_num,
       ROUND((m.avg_month_demand / o.avg_overall_demand)::numeric, 2) AS seasonality_index
FROM monthly_avg m JOIN overall_avg o ON o.sku = m.sku;

-- Step 11: Supplier reliability scorecard
CREATE VIEW view_supplier_reliability AS
WITH reliability AS (
    SELECT sku,
           (SUM(on_time_delivery)::numeric / NULLIF(SUM(total_deliveries),0)) * 100 AS on_time_pct,
           (SUM(number_of_stockouts)::numeric / NULLIF(SUM(total_demand),0)) * 100 AS stockout_pct
    FROM view_fact_all GROUP BY sku
)
SELECT sku, ROUND(on_time_pct,2) AS on_time_pct, ROUND(stockout_pct,2) AS stockout_pct,
       NTILE(4) OVER (ORDER BY on_time_pct DESC, stockout_pct ASC) AS reliability_quartile
FROM reliability;

-- Step 12: Demand anomalies
CREATE VIEW view_demand_anomalies AS
WITH sku_stats AS (
    SELECT sku, AVG(actual_demand) AS mean_demand,
           STDDEV_SAMP(actual_demand) AS sd_demand
    FROM view_fact_all GROUP BY sku
)
SELECT f.sku, f.full_date, f.actual_demand,
       ROUND(s.mean_demand,1) AS sku_mean_demand,
       ROUND(((f.actual_demand - s.mean_demand) / NULLIF(s.sd_demand,0))::numeric, 2) AS z_deviation
FROM view_fact_all f JOIN sku_stats s ON s.sku = f.sku
WHERE ABS((f.actual_demand - s.mean_demand) / NULLIF(s.sd_demand,0)) > 2;

-- Step 9 (you skipped): Inventory health quadrant
CREATE VIEW view_inventory_quadrant AS
WITH sku_metrics AS (
    SELECT sku,
           (SUM(demand_fulfilled)::numeric / NULLIF(SUM(total_demand),0)) * 100 AS fill_rate,
           AVG(cogs) / NULLIF(AVG(average_inventory),0) AS inventory_turnover
    FROM view_fact_all GROUP BY sku
),
medians AS (
    SELECT PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY fill_rate) AS med_fill,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY inventory_turnover) AS med_turnover
    FROM sku_metrics
)
SELECT m.sku, ROUND(m.fill_rate::numeric,2) AS fill_rate,
       ROUND(m.inventory_turnover::numeric,2) AS inventory_turnover,
       CASE
         WHEN m.fill_rate >= med.med_fill AND m.inventory_turnover >= med.med_turnover THEN 'Healthy'
         WHEN m.fill_rate <  med.med_fill AND m.inventory_turnover >= med.med_turnover THEN 'Understocked'
         WHEN m.fill_rate >= med.med_fill AND m.inventory_turnover <  med.med_turnover THEN 'Overstocked'
         ELSE 'At Risk' END AS quadrant
FROM sku_metrics m CROSS JOIN medians med;

-- Step 7 (you skipped): YoY growth + forecast bias
CREATE VIEW view_yoy_growth AS
WITH yearly AS (
    SELECT sku, year, SUM(actual_demand) AS yearly_demand, SUM(cogs) AS yearly_cogs
    FROM view_fact_all GROUP BY sku, year
)
SELECT sku, year, yearly_demand, yearly_cogs,
       LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year) AS prev_year_demand,
       ROUND((yearly_demand - LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year))::numeric
             / NULLIF(LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year),0) * 100, 2) AS yoy_growth_pct
FROM yearly;
```

Then in Power BI: **Home → Transform data → Refresh Preview**, or re-run Get Data and tick the new views.

---

## Step B — Create the DAX measures

Your views give SKU-level aggregates, but KPI cards need totals that respond to slicers. Create these once (**Modeling → New measure**) and reuse them everywhere.

```dax
Fill Rate % = DIVIDE(SUM(view_fact_all[demand_fulfilled]), SUM(view_fact_all[total_demand])) * 100

Stockout Rate % = DIVIDE(SUM(view_fact_all[number_of_stockouts]), SUM(view_fact_all[total_demand])) * 100

On-Time Delivery % = DIVIDE(SUM(view_fact_all[on_time_delivery]), SUM(view_fact_all[total_deliveries])) * 100

Inventory Turnover = DIVIDE(AVERAGE(view_fact_all[cogs]), AVERAGE(view_fact_all[average_inventory]))

Days of Inventory = DIVIDE(AVERAGE(view_fact_all[average_inventory]), AVERAGE(view_fact_all[cogs])) * 365

Total Demand = SUM(view_fact_all[actual_demand])

Total COGS = SUM(view_fact_all[cogs])

Forecast Accuracy % =
100 - AVERAGEX(
    view_fact_all,
    DIVIDE(ABS(view_fact_all[forecast_demand] - view_fact_all[actual_demand]), view_fact_all[actual_demand]) * 100
)

Forecast Bias = AVERAGEX(view_fact_all, view_fact_all[forecast_demand] - view_fact_all[actual_demand])

At-Risk SKU Count = CALCULATE(DISTINCTCOUNT(view_stockout_risk[sku]), view_stockout_risk[stockout_flag] = "At Risk")
```

Set formatting on each: percentages to 1 decimal, turnover to `0.00`, counts to whole numbers.

---

## Palette

Set these once under **View → Themes → Customize current theme** so every visual inherits them.

| Role | Hex | Use for |
|---|---|---|
| Series 1 (blue) | `#2a78d6` | Primary measure — actual demand, main bars |
| Series 2 (orange) | `#eb6834` | Comparison measure — forecast, prior year |
| Series 3 (aqua) | `#1baf7a` | Third series only |
| Good | `#0ca30c` | On-target status |
| Warning | `#fab219` | Watch-list status |
| Critical | `#d03b3b` | At-risk, stockout, breach |
| Primary ink | `#0b0b0b` | Titles, values |
| Muted | `#898781` | Axis labels, gridlines |
| Surface | `#fcfcfb` | Page background |

Two rules that keep it looking professional: **status colors are reserved** — never use red or green as "just another series color," or a viewer reads alarm where none exists. And **never build a dual-axis chart** (two y-scales on one plot) — it's the single most misread chart type. Two measures of different scale get two charts.

---

# PAGE 1 — Executive Overview

The page a manager opens first. Answers "is anything wrong right now?" in under five seconds.

### Visual 1: KPI card row (5 cards, across the top)

Use **Card** visuals, each ~200×120px, in one row.

| Card | Field | Conditional format |
|---|---|---|
| Fill Rate | `[Fill Rate %]` | Green ≥ 95, yellow 90–95, red < 90 |
| Stockout Rate | `[Stockout Rate %]` | Green ≤ 2, yellow 2–5, red > 5 |
| On-Time Delivery | `[On-Time Delivery %]` | Green ≥ 95, yellow 90–95, red < 90 |
| Inventory Turnover | `[Inventory Turnover]` | None — context-dependent |
| Days of Inventory | `[Days of Inventory]` | None |

Apply conditional colors via **Format → Callout value → fx → Rules**. Turn the category label on so each number is identified.

### Visual 2: Demand trend — Actual vs Forecast

**Line chart**
- **X-axis:** `DateTable[Date]` (set to *Continuous*, not Categorical)
- **Y-axis:** `[Total Demand]` and `SUM(view_fact_all[forecast_demand])`
- **Colors:** Actual = blue `#2a78d6` (solid), Forecast = orange `#eb6834` (dashed, via Format → Lines → Line style)
- **Size:** wide — spans about half the page width

Dashing the forecast line is the convention for "projected/estimated," and it separates the two series even in grayscale printing.

### Visual 3: At-risk SKUs

**Clustered bar chart** (horizontal — product names are long)
- **Y-axis:** `dim_sku[product_name]`
- **X-axis:** `[Stockout Rate %]`
- **Sort:** descending by stockout rate
- **Filter:** Top N = 5 (Filters pane → Top N → By value `[Stockout Rate %]`)
- **Color:** critical `#d03b3b`
- **Data labels:** on

### Visual 4: Demand by category

**Treemap**
- **Category:** `dim_sku[category]`
- **Values:** `[Total Demand]`

Treemap over pie: it handles 10 categories legibly, where a pie becomes unreadable past about five slices.

### Visual 5: Slicer panel (left rail, ~180px wide)

- Slicer 1: `DateTable[Date]` — **Between** style
- Slicer 2: `dim_sku[category]` — dropdown, multi-select
- Slicer 3: `dim_sku[product_name]` — dropdown, searchable

Set all three to **Format → Slicer settings → Sync slicers** across pages so filters persist as the manager navigates.

---

# PAGE 2 — Demand & Forecast

### Visual 1: Forecast accuracy by SKU

**Clustered bar chart**
- **Y-axis:** `dim_sku[product_name]`
- **X-axis:** `[Forecast Accuracy %]`
- **Sort:** ascending (worst first — that's where action is needed)
- **Conditional color:** Format → Bars → fx → Rules: red < 85, yellow 85–92, green ≥ 92
- **Reference line:** Analytics pane → Constant line at 90, gray dashed, labeled "Target"

### Visual 2: Seasonality heatmap

**Matrix**
- **Rows:** `dim_sku[product_name]`
- **Columns:** `view_seasonality[month_num]`
- **Values:** `AVERAGE(view_seasonality[seasonality_index])`
- **Conditional formatting:** Format → Cell elements → Background color → **Diverging**, centered at `1.0`
  - Minimum `0.7` = blue `#2a78d6`
  - Center `1.0` = neutral gray `#f0efec`
  - Maximum `1.4` = red `#d03b3b`

Diverging is the correct scale here because the data has a meaningful midpoint — 1.0 means "average month." A sequential ramp would hide that.

### Visual 3: Forecast bias over time

**Line chart**
- **X-axis:** `DateTable[Date]`
- **Y-axis:** `[Forecast Bias]`
- **Legend:** `dim_sku[product_name]` (or filter to a few SKUs)
- **Reference line:** Constant line at `0`, solid gray — above the line = over-forecasting, below = under-forecasting

### Visual 4: Demand anomalies table

**Table**
- **Columns:** `view_demand_anomalies[full_date]`, `dim_sku[product_name]`, `actual_demand`, `sku_mean_demand`, `z_deviation`
- **Conditional format** on `z_deviation`: red for values > 2, blue for < −2
- **Sort:** by absolute `z_deviation` descending

---

# PAGE 3 — Inventory Health

### Visual 1: Inventory quadrant scatter

**Scatter chart** — the signature visual of this page.
- **X-axis:** `AVERAGE(view_inventory_quadrant[inventory_turnover])`
- **Y-axis:** `AVERAGE(view_inventory_quadrant[fill_rate])`
- **Legend:** `view_inventory_quadrant[quadrant]`
- **Details:** `dim_sku[product_name]`
- **Size:** `[Total COGS]`
- **Quadrant dividers:** Analytics pane → add an X-axis constant line and a Y-axis constant line at the median values, both gray dashed

Colors by quadrant: Healthy = `#0ca30c`, Overstocked = `#fab219`, Understocked = `#2a78d6`, At Risk = `#d03b3b`.

### Visual 2: Reorder point vs current inventory

**Clustered bar chart**
- **Y-axis:** `dim_sku[product_name]`
- **X-axis:** `AVERAGE(view_fact_all[average_inventory])` and `AVERAGE(view_sku_safety_stock[avg_reorder_point])`
- **Colors:** inventory = blue `#2a78d6`, reorder point = orange `#eb6834`

Any bar where orange exceeds blue is a SKU sitting below its reorder trigger — visible instantly without reading a single number.

### Visual 3: Stockout risk timeline

**Matrix**
- **Rows:** `dim_sku[product_name]`
- **Columns:** `DateTable[Month]`
- **Values:** `[At-Risk SKU Count]` — or count of `view_stockout_risk[stockout_flag]`
- **Conditional formatting:** background color, red `#d03b3b` where flag = "At Risk", light gray where "All Good"

### Visual 4: Days of inventory gauge

**Gauge**
- **Value:** `[Days of Inventory]`
- **Minimum:** 0, **Maximum:** 90
- **Target:** 30 (set via Target value)

---

# PAGE 4 — Supplier Reliability

### Visual 1: On-time delivery by SKU

**Clustered bar chart**
- **Y-axis:** `dim_sku[product_name]`
- **X-axis:** `AVERAGE(view_supplier_reliability[on_time_pct])`
- **Sort:** ascending
- **Reference line:** Constant line at 95, labeled "SLA Target"
- **Conditional color:** red < 90, yellow 90–95, green ≥ 95

### Visual 2: Reliability quartile breakdown

**Stacked column chart**
- **X-axis:** `view_supplier_reliability[reliability_quartile]`
- **Y-axis:** `Count of sku`
- **Legend:** `dim_sku[category]`

### Visual 3: On-time delivery trend

**Line chart**
- **X-axis:** `DateTable[Date]`
- **Y-axis:** `[On-Time Delivery %]`
- **Reference line:** Constant at 95, gray dashed

### Visual 4: Reliability scorecard table

**Table**
- **Columns:** `product_name`, `on_time_pct`, `stockout_pct`, `reliability_quartile`
- **Conditional formatting:** data bars on `on_time_pct`; icon set on `reliability_quartile` (green check for 1, red X for 4)

---

# PAGE 5 — ABC / Pareto Analysis

### Visual 1: Pareto chart

**Line and stacked column chart** — the one legitimate exception to the no-dual-axis rule, because Pareto is a recognized standard form where the line is a cumulative percentage of the same measure the bars show.
- **X-axis:** `dim_sku[product_name]`, sorted descending by total COGS
- **Column y-axis:** `SUM(view_abc_classification[total_cogs])` — blue `#2a78d6`
- **Line y-axis:** `MAX(view_abc_classification[cumulative_pct])` — orange `#eb6834`
- **Reference line:** Constant at 80 on the line axis, gray dashed, labeled "80% of value"

### Visual 2: ABC class summary

**Clustered column chart**
- **X-axis:** `view_abc_classification[abc_class]`
- **Y-axis:** `Count of sku` and `SUM(total_cogs)` — as two separate small charts, not one dual-axis

### Visual 3: COGS contribution treemap

**Treemap**
- **Group:** `view_abc_classification[abc_class]`
- **Details:** `dim_sku[product_name]`
- **Values:** `SUM(total_cogs)`

---

# PAGE 6 — What-If Scenario Planner

Built on `view_rop_scenarios`. This is the page that demonstrates the SQL work most directly.

### Visual 1: Scenario slicers (across the top)

- Slicer: `view_rop_scenarios[lead_time]` — **Single select**, tile style
- Slicer: `view_rop_scenarios[service_level]` — **Single select**, tile style

### Visual 2: Reorder point by SKU under selected scenario

**Clustered bar chart**
- **Y-axis:** `dim_sku[product_name]`
- **X-axis:** `AVERAGE(view_rop_scenarios[reorder_point])`
- **Data labels:** on

### Visual 3: Scenario comparison matrix

**Matrix**
- **Rows:** `dim_sku[product_name]`
- **Columns:** `view_rop_scenarios[lead_time]`
- **Values:** `AVERAGE(view_rop_scenarios[reorder_point])`
- **Conditional formatting:** sequential blue background — light = low reorder point, dark = high

This one matrix answers the core planning question: how much more inventory must we carry if supplier lead times slip?

### Visual 4: Explanatory text box

Add a **Text box** with a short note — for example: *"Reorder Point = (Average Daily Demand × Lead Time) + Safety Stock. Safety Stock scales with demand volatility and the chosen service level. Raising service level from 95% to 99% increases the required buffer by roughly 41%."*

Explaining the model in plain language on the page itself is what separates a dashboard from a pile of charts.

---

# PAGE 7 — SKU Detail (Drill-through target)

This page is reached by right-clicking any SKU on any other page. It stays hidden from the navigation.

### Setup

1. Create the page, name it **SKU Detail**.
2. In the **Filters pane**, find the **"Drill through"** well at the bottom.
3. Drag `dim_sku[product_name]` into it.
4. Turn **Keep all filters** to **On** — this carries the source page's date/category context through.
5. A back-arrow button appears automatically in the top-left. Leave it.
6. Right-click the page tab → **Hide page** — drill-through pages shouldn't be browsable directly.

### Visual 1: SKU header card

**Multi-row card**
- **Fields:** `dim_sku[product_name]`, `dim_sku[category]`, `dim_sku[sku]`, `AVERAGE(view_sku_safety_stock[avg_z])`

### Visual 2: KPI cards for this SKU (4 cards)

`[Fill Rate %]` · `[Stockout Rate %]` · `[On-Time Delivery %]` · `[Forecast Accuracy %]`

Same conditional formatting rules as Page 1. They now show only the drilled-into SKU.

### Visual 3: This SKU's demand history

**Line chart**
- **X-axis:** `DateTable[Date]`
- **Y-axis:** `[Total Demand]`, `SUM(view_fact_all[forecast_demand])`
- **Analytics pane:** add a **Trend line**, gray dashed

### Visual 4: Inventory vs reorder point over time

**Line chart**
- **X-axis:** `DateTable[Date]`
- **Y-axis:** `AVERAGE(view_fact_all[average_inventory])`
- **Reference line:** Constant line at this SKU's `avg_reorder_point`, red dashed, labeled "Reorder Point"

Every crossing below that red line is a moment this SKU should have been reordered.

### Visual 5: Monthly detail table

**Table**
- **Columns:** `month`, `year`, `actual_demand`, `forecast_demand`, `average_inventory`, `number_of_stockouts`, `on_time_delivery`, `total_deliveries`
- **Conditional formatting:** data bars on `actual_demand`

### Enabling drill-through from the other pages

Nothing more to configure — once `product_name` sits in the Drill through well, **right-clicking any visual element that carries a product name** (a bar, a scatter point, a table row) shows **Drill through → SKU Detail**.

Make it discoverable: on Page 1, add a **Text box** in small muted type reading *"Right-click any product to view its detail page."* Most viewers never discover drill-through on their own.

---

## Layout and polish

**Grid.** Set a consistent margin (View → Page options). KPI cards along the top, the primary visual immediately below-left, supporting visuals right and beneath. Managers scan top-left first — the most important number goes there.

**Titles.** Replace every default title with a plain-language one. "Fill Rate by Product" beats "Average of fill_rate by product_name." Turn off titles entirely on KPI cards where the category label already names the number.

**Whitespace.** Leave 8–12px between visuals. Turn on subtle borders (Format → Effects → Border, light gray) or drop shadows — one or the other, never both.

**Axis labels.** Remove the axis title when it merely repeats the chart title. Keep the units.

**Data labels.** Only where reading exact values matters — KPI cards, top-5 bars. Never on every point of a 36-month line chart.

**Tooltips.** Add a `[Days of Inventory]` and `[Inventory Turnover]` to the Tooltips well of your main charts, so hovering reveals depth without adding visual clutter.

**Page navigation.** Add a **Buttons → Navigator → Page navigator** to the left rail. It builds a nav menu automatically and skips hidden pages, so the drill-through page stays out of it.

**Mobile.** View → Mobile layout, then arrange KPI cards in a single column. Takes ten minutes and makes the dashboard usable on a phone — a detail that reads as professional.
