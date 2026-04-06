from __future__ import annotations

"""
Create mock March 2025 P2P transaction data with intentional, schema-valid data quality issues.

Writes output to folder named `output/` next to this script:
- users.csv
- transactions.csv
- app_events.csv

Notes:
Problems added to data intentionally:
- Non-KYC user exceeds the allowed transaction cap
- Completed transaction created by a suspended or pending user
- Completed transaction with zero amount
- Self-transfer
- Negative sender balance after transaction
- Reversed transaction with impossible timing
- Clock drift
"""

import os
import random
import uuid
from datetime import datetime, timedelta
from decimal import Decimal, ROUND_HALF_UP

import numpy as np
import pandas as pd
from faker import Faker

seed = 42
month_start = datetime(2025, 7, 1)
month_end = datetime(2025, 7, 31, 23, 59, 59)
output_dir = os.path.join(os.path.dirname(__file__), "output")

random.seed(seed)
np.random.seed(seed)
fake = Faker()
Faker.seed(seed)

month_seconds = int((month_end - month_start).total_seconds())

countries = ["USA", "GBR", "DEN", "NIG", "KEN", "CAN", "IND", "FRA", "ZAF", "JPN", "MEX", "LUX"]
country_weights = [0.30, 0.15, 0.10, 0.08, 0.08, 0.05, 0.05, 0.05, 0.04, 0.04, 0.03, 0.03]

account_statuses = ["active", "suspended", "pending"]
account_status_weights = [0.80, 0.12, 0.08]

currencies = ["USD", "EUR", "GBP", "NGN", "INR", "BRL"]
currency_weights = [0.50, 0.20, 0.10, 0.08, 0.07, 0.05]

# FX rates to USD as base (approximate rates for March 2025)
# Each currency maps to how many USD 1 unit of that currency is worth
fx_rates = {
    "USD": 1.0000,
    "EUR": 1.0850,
    "GBP": 1.2650,
    "NGN": 0.00065,  
    "INR": 0.01200,
    "BRL": 0.19500,  
}

transaction_statuses = ["completed", "failed", "pending", "reversed"]
transaction_status_weights = [0.72, 0.12, 0.10, 0.06]

payment_methods = ["card", "bank_transfer", "wallet"]
payment_method_weights = [0.45, 0.30, 0.25]

device_types = ["mobile", "desktop", "tablet"]
device_type_weights = [0.65, 0.25, 0.10]

event_types = [
    "login",
    "logout",
    "send_money_tap",
    "confirm_payment",
    "view_transaction_history",
    "view_profile",
    "payment_failed_screen",
    "notification_opened",
    "session_timeout",
]
event_weights = [0.18, 0.10, 0.15, 0.12, 0.12, 0.10, 0.08, 0.08, 0.07]

screen_map = {
    "login": "LoginScreen",
    "logout": "HomeScreen",
    "send_money_tap": "SendMoneyScreen",
    "confirm_payment": "PaymentConfirmScreen",
    "view_transaction_history": "TransactionHistoryScreen",
    "view_profile": "ProfileScreen",
    "payment_failed_screen": "PaymentFailedScreen",
    "notification_opened": "NotificationScreen",
    "session_timeout": "SessionTimeoutScreen",
}

platforms = ["iOS", "Android", "Web"]
platform_weights = [0.40, 0.35, 0.25]

app_versions = ["3.3.9", "3.4.0", "3.4.1", "3.4.2", "3.5.0-beta"]
app_version_weights = [0.05, 0.15, 0.35, 0.35, 0.10]

signup_start = datetime(2022, 1, 1)
signup_end = datetime(2025, 3, 15)
signup_seconds = int((signup_end - signup_start).total_seconds())


def random_dt_in_march() -> datetime:
    """Return a random datetime within March 2025."""
    return month_start + timedelta(seconds=random.randint(0, month_seconds))


def format_db_timestamp(dt: datetime) -> str:
    """Format timestamps consistently for database ingestion."""
    return dt.strftime("%Y-%m-%d %H:%M:%S")


