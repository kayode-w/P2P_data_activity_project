# P2P Payments Feature Project

## Overview
This project simulates one month of fictional activity for a peer-to-peer payments product. It combines data generation, data quality checks, cleaning logic, trusted reporting, and presentation of the final findings.

The workflow has three parts:
- a Python script that generates realistic CSV data for users, transactions, and app events
- a SQL script that loads the data into PostgreSQL, identifies anomalies, creates repaired and trusted reporting views, and calculates the final metrics
- a presentation that explains the business problem, the anomalies introduced, how they were handled, and what the final business recommendation is

The final output is a small end-to-end analytics project showing how raw operational data can be turned into a trusted reporting layer.

## What the Python script does
The Python script generates a realistic but fictional dataset for a P2P payment app, similar to products like Revolut or PayPal. It creates three CSV files covering **July 2025**:
- `users.csv` with 1,000 user accounts
- `transactions.csv` with 5,000 payment transactions
- `app_events.csv` with 10,000 in-app events such as logins, payment confirmations, and profile views

The data is randomly generated, but designed to look like it came from a live product. A small number of schema-valid data quality issues are deliberately planted into the transactions table so the downstream SQL layer has something realistic to investigate and handle.

The anomalies introduced include:
- Non-KYC users exceeding the allowed transaction cap
- Completed transactions created by suspended or pending users
- Completed transactions with zero amount
- Self-transfers
- Negative sender balance after transaction
- Reversed transactions with impossible timing
- Clock drift between `created_at` and `updated_at`

## How to run the Python script
You need Python installed, plus these packages:

```bash
pip install numpy pandas faker
```

Then navigate to the project folder and run:

```bash
python p2p_activity_simulation.py
```

When it finishes, it will save the three CSV files into an `output/` folder beside the script.

## What the SQL script does
The SQL script is written for a PostgreSQL database. It assumes the CSVs have been loaded into three tables:
- `users`
- `transactions`
- `app_events`

The script does the following:
1. Creates the base tables
2. Identifies each anomaly separately and produces a summary report
3. Creates a `repaired_transactions` view that preserves anomaly flags and applies a safe downstream repair for minor clock drift
4. Creates a `quarantined_transactions` view for rows that cannot be safely trusted or repaired downstream
5. Creates `clean_transactions` and `clean_app_events` as the trusted reporting layer
6. Calculates the final product metrics from the trusted views only

The final metrics produced are:
- Total volume transacted
- Daily active users
- Average transaction size per user

The SQL is designed to simulate work done in a PostgreSQL environment where raw data is preserved, minor issues are repaired when safe, and higher-risk rows are isolated from reporting.

## How to run the SQL script

The SQL is designed to simulate work done in a PostgreSQL environment where raw data is preserved, minor issues are repaired when safe, and higher-risk rows are isolated from reporting.

First connect to your PostgreSQL database using `psql` or a SQL editor such as DBeaver.

## Example PostgreSQL setup and CSV load flow
The commands below are just example commands to show one way the project can be run locally with `psql`.

### 1. Create the database

```bash
psql "host=*host* port=*port* dbname=*dbname* user=*user*" -c "create database crypto_analytics;"
```

### 2. Connect to the new database

```bash
psql "host=*host* port=*port* dbname=crypto_analytics user=*user*"
```

### 3. Create a schema

```sql
create schema if not exists crypto_analytics;
set search_path to crypto_analytics;
```

### 4. Create the tables

```sql
create table users (
    user_id text primary key,
    name text,
    email text,
    phone_number text,
    country text,
    signup_date date,
    account_status text,
    kyc_verified boolean,
    date_of_birth date
);

create table transactions (
    transaction_id text primary key,
    sender_id text,
    receiver_id text,
    amount numeric(12, 2),
    currency text,
    fx_rate numeric(10, 5),
    status text,
    sender_balance_after_txn numeric(12, 2),
    created_at timestamp,
    updated_at timestamp,
    payment_method text,
    device_type text,
    ip_address text
);

create table app_events (
    event_id text primary key,
    user_id text,
    event_type text,
    event_timestamp timestamp,
    session_id text,
    device_type text,
    platform text,
    screen_name text,
    app_version text
);
```

### 5. Load the CSV files with `\copy`

```sql
\copy users from '/path_to/users.csv' with (format csv, header true);

\copy transactions from '/path_to/transactions.csv' with (format csv, header true);

\copy app_events from '/path_to/app_events.csv' with (format csv, header true);
```

Then run the SQL script file:

```sql
\i p2p_tables.sql
```

Or paste the script into your SQL editor and run it in sections.

Before running the anomaly and reporting logic, make sure the CSV files have already been loaded into the database tables. The script assumes the data is available in PostgreSQL and uses views to build repaired, quarantined, and trusted reporting layers.

## What the presentation covers
The presentation explains the project from beginning to end. It covers:
- The project context and executive summary
- The data model and generation approach
- The performance metrics and visual insights
- The anomalies introduced and why they were chosen
- How the anomalies were handled downstream
- What engineering should fix upstream
- The final recommendation on whether the feature should scale

The overall conclusion is that the feature looks promising, but should scale cautiously, with stronger validation and control checks in place first.

## End result
By the end of the project, the raw data has been transformed into a trusted reporting layer that supports more reliable product metrics. The project shows the full journey from fictional data generation to anomaly handling, trusted reporting, and business recommendation.
