-- The demos' databases beside fareline (POSTGRES_DB, the demo tenant's):
-- the stores of a bounded context apart, of a move, of the tests. Each demo
-- makes its own afresh (demo.mk's fresh).
create database billing;
create database moved;
create database tests;
create database billing_tests;
create database apart;
create database split;
create database moving;
create database moving_billing;
create database reports;
create database brands;
create database perf;
