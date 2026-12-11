import pandas as pd

FEATURES = ["Pclass", "Sex", "Age", "SibSp", "Parch"]


def encode(frame: pd.DataFrame, age_median: float) -> pd.DataFrame:
    encoded = frame.loc[:, FEATURES].copy()
    encoded["Age"] = encoded["Age"].astype(float).fillna(age_median)
    encoded["Sex"] = pd.Categorical(encoded["Sex"], categories=["female", "male"])
    return pd.get_dummies(encoded, columns=["Sex"], drop_first=True, dtype=int)
