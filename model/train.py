import argparse
import json
from pathlib import Path

import joblib
import pandas as pd
from sklearn.linear_model import LinearRegression
from sklearn.metrics import mean_absolute_error, r2_score
from sklearn.model_selection import train_test_split

from features import encode


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("csv", type=Path)
    parser.add_argument("--output", type=Path, default=Path(__file__).with_name("model.pkl"))
    args = parser.parse_args()

    data = pd.read_csv(args.csv).dropna(subset=["Fare"])
    train, test = train_test_split(data, test_size=0.2, random_state=42)
    age_median = float(train["Age"].median())
    x_train, x_test = encode(train, age_median), encode(test, age_median)
    model = LinearRegression().fit(x_train, train["Fare"])
    predicted = model.predict(x_test)
    joblib.dump({"model": model, "age_median": age_median}, args.output)
    print(json.dumps({
        "train_rows": len(train),
        "test_rows": len(test),
        "age_median": age_median,
        "mae": round(float(mean_absolute_error(test["Fare"], predicted)), 4),
        "r2": round(float(r2_score(test["Fare"], predicted)), 4),
    }, indent=2))


if __name__ == "__main__":
    main()
