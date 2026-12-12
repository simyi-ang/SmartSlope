// Arduino ESP32 core 3.x, Adafruit MPU6050 + Unified Sensor.
// A standalone bench acquisition sketch. The trained header is optional.
#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <ESP_I2S.h>
#include "BoardConfig.h"
#include "EdgeImpulseMotion.h"
#if __has_include("trained_motion.h")
#include "trained_motion.h"
#define MOTION_TRAINED 1
#endif

Adafruit_MPU6050 imu;
I2SClass mic;
bool imuReady=false,micReady=false;
volatile uint32_t edges=0;
void ARDUINO_ISR_ATTR edge(){edges++;}
void setup(){
 Serial.begin(115200);
 if(SDA_PIN>=0 && SCL_PIN>=0){
   Wire.begin(SDA_PIN,SCL_PIN);imuReady=imu.begin();
 }
 if(SW_PIN>=0){pinMode(SW_PIN,INPUT);attachInterrupt(SW_PIN,edge,RISING);}
 if(MIC_BCLK>=0 && MIC_WS>=0 && MIC_SD>=0){
   mic.setPins(MIC_BCLK,MIC_WS,-1,MIC_SD);
   micReady=mic.begin(I2S_MODE_STD,16000,I2S_DATA_BIT_WIDTH_32BIT,I2S_SLOT_MODE_MONO);
   mic.setTimeout(25);
 }
 Serial.println("time_ms,accel_rms_ms2,jerk_rms_ms3,sw_edges,mic_rms,score");
}
void loop(){
 static unsigned long next=millis(),start=millis(),last=0;
 static uint32_t previousEdges=edges,count=0,pairs=0,micSamples=0;
 static float lastMag=0,acc=0,jerk=0,audio=0;
 const unsigned long now=millis(); if((long)(now-next)<0){delay(1);return;}next=now+20;
 if(imuReady){
   sensors_event_t a,g,t;if(imu.getEvent(&a,&g,&t)){
     const float x=a.acceleration.x,y=a.acceleration.y,z=a.acceleration.z;
     const float magnitude=sqrtf(x*x+y*y+z*z);
     const float dynamic=magnitude-9.80665f;acc+=dynamic*dynamic;count++;
     if(last && now-last<=50 && now!=last){const float j=(magnitude-lastMag)*1000/(now-last);jerk+=j*j;pairs++;}
     lastMag=magnitude;last=now;
   }
 }
 if(micReady){
   int32_t raw[320];
   const size_t n=mic.readBytes((char*)raw,sizeof(raw))/sizeof(raw[0]);
   for(size_t i=0;i<n;i++){const float v=raw[i]/2147483648.0f;audio+=v*v;micSamples++;}
 }
 if(now-start>=1000){
   const uint32_t snapshot=edges;
   float f[]={count>=30?sqrtf(acc/count):NAN,pairs>=29?sqrtf(jerk/pairs):NAN,
      SW_PIN>=0?(float)(snapshot-previousEdges):NAN,micSamples?sqrtf(audio/micSamples):NAN};
   float score=NAN;
#ifdef SMARTSLOPE_EI_HEADER
   if(isfinite(f[0])&&isfinite(f[1])&&isfinite(f[2])&&isfinite(f[3]))score=impulseScore(f);
#elif defined(MOTION_TRAINED)
   if(isfinite(f[0])&&isfinite(f[1])&&isfinite(f[2])&&isfinite(f[3]))score=motionScore(f);
#endif
   Serial.printf("%lu,%.6f,%.6f,%.0f,%.7f,%.5f\n",now,f[0],f[1],f[2],f[3],score);
   start=now;count=pairs=micSamples=0;acc=jerk=audio=0;previousEdges=snapshot;
 }
}
