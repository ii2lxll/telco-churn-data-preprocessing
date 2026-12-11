/*****************************************************************
 * Telco Customer Churn - Data Pre-processing in SAS Studio
 *
 * Pipeline: import -> categorical EDA -> cleaning -> numerical EDA
 *           -> encoding -> min-max scaling -> dimensionality reduction
 *
 * Before running: upload data/raw/telco_data.csv to SAS Studio and
 * set PROJECT below to the folder that contains it.
 * Outputs written to the same folder:
 *   telco_clean_master.csv   (cleaned, 21 original attributes)
 *   telco_final3_master.csv  (encoded, scaled, reduced; 29 attributes)
 *****************************************************************/

/* PROJECT SETUP AND RAW DATA IMPORT  */


%let PROJECT=/home/<your-sas-user-id>/DTM_Assignment;
filename RAWFILE "&PROJECT./telco_data.csv";

proc import datafile=RAWFILE
    out=work.telco_raw
    dbms=csv
    replace;
    getnames=yes;
    guessingrows=max;
run;

title "Raw Dataset Structure";
proc contents data=work.telco_raw varnum;
run;
title;



/* 1. CATEGORICAL EXPLORATORY DATA ANALYSIS    */


/* Frequency analysis of categorical attributes */
proc freq data=work.telco_raw;
    tables gender
           SeniorCitizen
           Partner
           Dependents
           PhoneService
           MultipleLines
           InternetService
           OnlineSecurity
           OnlineBackup
           DeviceProtection
           TechSupport
           StreamingTV
           StreamingMovies
           Contract
           PaperlessBilling
           PaymentMethod
           Churn
           / missing;
run;

/* Customer churn frequency */
title "Customer Churn Frequency";
proc freq data=work.telco_raw;
    tables Churn / missing;
run;
title;

/* Customer churn distribution */
title "Distribution of Customer Churn";
proc sgplot data=work.telco_raw;
    vbar Churn / datalabel;
run;
title;

/* Contract distribution */
title "Distribution of Customer Contract Types";
proc sgplot data=work.telco_raw;
    vbar Contract / datalabel;
run;
title;

/* Contract and churn */
title "Customer Churn by Contract Type";
proc sgplot data=work.telco_raw;
    vbar Contract / group=Churn groupdisplay=cluster;
run;
title;

/* Internet service and churn */
title "Customer Churn by Internet Service Type";
proc sgplot data=work.telco_raw;
    vbar InternetService / group=Churn groupdisplay=cluster;
run;
title;

/* Payment method and churn */
title "Customer Churn by Payment Method";
proc sgplot data=work.telco_raw;
    hbar PaymentMethod / group=Churn groupdisplay=cluster;
run;
title;

/* Technical support and churn */
title "Customer Churn by Technical Support";
proc sgplot data=work.telco_raw;
    vbar TechSupport / group=Churn groupdisplay=cluster;
run;
title;



/* 2. DATA CLEANING    */



/* 2.1 Create a working copy and make TotalCharges numeric if required   */


proc sql noprint;
    select type
    into :TC_TYPE trimmed
    from dictionary.columns
    where libname='WORK'
      and memname='TELCO_RAW'
      and upcase(name)='TOTALCHARGES';
quit;

%macro prepare_clean_copy;
    %if %upcase(&TC_TYPE)=CHAR %then %do;
        data work.telco_clean2;
            set work.telco_raw(rename=(TotalCharges=TotalCharges_char));
            TotalCharges=input(strip(TotalCharges_char),best32.);
            drop TotalCharges_char;
        run;
    %end;
    %else %do;
        data work.telco_clean2;
            set work.telco_raw;
        run;
    %end;
%mend;
%prepare_clean_copy;

/* Record which numerical values were originally missing */
data work.telco_step1;
    set work.telco_clean2;

    tenure_imputed         = missing(tenure);
    MonthlyCharges_imputed = missing(MonthlyCharges);
    TotalCharges_imputed   = missing(TotalCharges);

    label
        tenure_imputed         = "1 = tenure was originally missing"
        MonthlyCharges_imputed = "1 = MonthlyCharges was originally missing"
        TotalCharges_imputed   = "1 = TotalCharges was originally missing";