def random_amount(kyc_verified: bool) -> Decimal:
    """Generate a plausible transaction amount, capped by KYC status."""
    cap = 5000 if kyc_verified else 200
    amount = round(random.lognormvariate(3.5, 1.2), 2)
    amount = min(max(amount, 1.0), cap)
    return Decimal(str(amount)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def random_balance_after_txn(kyc_verified: bool) -> Decimal:
    """Generate a plausible remaining wallet balance after a valid transaction."""
    upper = 4000 if kyc_verified else 150
    balance = round(random.uniform(5, upper), 2)
    return Decimal(str(balance)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def generate_users(n: int = 1000) -> pd.DataFrame:
    """Build the user table."""
    rows = []
    for _ in range(n):
        dob_days = random.randint(18 * 365, 75 * 365)
        dob = (month_start - timedelta(days=dob_days)).date()
        signup = signup_start + timedelta(seconds=random.randint(0, signup_seconds))

        rows.append(
            {
                "user_id": str(uuid.uuid4()),
                "name": fake.name(),
                "email": fake.email(),
                "phone_number": fake.phone_number(),
                "country": np.random.choice(countries, p=country_weights),
                "signup_date": signup.date().isoformat(),
                "account_status": np.random.choice(account_statuses, p=account_status_weights),
                "kyc_verified": np.random.choice([True, False], p=[0.85, 0.15]),
                "date_of_birth": dob.isoformat(),
            }
        )

    return pd.DataFrame(rows)


def generate_transactions(users_df: pd.DataFrame, n: int = 5000) -> pd.DataFrame:
    """Build the transaction table before anomaly injection."""
    user_ids = users_df["user_id"].tolist()
    kyc_by_user = users_df.set_index("user_id")["kyc_verified"].to_dict()
    rows = []

    for _ in range(n):
        sender_id = random.choice(user_ids)
        receiver_id = random.choice(user_ids)
        while receiver_id == sender_id:
            receiver_id = random.choice(user_ids)

        kyc_verified = bool(kyc_by_user.get(sender_id, True))
        created_dt = random_dt_in_march()
        updated_dt = created_dt + timedelta(seconds=random.randint(1, 300))
        amount = random_amount(kyc_verified)
        balance_after = random_balance_after_txn(kyc_verified)

        rows.append(
            {
                "transaction_id": str(uuid.uuid4()),
                "sender_id": sender_id,
                "receiver_id": receiver_id,
                "amount": str(amount),
                "currency": (chosen_currency := np.random.choice(currencies, p=currency_weights)),
                "fx_rate": fx_rates[chosen_currency],           
                "status": np.random.choice(transaction_statuses, p=transaction_status_weights),
                "sender_balance_after_txn": str(balance_after),
                "_created_dt": created_dt,
                "_updated_dt": updated_dt,
                "created_at": "",
                "updated_at": "",
                "payment_method": np.random.choice(payment_methods, p=payment_method_weights),
                "device_type": np.random.choice(device_types, p=device_type_weights),
                "ip_address": fake.ipv4_public(),
            }
        )

    return pd.DataFrame(rows)


def generate_app_events(users_df: pd.DataFrame, n: int = 10000) -> pd.DataFrame:
    """Build the app events table."""
    user_ids = users_df["user_id"].tolist()
    session_ids = [str(uuid.uuid4()) for _ in range(2000)]
    rows = []

    for _ in range(n):
        event_type = np.random.choice(event_types, p= event_weights)
        platform = np.random.choice(platforms, p=platform_weights)

        if platform in {"iOS", "Android"}:
            device_type = "mobile"
        else:
            device_type = np.random.choice(["desktop", "tablet"], p=[0.70, 0.30])

        rows.append(
            {
                "event_id": str(uuid.uuid4()),
                "user_id": random.choice(user_ids),
                "event_type": event_type,
                "_event_dt": random_dt_in_march(),
                "event_timestamp": "",
                "session_id": random.choice(session_ids),
                "device_type": device_type,
                "platform": platform,
                "screen_name": screen_map[str(event_type)],
                "app_version": np.random.choice(app_versions, p=app_version_weights),
            }
        )

    return pd.DataFrame(rows)


def inject_anomalies(
    users_df: pd.DataFrame,
    transactions_df: pd.DataFrame,
    events_df: pd.DataFrame,
) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Inject schema-valid but business-invalid issues into the datasets."""
    txn = transactions_df.copy()
    events = events_df.copy()

    kyc_by_user = users_df.set_index("user_id")["kyc_verified"].to_dict()
    status_by_user = users_df.set_index("user_id")["account_status"].to_dict()

    # 1. Non-KYC user exceeds allowed transaction cap
    non_kyc_indexes = txn.index[txn["sender_id"].map(kyc_by_user).fillna(True) == False]
    cap_breach_count = max(1, int(len(txn) * 0.01))
    if len(non_kyc_indexes) > 0:
        selected = np.random.choice(
            non_kyc_indexes,
            size=min(cap_breach_count, len(non_kyc_indexes)),
            replace=False,
        )
        for idx in selected:
            bad_amount = Decimal(str(round(random.uniform(250, 600), 2))).quantize(Decimal("0.01"))
            txn.at[idx, "amount"] = str(bad_amount)

    # 2. Completed transaction created by a suspended or pending user
    restricted_user_indexes = txn.index[
        txn["sender_id"].map(status_by_user).isin(["suspended", "pending"])
    ]
    restricted_count = max(1, int(len(txn) * 0.01))
    if len(restricted_user_indexes) > 0:
        selected = np.random.choice(
            restricted_user_indexes,
            size=min(restricted_count, len(restricted_user_indexes)),
            replace=False,
        )
        for idx in selected:
            txn.at[idx, "status"] = "completed"

    # 3. Completed transaction with zero amount
    zero_rows = np.random.random(len(txn)) < 0.01
    zero_indexes = set(txn.index[zero_rows]) - set(non_kyc_indexes)
    for idx in zero_indexes:
        txn.at[idx, "amount"] = "0.00"
        txn.at[idx, "status"] = "completed"

    # 4. Self-transfer
    self_transfer_rows = np.random.random(len(txn)) < 0.015
    for idx in txn.index[self_transfer_rows]:
        txn.at[idx, "receiver_id"] = txn.at[idx, "sender_id"]

    # 5. Negative sender balance after transaction
    balance_rows = np.random.random(len(txn)) < 0.01
    balance_indexes = set(txn.index[balance_rows]) - set(zero_indexes)
    for idx in balance_indexes:
        negative_balance = Decimal(str(round(random.uniform(1, 250), 2))).quantize(Decimal("0.01"))
        txn.at[idx, "sender_balance_after_txn"] = str(-negative_balance)
        txn.at[idx, "status"] = "completed"

    # 6. Reversed transaction with impossible timing
    reversal_rows = np.random.random(len(txn)) < 0.01
    reversal_indexes = set(txn.index[reversal_rows])
    for idx in reversal_indexes:
        txn.at[idx, "status"] = "reversed"
        created_dt = txn.at[idx, "_created_dt"]
        txn.at[idx, "_updated_dt"] = created_dt - timedelta(minutes=random.randint(5, 60))

    # 7. Clock drift
    # Keep this as a small seconds-level issue so it stays different from the reversal timing anomaly above.
    drift_rows = np.random.random(len(txn)) < 0.035
    drift_indexes = set(txn.index[drift_rows]) - reversal_indexes
    for idx in drift_indexes:
        drift_seconds = random.randint(1, 90)
        updated_dt = txn.at[idx, "_updated_dt"]
        txn.at[idx, "_created_dt"] = updated_dt + timedelta(seconds=drift_seconds)

    txn["created_at"] = txn["_created_dt"].apply(format_db_timestamp)
    txn["updated_at"] = txn["_updated_dt"].apply(format_db_timestamp)
    events["event_timestamp"] = events["_event_dt"].apply(format_db_timestamp)

    txn = txn.drop(columns=[col for col in txn.columns if col.startswith("_")])
    events = events.drop(columns=[col for col in events.columns if col.startswith("_")])

    return txn, events


def main() -> None:
    """Generate all datasets and save them."""
    os.makedirs(output_dir, exist_ok=True)

    users_df = generate_users(1000)
    transactions_df = generate_transactions(users_df, 5000)
    events_df = generate_app_events(users_df, 10000)
    transactions_df, events_df = inject_anomalies(users_df, transactions_df, events_df)

    users_df.to_csv(os.path.join(output_dir, "users.csv"), index=False)
    transactions_df.to_csv(os.path.join(output_dir, "transactions.csv"), index=False)
    events_df.to_csv(os.path.join(output_dir, "app_events.csv"), index=False)

    print(f"Saved files to {output_dir}")


if __name__ == "__main__":
    main()
