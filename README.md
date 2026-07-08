#Db-mastery

This Repository demonstrates a comparison between normal SQL queries and optimized SQL queries executed on a PostgreSQL database using a sample dataset created for demonstration purposes.  To simulate a realistic business environment, sample data was prepared for the following tables: 

Service – stores service details such as service name, description and serving time.
BranchService – maps services to different branches.
ServiceTrans – stores multilingual service information, including Arabic translations.
ServiceCategory – stores categories assigned to services.

Corresponding database tables were created in PostgreSQL, and the sample records were inserted using seed scripts. After preparing the database, multiple SQL queries were executed on these tables.
For each scenario, a basic query was first written to retrieve the required information. The same requirement was then rewritten using SQL optimization techniques such as selecting only required columns instead of using SELECT *, applying WHERE filters, using appropriate JOINs, conditional aggregation, GROUP BY, ORDER BY, and limiting unnecessary data retrieval.

Each section of this report presents the normal query, the optimized version, and a comparison of their expected outputs. The objective is to illustrate how query optimization improves readability, reduces unnecessary data processing, and produces more efficient and meaningful results while maintaining the same business outcome.

The remaining pages of this report contain the detailed query-by-query comparison.