run;

title "Initial Numerical Missing-Value Statistics";
proc means data=work.telco_step1
    n nmiss mean median min max;
    var tenure MonthlyCharges TotalCharges;
run;
title;


/* 2.2 Structural recovery      */


data work.telco_step2;
    set work.telco_step1;

    /* TotalCharges is logically zero when tenure is zero */
    if missing(TotalCharges) and tenure=0 then do;
        TotalCharges=0;
        TotalCharges_structural=1;
    end;

    /* Recover tenure when charges make it possible */
    if missing(tenure)
       and not missing(TotalCharges)
       and not missing(MonthlyCharges)
       and MonthlyCharges>0 then do;
        tenure=round(TotalCharges/MonthlyCharges);
        tenure_recovered=1;
    end;

    if missing(TotalCharges_structural) then TotalCharges_structural=0;
    if missing(tenure_recovered) then tenure_recovered=0;
run;

title "Recovery Audit";
proc sql;
    select
        sum(TotalCharges_structural) as TotalCharges_Zeros,
        sum(tenure_recovered) as Tenure_Recovered
    from work.telco_step2;
quit;
title;


/* 2.3 Tenure median imputation and range validation       */

proc stdize data=work.telco_step2
    out=work.telco_step3
    method=median
    reponly;
    var tenure;
run;

/* Remove structurally recovered tenure values outside the valid range */
data work.telco_step3_fix;
    set work.telco_step3;
    if tenure_recovered=1 and tenure>72 then do;
        tenure=.;
        tenure_recovered=0;
    end;
run;

/* Re-impute values returned to missing */
proc stdize data=work.telco_step3_fix
    out=work.telco_step4
    method=median
    reponly;
    var tenure;
run;

title "Final Tenure Range Validation";
proc sql;
    select
        sum(missing(tenure)) as Tenure_Missing,
        sum(tenure<0 or tenure>72) as Invalid_Tenure,
        min(tenure) as Minimum_Tenure,
        max(tenure) as Maximum_Tenure
    from work.telco_step4;
quit;
title;


/* 2.4 InternetService recovery and MonthlyCharges imputation            */


/* Recover InternetService='No' only where related variables agree */
data work.telco_step6;
    set work.telco_step4;

    if missing(InternetService)
       and OnlineSecurity='No internet service'
       and OnlineBackup='No internet service'
       and DeviceProtection='No internet service'
       and TechSupport='No internet service'
       and StreamingMovies='No internet service'
    then do;
        InternetService='No';
        InternetService_recovered=1;
    end;

    if missing(InternetService_recovered) then InternetService_recovered=0;
run;

title "InternetService Recovery Audit";
proc sql;
    select
        sum(InternetService_recovered) as IS_Recovered,
        sum(missing(InternetService)) as IS_Remaining
    from work.telco_step6;
quit;
title;

/* Group-based median imputation */
proc sort data=work.telco_step6
    out=work.telco_step6_sorted;
    by InternetService Contract;
run;

proc stdize data=work.telco_step6_sorted
    out=work.telco_step7
    method=median
    reponly;
    by InternetService Contract;
    var MonthlyCharges;
run;

/* Overall median fallback for cases that still cannot be grouped */
data work.telco_step8;
    set work.telco_step7;

    if missing(MonthlyCharges) then do;
        MonthlyCharges=70.55;
        MonthlyCharges_fallback=1;
    end;
    else MonthlyCharges_fallback=0;
run;


/* 2.5 Final TotalCharges fallback  */


proc sql noprint;
    select mean(TotalCharges)
    into :TOTALCHARGES_MEAN trimmed
    from work.telco_step8
    where not missing(TotalCharges);
quit;

%put NOTE: TotalCharges fallback mean = &TOTALCHARGES_MEAN;

