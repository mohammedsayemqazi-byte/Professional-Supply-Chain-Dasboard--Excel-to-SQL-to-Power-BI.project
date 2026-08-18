create view view_dim_year as 
    select distinct extract(year from full_date) as year
    From view_fact_all
    order BY year;

Select * from view_dim_year;