-- Seasonality Index calculation:How far does each SKU's demand deviate from its own yearly average & monthly average demand. (seasonal patterns such as holidays, eid discounts etc)--
Create view view_seasonality_index as
With monthly_avg as (
    Select sku, 
        Extract (Month from full_date) as month_num,
        avg(actual_demand) as avg_monthly_demand
    From view_fact_all
    GROUP BY sku,Extract(MONTH FROM full_date)
),
Overall_avg as(
    Select sku,
        avg(actual_demand) as avg_overall_demand
    From 
        View_fact_all
    Group by sku
)

Select 
    monthly_avg.sku,
    monthly_avg.month_num,
    Round((monthly_avg.avg_monthly_demand/overall_avg.avg_overall_demand)::numeric,2)
         as Seasonality_Index
From monthly_avg
Join overall_avg
On monthly_avg.sku=Overall_avg.sku
    Order by monthly_avg.Sku, monthly_avg.month_num;

--A value of 1.30 means that month runs 30% above the SKU's yearly average demand.-- 
--0.85 means 15% below.--