data work.telco_clean_num;
    set work.telco_step8;

    if missing(TotalCharges) then do;
        TotalCharges=&TOTALCHARGES_MEAN;
        TotalCharges_final_fallback=1;
    end;
    else TotalCharges_final_fallback=0;
run;

title "Final Numeric Missing Audit";
proc sql;
    select
        count(*) as Total_Rows,
        sum(missing(tenure)) as Tenure_Missing,
        sum(missing(MonthlyCharges)) as MonthlyCharges_Missing,
        sum(missing(TotalCharges)) as TotalCharges_Missing
    from work.telco_clean_num;
quit;
title;


/* 2.6 Categorical recovery and consistency   */


/* Increase lengths before writing the word Unknown */
data work.telco_cat_step1;
    length gender $7 Partner $7 InternetService $19 StreamingTV $19;
    set work.telco_clean_num;

    gender_imputed          = missing(gender);
    Partner_imputed         = missing(Partner);
    InternetService_imputed = missing(InternetService);
    StreamingTV_imputed     = missing(StreamingTV);

    /* Logical StreamingTV recovery */
    if missing(StreamingTV)
       and OnlineSecurity='No internet service' then do;
        StreamingTV='No internet service';
        StreamingTV_recovered=1;
    end;
    else StreamingTV_recovered=0;

    /* Preserve unrecoverable categorical information as Unknown */
    if missing(gender) then gender='Unknown';
    if missing(Partner) then Partner='Unknown';
    if missing(InternetService) then InternetService='Unknown';
    if missing(StreamingTV) then StreamingTV='Unknown';
run;

title "StreamingTV Recovery Audit";
proc sql;
    select
        sum(StreamingTV_recovered) as STV_Recovered,
        sum(missing(StreamingTV)) as STV_Remaining
    from work.telco_cat_step1;
quit;
title;

/* Final cross-field and ID checks */
title "Cross-Field Consistency - Final Check";
proc sql;
    select
        sum(PhoneService='No' and MultipleLines ne 'No phone service') as Phone_Mismatch,
        sum(InternetService='No' and OnlineBackup='Yes') as NoInternet_Backup,
        sum(InternetService='No' and OnlineSecurity='Yes') as NoInternet_Security,
        sum(InternetService='No' and DeviceProtection='Yes') as NoInternet_Protection,
        sum(InternetService='No' and TechSupport='Yes') as NoInternet_Support,
        sum(InternetService='No' and StreamingTV='Yes') as NoInternet_TV,
        sum(InternetService='No' and StreamingMovies='Yes') as NoInternet_Movies,
        count(*) as Total_Rows,
        count(distinct customerID) as Unique_IDs
    from work.telco_cat_step1;
quit;
title;

/* Keep the original 21 analytical attributes only */
data work.telco_clean;
    set work.telco_cat_step1;
    keep
        customerID
        gender
        SeniorCitizen
        Partner
        Dependents
        tenure
        PhoneService
        MultipleLines
        InternetService
        OnlineSecurity
        OnlineBackup
        DeviceProtection
        TechSupport
        StreamingTV
        StreamingMovies
        Contract
        PaperlessBilling
        PaymentMethod
        MonthlyCharges
        TotalCharges
        Churn;
run;

title "Final Clean Dataset Structure";
proc contents data=work.telco_clean varnum;
run;
title;

/* Exporting cleaned dataset */
proc export data=work.telco_clean
    outfile="&PROJECT./telco_clean_master.csv"
    dbms=csv
    replace;
    putnames=yes;
run;



/* 3. NUMERICAL EXPLORATORY DATA ANALYSIS ON CLEANED DATA    */


title "Descriptive Statistics for Numerical Variables";
proc means data=work.telco_clean
    n nmiss mean median min max range std var q1 q3 qrange skewness
    maxdec=4;
    var tenure MonthlyCharges TotalCharges;
run;
title;

/* Optional detailed percentiles */
title "Percentiles for Numerical Variables";
proc means data=work.telco_clean
    p1 p5 p10 p25 p50 p75 p90 p95 p99
    maxdec=4;
    var tenure MonthlyCharges TotalCharges;
run;
title;

