# Telco Customer Churn – Data Pre-processing with SAS

Exploratory data analysis and a full pre-processing pipeline (cleaning, transformation and reduction) for a telecom customer-churn dataset, built in **SAS Studio**. The output is a fully numeric, model-ready dataset for churn prediction.

Built for the *Data Management* module (CT075-3-2-DTM) as a group project.

## Dataset

`data/raw/telco_data.csv` is a version of the IBM *Telco Customer Churn* sample dataset with deliberately introduced data-quality problems. It has **7,043 customers** and **21 attributes**: demographics, subscribed services, contract and billing details, and the `Churn` target (26.5% churned).

| Attribute | Missing values in raw data |
|---|---:|
| tenure | 2,500 |
| MonthlyCharges | 1,500 |
| StreamingTV | 1,500 |
| Partner | 1,000 |
| InternetService | 1,000 |
| gender | 750 |
| TotalCharges | 11 |

<p align="center"><img src="images/missing_values_before_cleaning.png" width="650" alt="Numerical missing values before cleaning"></p>

## Key EDA findings

| Churn distribution | Churn by contract type |
|:---:|:---:|
| <img src="images/churn_distribution.png" width="400"> | <img src="images/churn_by_contract.png" width="400"> |
| **26.5%** of customers churned, so the classes are imbalanced. | Month-to-month customers churn far more than those on one- or two-year contracts. |

| Churn by internet service | Correlation of numerical attributes |
|:---:|:---:|
| <img src="images/churn_by_internet_service.png" width="400"> | <img src="images/correlation.png" width="400"> |
| Fiber-optic customers have the highest churn. | `TotalCharges` is highly correlated with `tenure` (r = 0.73) and `MonthlyCharges` (r = 0.62), so it was removed as redundant. |

| Tenure distribution | Monthly charges distribution |
|:---:|:---:|
| <img src="images/hist_tenure.png" width="400"> | <img src="images/hist_monthly_charges.png" width="400"> |
| The spike comes from median imputation of the 2,500 missing values. Peaks at 0 and 72 months reflect new and long-term customers. | Many low-cost plans sit around RM 20. The spike near RM 70 comes from group-median imputation of the 1,500 missing values. |

## Pipeline

Everything is in [`sas/telco_preprocessing.sas`](sas/telco_preprocessing.sas).

1. **Categorical EDA**: frequency tables for all categorical attributes, plus churn broken down by contract, internet service, payment method and tech support.
2. **Data cleaning**
   - `TotalCharges` converted to numeric. Values missing where `tenure = 0` are set to 0.
   - `tenure` rebuilt from `TotalCharges / MonthlyCharges` where possible and kept within the valid range of 0–72. Remaining gaps are filled with the median.
   - `InternetService = "No"` is recovered when every internet-dependent service says *No internet service*.
   - `MonthlyCharges` is filled with the median within its `InternetService × Contract` group, falling back to the overall median.
   - `StreamingTV` is recovered from related service fields. Categorical values that cannot be recovered become `Unknown`, so no information is invented.
   - Cross-field consistency checks (for example, phone and internet services against dependent options) and a customer-ID uniqueness check.
3. **Numerical EDA**: descriptive statistics, percentiles, histograms, box plots and an IQR outlier check.
4. **Transformation**: binary and one-hot encoding of categorical attributes, and min-max scaling of `tenure` and `MonthlyCharges`.
5. **Reduction**
   - Drops `customerID`.
   - Drops `TotalCharges`, which is highly correlated with `tenure` and `MonthlyCharges`.
   - Drops one reference category per one-hot group (k−1 encoding).

## Result

`data/processed/telco_final3.csv` has **7,043 rows × 29 numeric attributes**. It has no missing values, and its scaled features lie in [0, 1]. `Churn_enc` is the target.

## How to run

1. Upload `data/raw/telco_data.csv` to a folder in SAS Studio (SAS OnDemand for Academics works).
2. Open `sas/telco_preprocessing.sas` and set the `PROJECT` macro variable at the top to that folder.
3. Run the whole program. It writes `telco_clean_master.csv` and `telco_final3_master.csv` to the same folder.

## Repository structure

```
├── sas/telco_preprocessing.sas     # full EDA + pre-processing pipeline
├── data/raw/telco_data.csv         # original dataset (with missing values)
├── data/processed/telco_final3.csv # final model-ready dataset
└── images/                         # key charts from SAS Studio
```
