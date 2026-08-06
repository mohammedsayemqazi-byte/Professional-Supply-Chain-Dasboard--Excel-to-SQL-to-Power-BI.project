--Shows forecast of year growth of actual demand and yearly Cogs--
-- YoY demand/Cogs growth--

Create view view_YoY_Growth_Forecast as 
    With Growth_Forecast as(
        select sku,
            year,
            Sum(actual_demand) as yearly_demand,
            sum(cogs)          as yearly_cogs
        From 
            view_fact_all
        Group by 
            sku,year
    )
    Select 
        sku, year, yearly_demand, yearly_cogs,
        lag(yearly_demand) over(partition by sku order by year)                                                 as previou_year_demand,
        Round(yearly_demand - lag(yearly_demand) over(partition by sku order by year),0)::numeric
                                /Nullif(lag(yearly_demand)over(partition by sku order by year),0) * 100,2       as YoY_Yearly_Demand_Growth_pct
    From 
        Growth_Forecast
    Order by sku, year; 