/* Detailed numerical distribution check */
title "Detailed Statistics for Numerical Variables";
proc univariate data=work.telco_clean;
    var tenure MonthlyCharges TotalCharges;
run;
title;

/* Histograms */
title "Figure 1 - Histogram of Tenure";
proc sgplot data=work.telco_clean;
    histogram tenure / scale=count;
    xaxis label="Tenure (Months)";
    yaxis label="Number of Customers";
run;
title;

title "Figure 2 - Histogram of Monthly Charges";
proc sgplot data=work.telco_clean;
    histogram MonthlyCharges / scale=count;
    xaxis label="Monthly Charges (RM)";
    yaxis label="Number of Customers";
run;
title;

title "Figure 3 - Histogram of Total Charges";
proc sgplot data=work.telco_clean;
    histogram TotalCharges / scale=count;
    xaxis label="Total Charges (RM)";
    yaxis label="Number of Customers";
run;
title;

/* Box plots */
title "Figure 4 - Box Plot of Tenure";
proc sgplot data=work.telco_clean;
    vbox tenure;
    yaxis label="Tenure (Months)";
run;
title;

title "Figure 5 - Box Plot of Monthly Charges";
proc sgplot data=work.telco_clean;
    vbox MonthlyCharges;
    yaxis label="Monthly Charges (RM)";
run;
title;

title "Figure 6 - Box Plot of Total Charges";
proc sgplot data=work.telco_clean;
    vbox TotalCharges;
    yaxis label="Total Charges (RM)";
run;
title;

/* IQR outlier check */
proc means data=work.telco_clean noprint;
    var tenure MonthlyCharges TotalCharges;
    output out=work.iqr_stats
        q1=Tenure_Q1 Monthly_Q1 Total_Q1
        q3=Tenure_Q3 Monthly_Q3 Total_Q3
        min=Tenure_Min Monthly_Min Total_Min
        max=Tenure_Max Monthly_Max Total_Max;
run;

data work.iqr_check;
    set work.iqr_stats;

    Tenure_IQR=Tenure_Q3-Tenure_Q1;
    Monthly_IQR=Monthly_Q3-Monthly_Q1;
    Total_IQR=Total_Q3-Total_Q1;

    Tenure_Lower=Tenure_Q1-1.5*Tenure_IQR;
    Tenure_Upper=Tenure_Q3+1.5*Tenure_IQR;
    Monthly_Lower=Monthly_Q1-1.5*Monthly_IQR;
    Monthly_Upper=Monthly_Q3+1.5*Monthly_IQR;
    Total_Lower=Total_Q1-1.5*Total_IQR;
    Total_Upper=Total_Q3+1.5*Total_IQR;

    Tenure_Outlier=(Tenure_Min<Tenure_Lower or Tenure_Max>Tenure_Upper);
    Monthly_Outlier=(Monthly_Min<Monthly_Lower or Monthly_Max>Monthly_Upper);
    Total_Outlier=(Total_Min<Total_Lower or Total_Max>Total_Upper);
run;

title "IQR Outlier Validation";
proc print data=work.iqr_check noobs;
run;
title;



/* 4. DATA TRANSFORMATION AND REDUCTION   */



/* 4.1 Initial attribute reduction - remove customerID */

data work.telco_reduced;
    set work.telco_clean;
    drop customerID;
run;

/* Correlation used to assess redundancy among continuous attributes */
title "Correlation of Numerical Variables";
proc corr data=work.telco_reduced;
    var tenure MonthlyCharges TotalCharges;
run;
title;


/* 4.2 Binary and one-hot encoding */


