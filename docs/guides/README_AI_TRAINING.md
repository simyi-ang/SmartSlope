# SmartSlope AI: train on existing data, run in real time

## How the forecast works at each stage

| Stage | What produces the 10-minute tilt forecast | Label shown in the app and 3D twin |
|---|---|---|
| Now, before any training | **Starter forecaster** (`lib/starter_forecast.dart`, same logic in `slope_twin.html`): the last 5 minutes of tilt trend plus hand-set rain, soil and vibration rules | "Starter forecast · NOT trained on SmartSlope data" |
| After you train and activate a model | **MLR** using the coefficients stored in `mlr_models` | "MLR <version> · MAE … vs baseline …" |

When the ESP32 is running, both stages work in real time on live readings. Activating a model switches the app over automatically; you don't need to change any code.

## Option A: train on a dataset collected by someone else

A close match is the **Mendeley dataset "An IoT-Based Multi-Sensor Monitoring System with LoRaWAN for Landslide Early Detection"** (DOI 10.17632/9w43sg73bt.1). It uses an ESP32, a capacitive soil moisture sensor, an MPU6050 for inclination, a vibration sensor and a DHT22. It has **no rain sensor**.

1. Download its Excel file from Mendeley Data.
2. Open the file and note the column names for time, soil moisture, inclination and vibration.
3. Install the packages: `py -m pip install pandas numpy scikit-learn openpyxl`
4. Train. Replace the left-hand names with the dataset's real column names:

   ```
   py python/train_mlr.py their_data.xlsx --timeseries ^
      --rename "Timestamp=created_at,Soil_20cm=soil_pct,Inclination=tilt_deg,Vibration=vib_last_60s" ^
      --fill rain_pct=0 ^
      --source "Pukrongta et al. 2025, Mendeley Data 10.17632/9w43sg73bt.1" ^
      --version mlr-transfer-v1
   ```

   `--timeseries` builds the "now → 10 minutes later" pairs automatically. `--fill rain_pct=0` makes the model ignore rain, because that dataset has no rain column.
5. **Check transfer to your own slope.** After a few real runs of your own, add `--eval-csv my_runs.csv`. The script prints how well the outside model predicts **your** slope compared with "tilt stays the same".
6. If the verdict is positive, run the generated `.sql` in Supabase and activate the model (see the main README).

### Watch out for mismatched units

- **Soil moisture:** their units may be raw readings rather than %. Convert to 0–100 first, or the coefficients won't suit your sensor.
- **Inclination:** a real hillside tilts far less than a miniature tray in 10 minutes.
- **Vibration:** their sensor counts events differently from your SW-420.

Because of these differences, a borrowed model often does worse on your slope than "no change". The `--eval-csv` check will tell you. Reporting that honestly is a valid result, and you can then retrain on your own runs.

## Option B: train on your own data

- **Experiment runs:** `py python/train_mlr.py runs.csv --version mlr-lab-v1`
- **Your continuous `slope_readings` log:** export it as CSV, then run `py python/train_mlr.py readings.csv --timeseries --source "SmartSlope live log"`

## What to state in your report

- Where the training data came from (the `--source` text is saved with the model)
- Which sensors were missing or filled
- MAE and RMSE against the no-change baseline
- The result of the transfer check on your own runs
