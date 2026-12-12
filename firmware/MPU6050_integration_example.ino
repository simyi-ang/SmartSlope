// OPTIONAL SNIPPET for the ESP32 firmware owner, not a full replacement sketch.
// Libraries in Arduino IDE: Adafruit MPU6050, Adafruit Unified Sensor, Adafruit BusIO.
// Assumes I2C pins appropriate for your ESP32 board and a 3.3V MPU6050 module.
#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>
#include <math.h>

Adafruit_MPU6050 mpu;

void setupMpuForSmartSlope() {
  Wire.begin(); // OR Wire.begin(SDA_PIN, SCL_PIN) for your hardware
  if (!mpu.begin()) {
    Serial.println("MPU6050 not detected: acceleration and tilt unavailable");
    return;
  }
  mpu.setAccelerometerRange(MPU6050_RANGE_8_G);
  mpu.setGyroRange(MPU6050_RANGE_500_DEG);
  mpu.setFilterBandwidth(MPU6050_BAND_21_HZ);
}

struct SmartSlopeMotion {
  bool valid;
  float accel_x_g;
  float accel_y_g;
  float accel_z_g;
  float tilt_deg;
};

SmartSlopeMotion readMpuForSmartSlope() {
  sensors_event_t a, g, temp;
  if (!mpu.getEvent(&a, &g, &temp)) return {false, NAN, NAN, NAN, NAN};
  const float gravity = 9.80665f;
  const float x = a.acceleration.x / gravity;
  const float y = a.acceleration.y / gravity;
  const float z = a.acceleration.z / gravity;
  // Example orientation only; calibrate mounting and zero angle on your real slope.
  const float tilt = atan2f(sqrtf(x*x + y*y), z) * (180.0f / PI);
  return {true, x, y, z, tilt};
}

/* In your EXISTING main loop / JSON payload creation:
SmartSlopeMotion motion = readMpuForSmartSlope();
if (motion.valid) {
  // Put into the JSON object written to public.slope_readings:
  // payload["accel_x_g"] = motion.accel_x_g;
  // payload["accel_y_g"] = motion.accel_y_g;
  // payload["accel_z_g"] = motion.accel_z_g;
  // payload["tilt_deg"] = motion.tilt_deg;
} else {
  // Store null/missing values and a sensor-status flag, never pretend the value is 0.
}
*/
