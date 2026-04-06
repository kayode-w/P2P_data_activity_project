/* Create data tables within an existing data base.
 * This was done via a postgres DB instance within a 
 * schema called 'crypto_analytics' */


CREATE TABLE users (
    user_id TEXT PRIMARY KEY,
    name TEXT,
    email TEXT,
    phone_number TEXT,
    country TEXT,
    signup_date DATE,
    account_status TEXT,
    kyc_verified BOOLEAN,
    date_of_birth DATE
);

CREATE TABLE transactions (
    transaction_id  TEXT PRIMARY KEY,
    sender_id TEXT,
    receiver_id TEXT,
    amount NUMERIC(12, 2),
    currency TEXT,
    fx_rate NUMERIC(10, 5),
    status TEXT,
    sender_balance_after_txn NUMERIC(12, 2),
    created_at TIMESTAMP,
    updated_at TIMESTAMP,
    payment_method TEXT,
    device_type  TEXT,
    ip_address TEXT
);

CREATE TABLE app_events (
    event_id  TEXT PRIMARY KEY,
    user_id TEXT,
    event_type TEXT,
    event_timestamp TIMESTAMP,
    session_id TEXT,
    device_type TEXT,
    platform TEXT,
    screen_name TEXT,
    app_version TEXT
);


-------------------------------------------------------------------------



/* step 1: identify the anomalies in the raw data                             
   this section checks each anomaly on its own, then ends with one summary   
   report showing the total count for every anomaly type   */


/* anomaly 1: clock drift                                                     
   created_at is later than updated_at, but only by a short interval  */

---Count of occurences
select count(*) as clock_drift_count
from public.transactions
where created_at > updated_at
and (created_at - updated_at) <= interval '90 seconds';

---List of occurences
select
t.transaction_id,
t.sender_id,
t.receiver_id,
t.amount,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
t.created_at,
t.updated_at,
extract(epoch from (t.created_at - t.updated_at)) as drift_seconds,
round(extract(epoch from (t.created_at - t.updated_at)) / 60.0, 2) as drift_minutes
from public.transactions t
where t.created_at > t.updated_at
and (t.created_at - t.updated_at) <= interval '90 seconds'
order by t.created_at;


/* anomaly 2: reversed transaction with impossible timing
these are reversed transactions where the time gap is too large to be
treated as a small clock drift issue */

---Count of occurences
select count(*) as reversed_impossible_timing_count
from public.transactions
where status = 'reversed'
and updated_at < created_at
and (created_at - updated_at) >= interval '5 minutes';

---List of occurences
select
t.transaction_id,
t.sender_id,
t.receiver_id,
t.amount,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
t.created_at,
t.updated_at,
extract(epoch from (t.created_at - t.updated_at)) as timing_gap_seconds,
round(extract(epoch from (t.created_at - t.updated_at)) / 60.0, 2) as timing_gap_minutes
from public.transactions t
where t.status = 'reversed'
and t.updated_at < t.created_at
and (t.created_at - t.updated_at) >= interval '5 minutes'
order by t.created_at;


/* anomaly 3: non-kyc user exceeds allowed transaction cap
this assumes non-kyc users should not send more than 200.00 */

---Count of occurences
select count(*) as non_kyc_cap_breach_count
from public.transactions t
join public.users u
on t.sender_id = u.user_id
where u.kyc_verified = false
and (t.amount * t.fx_rate) > 200.00;

---List of occurences
select
t.transaction_id,
t.sender_id,
u.name,
u.kyc_verified,
t.receiver_id,
t.amount,
t.currency,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
round(((t.amount * t.fx_rate) - 200.00)::numeric, 2) as amount_above_cap,
t.created_at
from public.transactions t
join public.users u
on t.sender_id = u.user_id
where u.kyc_verified = false
and (t.amount * t.fx_rate) > 200.00
order by t.amount desc, t.created_at;


/* anomaly 4: Completed transaction by suspended or pending user
the row is type-valid, but the sender account state should block it */

---Count of occurences
select count(*) as restricted_user_completed_txn_count
from public.transactions t
join public.users u
on t.sender_id = u.user_id
where t.status = 'completed'
and u.account_status in ('suspended', 'pending');

---List of occurences
select
t.transaction_id,
t.sender_id,
u.name,
u.account_status,
u.kyc_verified,
t.receiver_id,
t.amount,
t.currency,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
t.created_at
	from public.transactions t
	join public.users u
on t.sender_id = u.user_id
where t.status = 'completed'
	and u.account_status in ('suspended', 'pending')
order by t.created_at;


/* Anomaly 5: Completed transaction with zero amount
the transaction is marked completed, but the amount should not be zero */

