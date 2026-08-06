--ABC analysis from actual cost contribution. The 80/15/5 pareto split--
Create view view_ABC_Pareto_Analysis as 
With sku_cogs as (
    Select sku, sum(cogs) as total_cogs
    From view_fact_all
    GROUP BY sku
),
    Ranked as (
        SELECT sku, total_cogs,
            sum(total_cogs) over(order by total_cogs desc) as running_cogs_total,
            sum(total_cogs) over() as grand_cogs_total
        FROM sku_cogs
    )
SELECT 
        sku,
        total_cogs,
        Round(running_cogs_total/grand_cogs_total * 100,2) as cumulative_percentage,
        CASE 
        When running_cogs_total/grand_cogs_total <= 0.8 Then 'A'
        When running_cogs_total/grand_cogs_total <= 0.95 Then 'B'
        ELSE 'C'
            End as ABC_Class
    From Ranked 
    Order by running_cogs_total Desc ;

select * FROM  view_abc_pareto_analysis
    