--Recreating the excel's safety stock formula and reorderpoint formula without any window functions, safety stock = Z × (STDEV(monthly demand)/√30) × √(avg lead time).--
-- Reorder point = (avg daily demand × avg lead time) + Safety Stock for Reorder Point.--
--Computed per SKU across the full 3-year history using window-free aggregation--

CREATE VIEW view_safety_stock_per_sku AS
SELECT 
    sku,
    AVG(z_score)                                                                          AS avg_zscore,
    STDDEV_SAMP(Actual_demand)                                                            AS stddev_monthly_demand,
    AVG(Lead_time_days)                                                                   AS avg_Lead_time,
    AVG(z_score) * STDDEV_SAMP(Actual_demand / SQRT(30)) * AVG(SQRT(Lead_time_days))      AS Avg_safety_stock,
    AVG(daily_demand)                                                                     AS avg_daily_demand,
    (AVG(daily_demand) * AVG(lead_time_days))
    + AVG(z_score) * (STDDEV_SAMP(actual_demand) / SQRT(30))
    * AVG(SQRT(lead_time_days))                                                           AS avg_reorder_point
FROM view_fact_all
GROUP BY sku;