---Count of occurences
select count(*) as zero_amount_completed_txn_count
from public.transactions
where status = 'completed'
and amount = 0.00;

---List of occurences
select
t.transaction_id,
t.sender_id,
t.receiver_id,
t.amount,
t.currency,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
t.sender_balance_after_txn,
t.created_at
from public.transactions t
where t.status = 'completed'
and t.amount = 0.00
order by t.created_at;


/* Anomaly 6: self-transfer
   sender and receiver are the same user */

---Count of occurences
select count(*) as self_transfer_count
from public.transactions
where sender_id = receiver_id;

---List of occurences
select
t.transaction_id,
t.sender_id,
t.receiver_id,
t.amount,
t.currency,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
t.sender_balance_after_txn,
t.created_at
from public.transactions t
where t.sender_id = t.receiver_id
order by t.created_at;


/* Anomaly 7: Negative sender balance after transaction                       
   the transaction went through, but the resulting sender balance is below 0  */

---Count of occurences
select count(*) as negative_balance_count
from public.transactions
where sender_balance_after_txn < 0.00;

---List of occurences
select
t.transaction_id,
t.sender_id,
t.receiver_id,
t.amount,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
t.status,
t.sender_balance_after_txn,
t.created_at,
t.updated_at
from public.transactions t
where t.sender_balance_after_txn < 0.00
order by t.sender_balance_after_txn, t.created_at;




/* Anomaly summary report                                                     
   this rolls up all anomaly checks into one report table  */

with tx_flags as (
select
t.*,
round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
u.kyc_verified,
u.account_status,
(u.kyc_verified = false and (t.amount * t.fx_rate) > 200.00) as flag_non_kyc_cap_breach,
(t.status = 'completed' and u.account_status in ('suspended', 'pending')) as flag_restricted_user_completed_txn,
(t.status = 'completed' and t.amount = 0.00) as flag_zero_amount_completed_txn,
(t.sender_id = t.receiver_id) as flag_self_transfer,
(t.sender_balance_after_txn < 0.00) as flag_negative_balance,
(
t.status = 'reversed' and t.updated_at < t.created_at and (t.created_at - t.updated_at) >= interval '5 minutes'
) as flag_reversed_impossible_timing,
(
t.created_at > t.updated_at and (t.created_at - t.updated_at) <= interval '90 seconds'
) as flag_clock_drift
	from public.transactions t
left join public.users u
on t.sender_id = u.user_id
)
select 'clock_drift' as anomaly_type, count(*) as bad_rows
	from tx_flags
where flag_clock_drift
	union all
select 'reversed_transaction_with_impossible_timing', count(*)
	from tx_flags
where flag_reversed_impossible_timing
	union all
select 'non_kyc_cap_breach', count(*)
	from tx_flags
where flag_non_kyc_cap_breach
	union all
select 'restricted_user_completed_transaction', count(*)
	from tx_flags
where flag_restricted_user_completed_txn
	union all
select 'zero_amount_completed_transaction', count(*)
	from tx_flags
where flag_zero_amount_completed_txn
	union all
select 'self_transfer', count(*)
	from tx_flags
where flag_self_transfer
	union all
select 'negative_sender_balance_after_txn', count(*)
	from tx_flags
where flag_negative_balance
order by anomaly_type;


------------------------------------------------------------


/* Step 2: Transformation and data cleaning
   this section repairs what can be safely fixed, preserves anomaly flags,
   quarantines unresolved high-risk rows, and creates trusted reporting views */


/* Repaired transactions view
   this keeps all rows, preserves anomaly flags, and repairs minor clock drift */

drop view if exists public.repaired_transactions;