data work.telco_encoded;
    set work.telco_reduced;

    /* Binary variables */
    Dependents_enc       = (Dependents='Yes');
    PhoneService_enc     = (PhoneService='Yes');
    PaperlessBilling_enc = (PaperlessBilling='Yes');
    Churn_enc            = (Churn='Yes');
    OnlineSecurity_enc   = (OnlineSecurity='Yes');
    OnlineBackup_enc     = (OnlineBackup='Yes');
    DeviceProtection_enc = (DeviceProtection='Yes');
    TechSupport_enc      = (TechSupport='Yes');
    StreamingMovies_enc  = (StreamingMovies='Yes');

    /* Partner */
    Partner_No      = (Partner='No');
    Partner_Yes     = (Partner='Yes');
    Partner_Unknown = (Partner='Unknown');

    /* Gender */
    gender_Female  = (gender='Female');
    gender_Male    = (gender='Male');
    gender_Unknown = (gender='Unknown');

    /* Contract - one-hot representation */
    Contract_MonthToMonth = (Contract='Month-to-month');
    Contract_OneYear      = (Contract='One year');
    Contract_TwoYear      = (Contract='Two year');

    /* Payment method */
    Pay_BankTransfer = (PaymentMethod='Bank transfer (automatic)');
    Pay_CreditCard   = (PaymentMethod='Credit card (automatic)');
    Pay_ElecCheck    = (PaymentMethod='Electronic check');
    Pay_MailedCheck  = (PaymentMethod='Mailed check');

    /* Internet service */
    Internet_DSL     = (InternetService='DSL');
    Internet_Fiber   = (InternetService='Fiber optic');
    Internet_No      = (InternetService='No');
    Internet_Unknown = (InternetService='Unknown');

    /* Multiple lines */
    Lines_No      = (MultipleLines='No');
    Lines_NoPhone = (MultipleLines='No phone service');
    Lines_Yes     = (MultipleLines='Yes');

    /* Streaming TV */
    StreamTV_No         = (StreamingTV='No');
    StreamTV_NoInternet = (StreamingTV='No internet service');
    StreamTV_Unknown    = (StreamingTV='Unknown');
    StreamTV_Yes        = (StreamingTV='Yes');
run;

/* Verify representative categorical encodings */
title "Encoding Verification - Raw and Encoded Values";
proc print data=work.telco_encoded(obs=10);
    var Partner Partner_No Partner_Yes Partner_Unknown
        gender gender_Female gender_Male gender_Unknown
        Contract Contract_MonthToMonth Contract_OneYear Contract_TwoYear
        Churn Churn_enc;
run;
title;


/* 4.3 Min-Max normalization */


data work.telco_scaled;
    set work.telco_encoded;

    tenure_scaled         = (tenure-0)/(72-0);
    MonthlyCharges_scaled = (MonthlyCharges-18.25)/(118.60-18.25);
    TotalCharges_scaled   = (TotalCharges-0)/(8684.80-0);
run;

title "Verification of Min-Max Scaling";
proc means data=work.telco_scaled min max mean maxdec=6;
    var tenure_scaled MonthlyCharges_scaled TotalCharges_scaled;
run;
title;


/* 4.4 Final dimensionality reduction */


data work.telco_final3;
    set work.telco_scaled;

    /* Remove original categorical and unscaled numerical variables */
    drop gender Dependents PhoneService MultipleLines InternetService
         OnlineSecurity OnlineBackup DeviceProtection TechSupport
         StreamingTV StreamingMovies Contract PaperlessBilling
         PaymentMethod Churn Partner tenure MonthlyCharges TotalCharges;

    /* Correlation-based numerical reduction */
    drop TotalCharges_scaled;

    /* k-1 reference-category reduction */
    drop Partner_Unknown
         gender_Unknown
         Contract_TwoYear
         Pay_MailedCheck
         Internet_Unknown
         Lines_Yes
         StreamTV_Unknown;
run;

/* Final processed dataset verification */
title "Final Processed Dataset Structure";
proc contents data=work.telco_final3 varnum short;
run;
title;

title "Final Processed Dataset - Sample Rows";
proc print data=work.telco_final3(obs=5);
run;
title;

/* Final missing-value audit */
title "Final Processed Dataset Missing-Value Audit";
proc means data=work.telco_final3 n nmiss;
run;
title;

/* Export final processed dataset */
proc export data=work.telco_final3
    outfile="&PROJECT./telco_final3_master.csv"
    dbms=csv
    replace;
    putnames=yes;
run;