create view public.repaired_transactions as
with tx_base as (
    select
        t.transaction_id,
        t.sender_id,
        t.receiver_id,
        t.amount,
        t.currency,
        t.fx_rate,
        round((t.amount * t.fx_rate)::numeric, 2) as converted_amount,
        t.status,
        t.sender_balance_after_txn,
        t.created_at as raw_created_at,
        t.updated_at as raw_updated_at,
        t.payment_method,
        t.device_type,
        t.ip_address,
        u.kyc_verified,
        u.account_status
    from public.transactions t
    left join public.users u
        on t.sender_id = u.user_id
),
tx_flags as (
    select
        transaction_id,
        sender_id,
        receiver_id,
        amount,
        currency,
        fx_rate,
        converted_amount,
        status,
        sender_balance_after_txn,
        raw_created_at,
        raw_updated_at,
        payment_method,
        device_type,
        ip_address,
        kyc_verified,
        account_status,

        (coalesce(kyc_verified, false) = false and converted_amount > 200.00) as flag_non_kyc_cap_breach,
        (status = 'completed' and coalesce(account_status, '') in ('suspended', 'pending')) as flag_restricted_user_completed_txn,
        (status = 'completed' and amount = 0.00) as flag_zero_amount_completed_txn,
        (sender_id = receiver_id) as flag_self_transfer,
        (sender_balance_after_txn < 0.00) as flag_negative_balance,
        (
            status = 'reversed'
            and raw_updated_at < raw_created_at
            and (raw_created_at - raw_updated_at) >= interval '5 minutes'
        ) as flag_reversed_impossible_timing,
        (
            raw_created_at > raw_updated_at
            and (raw_created_at - raw_updated_at) <= interval '90 seconds'
        ) as flag_clock_drift
    from tx_base
)
select
    transaction_id,
    sender_id,
    receiver_id,
    amount,
    currency,
    fx_rate,
    converted_amount,
    status,
    sender_balance_after_txn,
    /* original timestamps kept for transparency */
    raw_created_at,
    raw_updated_at,
    /* repaired timestamps used downstream */
    raw_created_at as created_at,
    case
        when flag_clock_drift then raw_created_at
        else raw_updated_at
    end as updated_at,
    payment_method,
    device_type,
    ip_address,
    kyc_verified,
    account_status,
    /* preserved anomaly flags */
    flag_non_kyc_cap_breach,
    flag_restricted_user_completed_txn,
    flag_zero_amount_completed_txn,
    flag_self_transfer,
    flag_negative_balance,
    flag_reversed_impossible_timing,
    flag_clock_drift,
    /* repair marker */
    flag_clock_drift as repair_clock_drift_applied
from tx_flags;

---Count table records
select count(*) as repaired_transaction_tbl
from public.repaired_transactions;


/* Quarantined transactions view
   this isolates rows that cannot be safely repaired downstream */

drop view if exists public.quarantined_transactions;

create view public.quarantined_transactions as
select
    transaction_id,
    sender_id,
    receiver_id,
    amount,
    currency,
    fx_rate,
    converted_amount,
    status,
    sender_balance_after_txn,
    raw_created_at,
    raw_updated_at,
    created_at,
    updated_at,
    payment_method,
    device_type,
    ip_address,
    kyc_verified,
    account_status,
    flag_non_kyc_cap_breach,
    flag_restricted_user_completed_txn,
    flag_zero_amount_completed_txn,
    flag_self_transfer,
    flag_negative_balance,
    flag_reversed_impossible_timing,
    flag_clock_drift,
    repair_clock_drift_applied
from public.repaired_transactions
where coalesce(flag_non_kyc_cap_breach, false)
   or coalesce(flag_restricted_user_completed_txn, false)
   or coalesce(flag_zero_amount_completed_txn, false)
   or coalesce(flag_self_transfer, false)
   or coalesce(flag_negative_balance, false)
   or coalesce(flag_reversed_impossible_timing, false)
   or converted_amount is null;

---Count table records
select count(*) as quarantined_transaction_tbl
from public.quarantined_transactions;


/* Clean transactions view
   this keeps only rows from the repaired layer that are trusted for reporting */

drop view if exists public.clean_transactions;

create view public.clean_transactions as
select
    transaction_id,
    sender_id,
    receiver_id,
    amount,
    currency,
    fx_rate,
    converted_amount,
    status,
    sender_balance_after_txn,
    created_at,
    updated_at,
    payment_method,
    device_type,
    ip_address
from public.repaired_transactions
where transaction_id not in (
    select transaction_id
    from public.quarantined_transactions
);

---Count table records
select count(*) as clean_transaction_tbl
from public.clean_transactions;


/* Clean app events view
   this keeps only app events whose user_id exists in the users table */

drop view if exists public.clean_app_events;

create view public.clean_app_events as
select
    e.event_id,
    e.user_id,
    e.event_type,
    e.event_timestamp,
    e.session_id,
    e.device_type,
    e.platform,
    e.screen_name,
    e.app_version
from public.app_events e
join public.users u
    on e.user_id = u.user_id;

select count(*) as clean_app_event_tbl
from public.clean_app_events;


------------------------------------------------------------


/* step 3: trusted metrics                                                    
   these are the final product metrics calculated from the cleaned views  */


--- Total volume transacted 
select
sum(converted_amount) as total_volume_transacted
from public.clean_transactions
where status = 'completed';


---Daily active users
select
date(event_timestamp) as activity_date,
count(distinct user_id) as daily_active_users
from public.clean_app_events
group by date(event_timestamp)
order by activity_date;


---Average transaction size per user
select
sender_id as user_id,
avg(converted_amount) as avg_transaction_size_per_user
from public.clean_transactions
where status = 'completed'
group by sender_id
order by avg_transaction_size_per_user desc;


